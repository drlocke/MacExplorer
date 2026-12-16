import Darwin
import ExplorerCore
import Foundation

extension TransferWorker {
    /// How copying one leaf item ended.
    enum LeafResult {
        case published(identity: FileIdentity, size: Int64, modificationNanoseconds: Int64, replaced: ReplacedOriginal?, keptIncomplete: Bool,
                       name: String)
        /// The destination name was taken meanwhile (a race with another app).
        case nameTaken
        /// The user skipped the item in the source-changed question.
        case skippedByUser
    }

    var posix: EnginePOSIX { runtime.posix }

    /// The partial-copy marker on top-level destination folders (OPS-G012).
    static let partialCopyAttribute = "de.macexplorer.MacExplorer.partial-copy"

    // MARK: Top level

    func execute(_ planned: [Planned]) throws {
        for plan in planned where plan.isActive {
            try runtime.checkpoint()
            try executeTopLevel(plan)
        }
    }

    private func executeTopLevel(_ plan: Planned) throws {
        guard let node = plan.node else { return }
        switch plan.decision {
        case .skip:
            return
        case .alreadyDone:
            runtime.advance(items: node.itemCount, bytes: node.totalBytes, current: FileNameCodec.display(fromPOSIX: node.name))
            return
        default:
            break
        }
        let subject = AttemptSubject(source: plan.sourceURL, destination: plan.destinationURL, isFolder: node.isContainer,
                                     sourceVolume: plan.sourceVolume, destinationVolume: plan.destinationVolume)
        let opened = try runtime.attempt(subject) { _ -> (DirectoryCursor, DirectoryCursor) in
            let source = try DirectoryCursor(rootPath: plan.sourceURL.deletingLastPathComponent().path, posix: posix)
            let destination = try DirectoryCursor(rootPath: plan.destinationFolder.path, posix: posix, call: .create)
            return (source, destination)
        }
        guard case .done(let (source, destination)) = opened else {
            if case .skipped(let failure) = opened { recordSkip(plan.sourceURL, failure: failure) }
            return
        }
        runtime.releaseCachedDescriptors = {
            source.releaseCached()
            destination.releaseCached()
        }
        defer { runtime.releaseCachedDescriptors = {} }
        let context = runtime.context
        let published = services.progressPublisher.publish(fileURL: plan.destinationURL, totalBytes: node.totalBytes, isMove: isMove) {
            context.requestCancellation()
        }
        defer { published.unpublish() }
        let before = runtime.progress.completedBytes
        if isMove, plan.sameVolume {
            _ = try moveWithinVolume(plan, node, relative: "", source, destination, name: plan.destinationName, decision: plan.decision, recordsUndo: true)
        } else {
            _ = try transfer(plan, node, relative: "", source, destination, name: plan.destinationName, decision: plan.decision, recordsUndo: true)
        }
        published.update(completedBytes: runtime.progress.completedBytes - before)
        if let volume = plan.destinationVolume, volume.needsFinalFlush, !isMove || !plan.sameVolume {
            flushFolders[plan.destinationFolder.path] = volume
        }
        if dropBoxName != nil { dropBoxCount += 1 }
    }

    // MARK: Copies and cross-volume moves

    /// Copies (or, for a cross-volume move, copies and queues the source's deletion) one item.
    /// Returns whether the item and everything in it was transferred.
    @discardableResult
    func transfer(_ plan: Planned, _ node: SourceNode, relative: String, _ source: DirectoryCursor, _ destination: DirectoryCursor,
                  name: String, decision: Decision, recordsUndo: Bool) throws -> Bool {
        try runtime.checkpoint()
        if plan.skippedPaths.contains(relative) { return false }
        switch decision {
        case .skip:
            plan.isComplete = false
            return false
        case .alreadyDone:
            runtime.advance(items: node.itemCount, bytes: node.totalBytes)
            return true
        default:
            break
        }
        let sourceURL = source.url(of: node.name, isDirectory: node.isContainer)
        if let error = node.discoveryError, node.kind == .directory, decision != .merge {
            // A folder whose contents can't be read: skipped with its contents (OPS-G031).
            let (failure, _) = runtime.failure(code: error.code, call: .readMetadata, subject: AttemptSubject(source: sourceURL, isFolder: true, sourceVolume: plan.sourceVolume))
            let decision = try runtime.decide(failure)
            if decision.recovery == .cancel { throw CancellationError() }
            recordSkip(sourceURL, failure: failure)
            notes.append(.contentsNotCopied(sourceURL))
            plan.isComplete = false
            return false
        }
        switch node.kind {
        case .special:
            let error = ExplorerError(.specialFile, url: sourceURL)
            recordSkip(sourceURL, failure: runtime.makeFailure(error, phase: .sourceMetadataRead, subject: AttemptSubject(source: sourceURL), isRetryable: false))
            notes.append(.specialFileSkipped(sourceURL))
            plan.isComplete = false
            runtime.advance(items: 1)
            return false
        case .directory where decision == .merge:
            return try mergeFolder(plan, node, relative: relative, source, destination, name: name)
        case .directory:
            return try copyFolder(plan, node, relative: relative, source, destination, name: name, decision: decision, recordsUndo: recordsUndo)
        case .file, .package, .symbolicLink:
            return try transferLeaf(plan, node, relative: relative, source, destination, name: name, decision: decision, recordsUndo: recordsUndo)
        }
    }

    private func transferLeaf(_ plan: Planned, _ node: SourceNode, relative: String, _ source: DirectoryCursor, _ destination: DirectoryCursor,
                              name: String, decision: Decision, recordsUndo: Bool) throws -> Bool {
        var decision = decision
        var name = name
        let sourceURL = source.url(of: node.name)
        let displayName = FileNameCodec.display(fromPOSIX: node.name)
        if isMove, node.status.isUserImmutable, !(try confirmLocked(displayName, action: .move)) {
            plan.isComplete = false
            skipped.append(sourceURL)
            return false
        }
        while true {
            let destinationURL = destination.url(of: name)
            // "%@ is needed to copy these items." names what is still to come (OPS-069).
            let remaining = max((runtime.progress.totalBytes ?? 0) - runtime.progress.completedBytes, node.totalBytes)
            let subject = AttemptSubject(
                source: sourceURL, destination: destinationURL, isFolder: node.kind == .package,
                privileged: .copy(source: sourceURL, destination: destinationURL), requiredBytes: remaining,
                sourceVolume: plan.sourceVolume, destinationVolume: plan.destinationVolume
            )
            let originalState = decision == .replace ? ItemStates.capture(destinationURL, services: services) : nil
            var attemptedName = name
            let result = try runtime.attempt(subject) { state -> LeafResult in
                // Rename… in the "Destination Path Too Long" sheet continues with the shorter name (OPS-068).
                if let renamed = state.renamedName { attemptedName = FileNameCodec.posix(fromDisplay: renamed) }
                return try copyLeaf(plan, node, relative: relative, source, destination, name: attemptedName, decision: decision, state: state,
                                    originalState: originalState)
            }
            name = attemptedName
            switch result {
            case .done(.nameTaken):
                let existing = TransferWorker.status(destinationURL.path)
                guard let existing, let volume = plan.destinationVolume else { continue }
                let conflict = FileConflict(
                    kind: existing.isDirectory ? .typeMismatch : .fileOntoFile, source: sourceURL, destination: destinationURL,
                    sourceName: FileNameCodec.display(fromPOSIX: name), sourceSize: node.totalBytes, sourceDateModified: node.status.modificationDate,
                    destinationSize: existing.isDirectory ? nil : Int64(existing.st_size), destinationDateModified: existing.modificationDate,
                    destinationHasCoarseTimestamps: volume.hasCoarseTimestamps, sourceDateCreated: node.status.creationDate,
                    destinationDateCreated: existing.creationDate, sourceIsFolder: false, destinationIsFolder: existing.isDirectory
                )
                switch try runtime.resolve([conflict]).first ?? .skip {
                case .replace: decision = .replace
                case .keepBoth:
                    let generator = NameGenerator(style: settings.files.copyNaming == .finder ? .finder : .windows)
                    let folder = destination.currentPath
                    let display = generator.uniqueName(for: FileNameCodec.display(fromPOSIX: name), isFolder: false, strategy: .numbered) { candidate in
                        TransferWorker.exists(folder, FileNameCodec.posix(fromDisplay: candidate))
                    }
                    name = FileNameCodec.posix(fromDisplay: display)
                    decision = .create
                default:
                    plan.isComplete = false
                    skipped.append(sourceURL)
                    return false
                }
            case .done(.skippedByUser):
                plan.isComplete = false
                skipped.append(sourceURL)
                runtime.advance(items: node.kind == .package || !isInsidePackage(relative, plan) ? 1 : 0, bytes: node.totalBytes)
                return false
            case .done(.published(let identity, let size, let modification, let replaced, let keptIncomplete, let publishedName)):
                name = publishedName
                runtime.noteItemRead(subject)
                let destinationURL = destination.url(of: name)
                commit(plan, sourceURL: sourceURL, sourceStatus: node.status, folder: destination.currentPath, name: name,
                       identity: identity, size: size, modification: modification, relative: relative)
                if keptIncomplete {
                    notes.append(.mayBeIncomplete(destinationURL))
                    if isMove { notes.append(.sourceKept(sourceURL)) }
                    plan.isComplete = false
                }
                let destinationState = ItemStates.capture(destinationURL, services: services)
                if isMove, !keptIncomplete {
                    try queueSourceDeletion(plan, source: source, name: node.name, isDirectory: node.isContainer, status: node.status,
                                            destination: destinationURL, isTopLevel: relative.isEmpty, unlock: node.status.isUserImmutable, replaced: replaced)
                } else if recordsUndo || replaced != nil || isMove {
                    undoItems.append(UndoRecord.Item(
                        before: .absent, after: .path(destinationState), replacedOriginal: replaced?.trashedURL != nil ? replaced?.state : nil,
                        replacedOriginalInTrash: replaced?.trashedURL.map { ItemStates.capture($0, services: services) }
                    ))
                    undoPlanIndex.append(plan.index)
                }
                if relative.isEmpty {
                    if isMove { affected.append(destinationURL) } else { created.append(destinationURL) }
                }
                runtime.advance(items: 1, bytes: node.totalBytes, current: displayName)
                return !keptIncomplete
            case .elevated:
                notes.append(.administratorRightsUsed)
                if relative.isEmpty { created.append(destination.url(of: name)) }
                runtime.advance(items: 1, bytes: node.totalBytes, current: displayName)
                return true
            case .skipped(let failure):
                recordSkip(sourceURL, failure: failure)
                plan.isComplete = false
                runtime.advance(items: 1, bytes: node.totalBytes)
                return false
            }
        }
    }

    private func isInsidePackage(_ relative: String, _ plan: Planned) -> Bool { false }

    /// One attempt at copying a file, link or package into the destination.
    private func copyLeaf(_ plan: Planned, _ node: SourceNode, relative: String, _ source: DirectoryCursor, _ destination: DirectoryCursor,
                          name: String, decision: Decision, state: AttemptState, originalState: UndoRecord.ItemState?) throws -> LeafResult {
        guard let capability = plan.destinationVolume else { throw EngineIOError.posix(ENODEV, call: .create, path: name) }
        let sourceDirectory = try source.descriptor()
        let destinationDirectory = try destination.descriptor()
        let folder = destination.currentPath
        let sourceURL = source.url(of: node.name)
        try downloadIfNeeded(node, url: sourceURL, isTopLevel: relative.isEmpty)
        switch node.kind {
        case .file:
            let canClone = plan.sameVolume && capability.supportsCloning && decision != .replace && !state.rescue
                && !(settings.files.copiesGetNewCreationDate && node.status.isUserImmutable)
            if canClone {
                do {
                    let clone = try copier.clone(sourceDirectory: sourceDirectory, sourceName: node.name, destinationDirectory: destinationDirectory,
                                                 name: name, newCreationDate: settings.files.copiesGetNewCreationDate ? services.now() : nil)
                    return .published(identity: clone.identity, size: Int64(clone.status.st_size), modificationNanoseconds: clone.status.modificationNanoseconds,
                                      replaced: nil, keptIncomplete: false, name: name)
                } catch {
                    if Self.isNameTaken(error) { return .nameTaken }
                    if !Self.isCloneUnsupported(error) { throw error }
                }
            }
            return try copyFileWithChangeDetection(plan, node, source: sourceDirectory, sourceURL: sourceURL, destination: destinationDirectory,
                                                   folder: folder, name: name, decision: decision, state: state, capability: capability,
                                                   originalState: originalState)
        case .symbolicLink:
            // A cloud destination gets the link's temp outside the synced folder too (OPS-G005).
            let staging = stagingFolder(for: plan, destination: destinationDirectory)
            let tempDirectory = staging?.descriptor.fd ?? destinationDirectory
            let link = try copier.copySymbolicLinkToTemp(sourceDirectory: sourceDirectory, name: node.name, destinationDirectory: tempDirectory,
                                                         destinationFolder: staging?.path ?? folder)
            do {
                let replaced = try publishTemp(link.tempName, isDirectory: false, directory: destinationDirectory, folder: folder, name: name,
                                               decision: decision, capability: capability, originalState: originalState, staging: staging?.staging)
                return .published(identity: link.identity, size: node.totalBytes, modificationNanoseconds: node.status.modificationNanoseconds, replaced: replaced,
                                  keptIncomplete: false, name: name)
            } catch {
                if simulatedCrash(in: error) != nil { throw error }
                _ = unlinkat(tempDirectory, link.tempName, 0)
                if Self.isNameTaken(error) { return .nameTaken }
                throw error
            }
        case .package:
            return try copyPackage(plan, node, source, destination, name: name, decision: decision, state: state, capability: capability, originalState: originalState)
        case .directory where decision == .replace:
            // A folder that replaces a file (OPS-063) is built under a temp name like a package.
            return try copyPackage(plan, node, source, destination, name: name, decision: decision, state: state, capability: capability, originalState: originalState)
        case .directory, .special:
            throw EngineIOError.posix(EINVAL, call: .create, path: name)
        }
    }

    private func copyFileWithChangeDetection(_ plan: Planned, _ node: SourceNode, source: Int32, sourceURL: URL, destination: Int32, folder: String,
                                             name: String, decision: Decision, state: AttemptState, capability: VolumeCapability,
                                             originalState: UndoRecord.ItemState?) throws -> LeafResult {
        var options = copyOptions(plan, state: state)
        options.fsyncFile = isMove && !plan.sameVolume
        var automaticRereads = 1
        var keepIncomplete = false
        let base = runtime.progress.completedBytes
        // A cloud destination gets its temp outside the synced folder (OPS-G005).
        let staging = stagingFolder(for: plan, destination: destination)
        let tempDirectory = staging?.descriptor.fd ?? destination
        let tempFolder = staging?.path ?? folder
        while true {
            try runtime.checkpoint()
            let temp = try withIOPolicy(.materialize) {
                try copier.copyToTemp(sourceDirectory: source, name: node.name, destinationDirectory: tempDirectory, destinationFolder: tempFolder,
                                      options: options, progressBase: base, finalFolder: folder)
            }
            if temp.sourceChanged, !keepIncomplete {
                if automaticRereads > 0 {
                    automaticRereads -= 1
                    copier.discard(temp, in: tempDirectory, folder: tempFolder)
                    try runtime.sleep(services.retries.changedSourceRetryDelay)
                    continue
                }
                let writer = services.busyDetector.writingApplication(for: sourceURL)
                let answer = try runtime.ask(OperationQuestion(.sourceChanged(name: FileNameCodec.display(fromPOSIX: node.name), writer: writer), items: [sourceURL]))
                switch answer.choice {
                case .tryAgain:
                    copier.discard(temp, in: tempDirectory, folder: tempFolder)
                    automaticRereads = 3
                    continue
                case .keepCopy:
                    keepIncomplete = true
                default:
                    copier.discard(temp, in: tempDirectory, folder: tempFolder)
                    return .skippedByUser
                }
            }
            do {
                if !temp.damagedRanges.isEmpty {
                    // A rescue copy never takes the original's place: "a (damaged).bin" (OPS-G033).
                    let damagedName = try publishDamaged(temp, directory: destination, folder: folder, name: name, capability: capability,
                                                         staging: staging?.staging)
                    copier.finishPublished(temp, folder: tempFolder)
                    notes.append(.damagedCopy(URL(fileURLWithPath: (folder as NSString).appendingPathComponent(damagedName)), // posix-name: generated POSIX name
                                              damagedBytes: temp.damagedRanges.reduce(0) { $0 + ($1.upperBound - $1.lowerBound) }))
                    return .published(identity: temp.identity, size: temp.size, modificationNanoseconds: temp.modificationNanoseconds,
                                      replaced: nil, keptIncomplete: keepIncomplete, name: damagedName)
                }
                let replaced = try publishTemp(temp.tempName, isDirectory: false, directory: destination, folder: folder, name: name,
                                               decision: decision, capability: capability, originalState: originalState, staging: staging?.staging)
                copier.finishPublished(temp, folder: tempFolder)
                return .published(identity: temp.identity, size: temp.size, modificationNanoseconds: temp.modificationNanoseconds,
                                  replaced: replaced, keptIncomplete: keepIncomplete, name: name)
            } catch {
                if simulatedCrash(in: error) != nil { throw error }
                copier.discard(temp, in: tempDirectory, folder: tempFolder)
                if Self.isNameTaken(error) { return .nameTaken }
                throw error
            }
        }
    }

    /// Publishes a rescue copy under the first free "name (damaged).ext" (OPS-G033).
    private func publishDamaged(_ temp: TempCopy, directory: Int32, folder: String, name: String, capability: VolumeCapability,
                                staging: Publisher.Staging? = nil) throws -> String {
        let generator = NameGenerator(style: settings.files.copyNaming == .finder ? .finder : .windows)
        let damaged = Self.damagedName(for: FileNameCodec.display(fromPOSIX: name))
        for candidate in generator.candidates(for: damaged, isFolder: false, strategy: .numbered).prefix(10_000) {
            let posixName = FileNameCodec.posix(fromDisplay: candidate)
            do {
                if let staging {
                    try publisher.publish(staged: staging, tempName: temp.tempName, directory: directory, folder: folder, finalName: posixName,
                                          isDirectory: false, capability: capability)
                } else {
                    try publisher.publish(directory: directory, folder: folder, tempName: temp.tempName, finalName: posixName, isDirectory: false,
                                          capability: capability)
                }
                return posixName
            } catch {
                guard Self.isNameTaken(error) else { throw error }
            }
        }
        throw EngineIOError.posix(EEXIST, call: .create, path: folder)
    }

    /// "a (damaged).bin" / „a (beschädigt).bin“ (OPS-G033), within the name length limit.
    static func damagedName(for name: String) -> String {
        let (base, pathExtension) = NameGenerator.split(name, isFolder: false)
        let limit = NameGenerator.defaultMaximumBytes - (pathExtension.map { $0.utf8.count + 1 } ?? 0) - 24
        let shortened = NameGenerator.truncated(base, toBytes: max(limit, 16))
        if let pathExtension { return loc("ops.name.damaged \(shortened) \(pathExtension)") }
        return loc("ops.name.damagedNoExtension \(shortened)")
    }

    /// Copies a package as one unit into a hidden temp folder, then publishes it (OPS-119). A
    /// cloud destination gets the temp folder outside the synced folder (OPS-G005).
    private func copyPackage(_ plan: Planned, _ node: SourceNode, _ source: DirectoryCursor, _ destination: DirectoryCursor, name: String,
                             decision: Decision, state: AttemptState, capability: VolumeCapability, originalState: UndoRecord.ItemState?) throws -> LeafResult {
        let staging = stagingFolder(for: plan, destination: try destination.descriptor())
        let build: DirectoryCursor
        if let staging {
            // While the package is built elsewhere the destination needs only its current folder
            // (the source, the destination and the staging cursor stay within OPS-G020's budget).
            destination.releaseCached()
            build = try DirectoryCursor(rootPath: staging.path, posix: posix, call: .create)
        } else {
            build = destination
        }
        let tempFolder = build.currentPath
        let tempName = runtime.temporaryNames.next()
        try posix.makeDirectory(try build.descriptor(), tempName, mode: 0o700)
        services.temporaryNames.register(tempName, inFolder: tempFolder)
        var published = false
        var crashed = false
        defer {
            if !published, !crashed {
                TreeRemover(runtime: runtime).removeQuietly(URL(fileURLWithPath: (tempFolder as NSString).appendingPathComponent(tempName))) // posix-name: generated temp name
            }
            services.temporaryNames.unregister(tempName, inFolder: tempFolder)
        }
        do {
            return try buildPackage(plan, node, source, build: build, destination: destination, staging: staging?.staging, tempName: tempName, name: name,
                                    decision: decision, state: state, capability: capability, originalState: originalState, published: &published)
        } catch {
            crashed = simulatedCrash(in: error) != nil
            throw error
        }
    }

    /// The body of ``copyPackage``: the package's contents into the hidden temp folder in
    /// `build` (the destination folder, or the staging folder of a cloud destination), then the
    /// publication in `destination`.
    private func buildPackage(_ plan: Planned, _ node: SourceNode, _ source: DirectoryCursor, build: DirectoryCursor, destination: DirectoryCursor,
                              staging: Publisher.Staging?, tempName: String, name: String, decision: Decision, state: AttemptState,
                              capability: VolumeCapability, originalState: UndoRecord.ItemState?, published: inout Bool) throws -> LeafResult {
        let tempFolder = build.currentPath
        if let info = try posix.status(try build.descriptor(), tempName) {
            var begin = JournalEntry(.begin)
            begin.folder = tempFolder
            begin.tempName = tempName
            begin.devIno = info.identity
            runtime.journal?.append(begin)
        }
        let options = copyOptions(plan, state: state)
        try build.descend(tempName, call: .create)
        do {
            _ = setFlagsOfCurrent(build, UInt32(UF_HIDDEN))
            try source.descend(node.name)
            do {
                try copyPackageContents(node, source: source, destination: build, options: options, clone: plan.sameVolume && capability.supportsCloning)
                try copier.finishFolder(source: try source.descriptor(), sourceStatus: node.status, destination: try build.descriptor(),
                                        extendedAttributes: options.copiesExtendedAttributes, newCreationDate: options.newCreationDate, path: tempName,
                                        includesACL: false)
                _ = setFlagsOfCurrent(build, (node.status.st_flags & FileCopier.userSettableFlags & ~UInt32(UF_IMMUTABLE)) | UInt32(UF_HIDDEN))
            } catch {
                source.ascend()
                throw error
            }
            source.ascend()
        } catch {
            build.ascend()
            throw error
        }
        build.ascend()
        let destinationDirectory = try destination.descriptor()
        let folder = destination.currentPath
        let replaced: ReplacedOriginal?
        do {
            replaced = try publishTemp(tempName, isDirectory: true, directory: destinationDirectory, folder: folder, name: name,
                                       decision: decision, capability: capability, originalState: originalState, staging: staging)
        } catch {
            if Self.isNameTaken(error) { return .nameTaken }
            throw error
        }
        published = true
        // The ACL, then the final flags: as the source (hidden only when the source is), locked last.
        let final = try posix.open(destinationDirectory, name, flags: O_RDONLY | O_DIRECTORY | O_NOFOLLOW, call: .writeMetadata)
        if let package = try? posix.openSubdirectory(try source.descriptor(), node.name) {
            copier.applyACL(from: package.fd, to: final.fd)
        }
        _ = fchflags(final.fd, node.status.st_flags & FileCopier.userSettableFlags)
        let info = try posix.status(final.fd, path: name)
        return .published(identity: info.identity, size: node.totalBytes, modificationNanoseconds: info.modificationNanoseconds, replaced: replaced,
                          keptIncomplete: false, name: name)
    }

    /// Copies the contents of a package directly (the package itself is the hidden temp).
    private func copyPackageContents(_ node: SourceNode, source: DirectoryCursor, destination: DirectoryCursor, options: CopyOptions, clone: Bool) throws {
        let sourceDirectory = try source.descriptor()
        let destinationDirectory = try destination.descriptor()
        for child in node.children {
            try runtime.checkpoint()
            switch child.kind {
            case .file:
                if clone {
                    _ = try copier.clone(sourceDirectory: sourceDirectory, sourceName: child.name, destinationDirectory: destinationDirectory, name: child.name, newCreationDate: nil)
                } else {
                    let temp = try copier.copyToTemp(sourceDirectory: sourceDirectory, name: child.name, destinationDirectory: destinationDirectory,
                                                     destinationFolder: destination.currentPath, options: options, progressBase: runtime.progress.completedBytes)
                    try posix.rename(destinationDirectory, temp.tempName, destinationDirectory, child.name)
                    copier.finishPublished(temp, folder: destination.currentPath)
                }
                runtime.advance(bytes: child.totalBytes)
            case .symbolicLink:
                let target = try posix.linkTarget(sourceDirectory, child.name)
                try posix.makeSymbolicLink(destinationDirectory, child.name, target: target)
            case .directory, .package:
                try posix.makeDirectory(destinationDirectory, child.name, mode: 0o700)
                try destination.descend(child.name, call: .create)
                defer { destination.ascend() }
                try source.descend(child.name)
                defer { source.ascend() }
                try copyPackageContents(child, source: source, destination: destination, options: options, clone: clone)
                try copier.finishFolder(source: try source.descriptor(), sourceStatus: child.status, destination: try destination.descriptor(),
                                        extendedAttributes: options.copiesExtendedAttributes, newCreationDate: options.newCreationDate, path: child.name)
            case .special:
                continue
            }
        }
    }

    /// Publishes a finished temp under `name`, or replaces the existing item (OPS-G007). A temp
    /// staged outside a cloud folder is published as a coordinated write (OPS-G005).
    private func publishTemp(_ tempName: String, isDirectory: Bool, directory: Int32, folder: String, name: String, decision: Decision,
                             capability: VolumeCapability, originalState: UndoRecord.ItemState?, staging: Publisher.Staging? = nil) throws -> ReplacedOriginal? {
        if decision == .replace {
            let state = originalState ?? UndoRecord.ItemState(path: (folder as NSString).appendingPathComponent(name)) // posix-name: POSIX name
            if let staging {
                return try publisher.replace(staged: staging, tempName: tempName, directory: directory, folder: folder, finalName: name,
                                             tempIsDirectory: isDirectory, capability: capability, originalState: state)
            }
            return try publisher.replace(directory: directory, folder: folder, tempName: tempName, finalName: name, tempIsDirectory: isDirectory,
                                         capability: capability, originalState: state)
        }
        if let staging {
            try publisher.publish(staged: staging, tempName: tempName, directory: directory, folder: folder, finalName: name, isDirectory: isDirectory,
                                  capability: capability)
            return nil
        }
        try publisher.publish(directory: directory, folder: folder, tempName: tempName, finalName: name, isDirectory: isDirectory, capability: capability)
        return nil
    }

    // MARK: Folders

    private func copyFolder(_ plan: Planned, _ node: SourceNode, relative: String, _ source: DirectoryCursor, _ destination: DirectoryCursor,
                            name: String, decision: Decision, recordsUndo: Bool) throws -> Bool {
        var name = name
        let sourceURL = source.url(of: node.name, isDirectory: true)
        if decision == .replace {
            // A folder replaces a file (OPS-063, detailed dialog only): build it like a package.
            return try transferLeaf(plan, node, relative: relative, source, destination, name: name, decision: .replace, recordsUndo: recordsUndo)
        }
        // Create the folder under its final name (the destination fills visibly, OPS-G005).
        while true {
            let destinationURL = destination.url(of: name, isDirectory: true)
            let subject = AttemptSubject(source: sourceURL, destination: destinationURL, isFolder: true, privileged: .createFolder(destinationURL),
                                         sourceVolume: plan.sourceVolume, destinationVolume: plan.destinationVolume)
            var attemptedName = name
            let result = try runtime.attempt(subject) { state -> Bool in
                if let renamed = state.renamedName { attemptedName = FileNameCodec.posix(fromDisplay: renamed) }
                do {
                    try posix.makeDirectory(try destination.descriptor(), attemptedName, mode: 0o700)
                } catch {
                    if Self.isNameTaken(error) { return false }
                    throw error
                }
                return true
            }
            name = attemptedName
            switch result {
            case .done(true), .elevated:
                break
            case .done(false):
                guard let existing = TransferWorker.status(destinationURL.path), let volume = plan.destinationVolume else { continue }
                let existingIsFolder = existing.isDirectory && !SourceDiscovery.isPackage(name: name)
                let conflict = FileConflict(
                    kind: existingIsFolder ? .folderOntoFolder : .typeMismatch, source: sourceURL, destination: destinationURL,
                    sourceName: FileNameCodec.display(fromPOSIX: name), sourceDateModified: node.status.modificationDate,
                    destinationDateModified: existing.modificationDate, destinationHasCoarseTimestamps: volume.hasCoarseTimestamps,
                    sourceDateCreated: node.status.creationDate, destinationDateCreated: existing.creationDate,
                    sourceIsFolder: true, destinationIsFolder: existingIsFolder
                )
                switch try runtime.resolve([conflict]).first ?? .skip {
                case .merge where existingIsFolder:
                    return try mergeFolder(plan, node, relative: relative, source, destination, name: name)
                case .keepBoth:
                    let generator = NameGenerator(style: settings.files.copyNaming == .finder ? .finder : .windows)
                    let folder = destination.currentPath
                    name = FileNameCodec.posix(fromDisplay: generator.uniqueName(for: FileNameCodec.display(fromPOSIX: name), isFolder: true, strategy: .numbered) {
                        TransferWorker.exists(folder, FileNameCodec.posix(fromDisplay: $0))
                    })
                    continue
                default:
                    plan.isComplete = false
                    skipped.append(sourceURL)
                    return false
                }
            case .skipped(let failure):
                recordSkip(sourceURL, failure: failure)
                plan.isComplete = false
                return false
            }
            break
        }
        let destinationURL = destination.url(of: name, isDirectory: true)
        if let info = try? posix.status(try destination.descriptor(), name) {
            var entry = JournalEntry(.folderCreated)
            entry.folder = destination.currentPath
            entry.name = name
            entry.devIno = info.identity
            entry.item = sourceURL.path
            runtime.journal?.append(entry)
        }
        let isTopLevel = relative.isEmpty
        let marksFolder = isTopLevel && (plan.destinationVolume?.storesExtendedAttributesNatively ?? false)
        var complete = true
        try destination.descend(name, call: .create)
        do {
            if marksFolder, let folderDescriptor = try? destination.descriptor() {
                copier.setBusyMarker(folderDescriptor)
                if !isMove { _ = fsetxattr(folderDescriptor, Self.partialCopyAttribute, runtime.operationID.uuidString, 36, 0, 0) }
            }
            try source.descend(node.name)
            do {
                for child in node.children {
                    let childRelative = relative.isEmpty ? child.name : relative + "/" + child.name
                    let childName = destinationName(plan, relative: childRelative, sourceName: child.name)
                    let done = try transfer(plan, child, relative: childRelative, source, destination, name: childName,
                                            decision: plan.nested[childRelative] ?? .create, recordsUndo: false)
                    complete = complete && done
                }
                let folderSubject = AttemptSubject(source: sourceURL, destination: destinationURL, isFolder: true,
                                                   sourceVolume: plan.sourceVolume, destinationVolume: plan.destinationVolume)
                _ = try runtime.attempt(folderSubject) { state -> Void in
                    let options = copyOptions(plan, state: state)
                    let folderDescriptor = try destination.descriptor()
                    if marksFolder, !isMove { posix.removeExtendedAttribute(folderDescriptor, Self.partialCopyAttribute) }
                    try copier.finishFolder(source: try source.descriptor(), sourceStatus: node.status, destination: folderDescriptor,
                                            extendedAttributes: options.copiesExtendedAttributes, newCreationDate: options.newCreationDate, path: name)
                    if marksFolder { copier.clearBusyMarker(folderDescriptor) }
                }
            } catch {
                source.ascend()
                throw error
            }
            source.ascend()
        } catch {
            destination.ascend()
            throw error
        }
        destination.ascend()
        runtime.advance(items: 1, current: FileNameCodec.display(fromPOSIX: node.name))
        if isTopLevel {
            if isMove { affected.append(destinationURL) } else { created.append(destinationURL) }
        }
        let destinationState = ItemStates.capture(destinationURL, services: services)
        if isMove {
            if complete {
                try queueSourceDeletion(plan, source: source, name: node.name, isDirectory: true, status: node.status,
                                        destination: destinationURL, isTopLevel: isTopLevel, unlock: false)
            }
        } else if recordsUndo {
            undoItems.append(UndoRecord.Item(before: .absent, after: .path(destinationState)))
            undoPlanIndex.append(plan.index)
        }
        return complete
    }

    private func mergeFolder(_ plan: Planned, _ node: SourceNode, relative: String, _ source: DirectoryCursor, _ destination: DirectoryCursor, name: String) throws -> Bool {
        var complete = true
        try destination.descend(name, call: .create)
        do {
            try source.descend(node.name)
            do {
                for child in node.children {
                    let childRelative = relative.isEmpty ? child.name : relative + "/" + child.name
                    let childName = destinationName(plan, relative: childRelative, sourceName: child.name)
                    let done = try transfer(plan, child, relative: childRelative, source, destination, name: childName,
                                            decision: plan.nested[childRelative] ?? .create, recordsUndo: true)
                    complete = complete && done
                }
                if complete, !isMove, let resumed = job.options.resumedOperationID {
                    try finishResumedFolder(source: source, destination: destination, status: node.status, plan: plan, resumed: resumed)
                }
            } catch {
                source.ascend()
                throw error
            }
            source.ascend()
        } catch {
            destination.ascend()
            throw error
        }
        destination.ascend()
        runtime.advance(items: 1)
        if isMove, complete {
            // The source folder goes once its contents moved; merged folders keep the
            // destination's metadata.
            try queueSourceDeletion(plan, source: source, name: node.name, isDirectory: true, status: node.status,
                                    destination: destination.url(of: name, isDirectory: true), isTopLevel: relative.isEmpty, unlock: false, recordsUndo: false)
        }
        plan.isComplete = plan.isComplete && complete
        if relative.isEmpty { affectedOrCreated(destination.url(of: name, isDirectory: true)) }
        return complete
    }

    /// A folder that a resumed copy completed (OPS-G012): its partial-copy marker and Finder's
    /// busy flag go, and it gets the source folder's metadata like a folder copied in one go.
    private func finishResumedFolder(source: DirectoryCursor, destination: DirectoryCursor, status: stat, plan: Planned, resumed: UUID) throws {
        let folder = try destination.descriptor()
        guard let marker = posix.extendedAttribute(folder, Self.partialCopyAttribute),
              UUID(uuidString: String(decoding: marker, as: UTF8.self)) == resumed else { return }
        posix.removeExtendedAttribute(folder, Self.partialCopyAttribute)
        let options = copyOptions(plan, state: AttemptState())
        try copier.finishFolder(source: try source.descriptor(), sourceStatus: status, destination: folder,
                                extendedAttributes: options.copiesExtendedAttributes, newCreationDate: options.newCreationDate,
                                path: destination.currentPath)
        copier.clearBusyMarker(folder)
    }

    private func affectedOrCreated(_ url: URL) {
        if isMove { affected.append(url) } else { created.append(url) }
    }

    // MARK: Moves within a volume (OPS-053)

    /// Moves one item by renaming it (never overwriting); merged folders move their contents.
    func moveWithinVolume(_ plan: Planned, _ node: SourceNode, relative: String, _ source: DirectoryCursor, _ destination: DirectoryCursor,
                          name: String, decision: Decision, recordsUndo: Bool) throws -> Bool {
        try runtime.checkpoint()
        if plan.skippedPaths.contains(relative) { return false }
        let sourceURL = source.url(of: node.name, isDirectory: node.isContainer)
        let displayName = FileNameCodec.display(fromPOSIX: node.name)
        switch decision {
        case .skip, .alreadyDone:
            plan.isComplete = false
            return false
        case .merge where node.kind == .directory:
            var complete = true
            try destination.descend(name, call: .create)
            do {
                try source.descend(node.name)
                do {
                    for child in node.children {
                        let childRelative = relative.isEmpty ? child.name : relative + "/" + child.name
                        let childName = destinationName(plan, relative: childRelative, sourceName: child.name)
                        let done = try moveWithinVolume(plan, child, relative: childRelative, source, destination, name: childName,
                                                        decision: plan.nested[childRelative] ?? .create, recordsUndo: true)
                        complete = complete && done
                    }
                } catch {
                    source.ascend()
                    throw error
                }
                source.ascend()
            } catch {
                destination.ascend()
                throw error
            }
            destination.ascend()
            if complete {
                // The emptied source folder goes (hidden files moved with the rest, OPS-117).
                let parent = try source.descriptor()
                if unlinkat(parent, node.name, AT_REMOVEDIR) != 0 { complete = false }
            }
            plan.isComplete = plan.isComplete && complete
            if relative.isEmpty { affected.append(destination.url(of: name, isDirectory: true)) }
            runtime.advance(items: 1)
            return complete
        default:
            break
        }
        if node.status.isUserImmutable, !(try confirmLocked(displayName, action: .move)) {
            plan.isComplete = false
            skipped.append(sourceURL)
            return false
        }
        var name = name
        var decision = decision
        let sourceState = ItemStates.capture(sourceURL, services: services)
        while true {
            let destinationURL = destination.url(of: name, isDirectory: node.isContainer)
            let originalState = decision == .replace ? ItemStates.capture(destinationURL, services: services) : nil
            let subject = AttemptSubject(source: sourceURL, destination: destinationURL, isFolder: node.isContainer,
                                         privileged: .move(source: sourceURL, destination: destinationURL),
                                         sourceVolume: plan.sourceVolume, destinationVolume: plan.destinationVolume)
            var attemptedName = name
            let result = try runtime.attempt(subject) { state -> ReplacedOriginal?? in
                if let renamed = state.renamedName { attemptedName = FileNameCodec.posix(fromDisplay: renamed) }
                return try renameItem(node, source: source, destination: destination, name: attemptedName, decision: decision,
                                      capability: plan.destinationVolume, originalState: originalState)
            }
            name = attemptedName
            switch result {
            case .done(.none):
                // The name was taken meanwhile.
                guard let existing = TransferWorker.status(destinationURL.path), let volume = plan.destinationVolume else { continue }
                let existingIsFolder = existing.isDirectory && !SourceDiscovery.isPackage(name: name)
                let kind: ConflictResolution.Kind = node.isFolderForConflicts ? (existingIsFolder ? .folderOntoFolder : .typeMismatch) : (existingIsFolder ? .typeMismatch : .fileOntoFile)
                let conflict = FileConflict(
                    kind: kind, source: sourceURL, destination: destinationURL, sourceName: FileNameCodec.display(fromPOSIX: name),
                    sourceSize: node.isFolderForConflicts ? nil : node.totalBytes, sourceDateModified: node.status.modificationDate,
                    destinationSize: existing.isDirectory ? nil : Int64(existing.st_size), destinationDateModified: existing.modificationDate,
                    destinationHasCoarseTimestamps: volume.hasCoarseTimestamps, sourceDateCreated: node.status.creationDate,
                    destinationDateCreated: existing.creationDate, sourceIsFolder: node.isFolderForConflicts, destinationIsFolder: existingIsFolder
                )
                switch try runtime.resolve([conflict]).first ?? .skip {
                case .replace: decision = .replace
                case .merge where kind == .folderOntoFolder:
                    return try moveWithinVolume(plan, node, relative: relative, source, destination, name: name, decision: .merge, recordsUndo: recordsUndo)
                case .keepBoth:
                    let generator = NameGenerator(style: settings.files.copyNaming == .finder ? .finder : .windows)
                    let folder = destination.currentPath
                    name = FileNameCodec.posix(fromDisplay: generator.uniqueName(for: FileNameCodec.display(fromPOSIX: name), isFolder: node.kind == .directory, strategy: .numbered) {
                        TransferWorker.exists(folder, FileNameCodec.posix(fromDisplay: $0))
                    })
                    decision = .create
                default:
                    plan.isComplete = false
                    skipped.append(sourceURL)
                    return false
                }
            case .done(.some(let replaced)):
                let destinationURL = destination.url(of: name, isDirectory: node.isContainer)
                let destinationState = ItemStates.capture(destinationURL, services: services)
                var moved = JournalEntry(.moved)
                moved.item = sourceURL.path
                moved.folder = destination.currentPath
                moved.name = name
                moved.devIno = node.status.identity
                moved.count = Self.leafCount(node)
                runtime.journal?.append(moved)
                if recordsUndo || replaced != nil {
                    let before: UndoRecord.Placement = job.options.restoresFromTrash ? .trash(sourceState) : .path(sourceState)
                    undoItems.append(UndoRecord.Item(
                        before: before, after: .path(destinationState),
                        replacedOriginal: replaced?.trashedURL != nil ? replaced?.state : nil,
                        replacedOriginalInTrash: replaced?.trashedURL.map { ItemStates.capture($0, services: services) }
                    ))
                    undoPlanIndex.append(plan.index)
                }
                restoredItem(sourceURL)
                if relative.isEmpty { affected.append(destinationURL) }
                runtime.advance(items: node.itemCount, bytes: node.totalBytes, current: displayName)
                return true
            case .elevated:
                notes.append(.administratorRightsUsed)
                if relative.isEmpty { affected.append(destinationURL) }
                runtime.advance(items: node.itemCount, bytes: node.totalBytes, current: displayName)
                return true
            case .skipped(let failure):
                recordSkip(sourceURL, failure: failure)
                plan.isComplete = false
                return false
            }
        }
    }

    /// Renames the item; `.some(nil)` on success without a replace, `.some(original)` after a
    /// replace, `nil` when the name is taken.
    private func renameItem(_ node: SourceNode, source: DirectoryCursor, destination: DirectoryCursor, name: String, decision: Decision,
                            capability: VolumeCapability?, originalState: UndoRecord.ItemState?) throws -> ReplacedOriginal?? {
        guard let capability else { throw EngineIOError.posix(ENODEV, call: .rename, path: name) }
        let sourceDirectory = try source.descriptor()
        let destinationDirectory = try destination.descriptor()
        let folder = destination.currentPath
        let locked = node.status.isUserImmutable
        if locked { try posix.setFlags(sourceDirectory, node.name, node.status.st_flags & ~UInt32(UF_IMMUTABLE), isSymbolicLink: node.kind == .symbolicLink) }
        var movedName: String?
        defer {
            if locked {
                // Lock it again wherever it is now (OPS-118).
                if let movedName { _ = try? posix.setFlags(destinationDirectory, movedName, node.status.st_flags, isSymbolicLink: node.kind == .symbolicLink) }
                else { _ = try? posix.setFlags(sourceDirectory, node.name, node.status.st_flags, isSymbolicLink: node.kind == .symbolicLink) }
            }
        }
        if decision == .replace {
            let tempName = runtime.temporaryNames.next()
            try publisher.publish(from: sourceDirectory, name: node.name, to: destinationDirectory, folder: folder, finalName: tempName,
                                  isDirectory: node.isContainer, capability: capability)
            do {
                let replaced = try publisher.replace(directory: destinationDirectory, folder: folder, tempName: tempName, finalName: name,
                                                     tempIsDirectory: node.isContainer, capability: capability,
                                                     originalState: originalState ?? UndoRecord.ItemState(path: (folder as NSString).appendingPathComponent(name))) // posix-name: POSIX name
                movedName = name
                return .some(replaced)
            } catch {
                // Put the item back where it came from (a crash leaves it for the recovery).
                if simulatedCrash(in: error) == nil { _ = renameat(destinationDirectory, tempName, sourceDirectory, node.name) }
                throw error
            }
        }
        do {
            try publisher.publish(from: sourceDirectory, name: node.name, to: destinationDirectory, folder: folder, finalName: name,
                                  isDirectory: node.isContainer, capability: capability)
        } catch {
            if Self.isNameTaken(error) { return nil }
            throw error
        }
        movedName = name
        return .some(nil)
    }

    // MARK: Locked items (OPS-118)

    /// Asks "“a.txt” is locked. Do you want to move it anyway?"; true for Continue.
    func confirmLocked(_ name: String, action: OperationQuestion.LockedAction) throws -> Bool {
        let answer = try runtime.ask(OperationQuestion(.lockedItem(name: name, action: action)))
        return answer.choice == .continue
    }

    // MARK: Durability of cross-volume moves (OPS-G008)

    func queueSourceDeletion(_ plan: Planned, source: DirectoryCursor, name: String, isDirectory: Bool, status: stat, destination: URL,
                             isTopLevel: Bool, unlock: Bool, recordsUndo: Bool = true, replaced: ReplacedOriginal? = nil) throws {
        let sourceURL = source.url(of: name, isDirectory: isDirectory)
        var state = UndoRecord.ItemState(path: sourceURL.standardizedFileURL.path, volumeUUID: plan.sourceVolume?.uuid)
        if plan.sourceVolume?.supportsPersistentIDs ?? false { state.fileID = UInt64(status.st_ino) }
        if !isDirectory {
            state.size = Int64(status.st_size)
            state.modificationDate = status.modificationDate
        }
        pendingDeletions.append(PendingDeletion(
            rootPath: source.rootPath, components: source.components + [name], isDirectory: isDirectory, sourceState: state,
            destination: destination, plannedIndex: recordsUndo ? plan.index : -1, isTopLevel: isTopLevel, replaced: replaced
        ))
        pendingUnlocks.append(unlock)
        if !isDirectory {
            batchFiles += 1
            batchBytes += Int64(status.st_size)
        }
        let policy = services.durability
        if batchFiles >= policy.maximumFiles || batchBytes >= policy.maximumBytes || ContinuousClock.now - batchStart >= policy.maximumInterval {
            try durabilityBarrier()
        }
    }

    /// Flushes the copies of the batch to the device, journals `batchDurable`, then deletes the
    /// batch's sources and journals `sourceDeleted`.
    func durabilityBarrier() throws {
        defer {
            batchFiles = 0
            batchBytes = 0
            batchStart = ContinuousClock.now
        }
        guard !pendingDeletions.isEmpty else { return }
        let folders = Set(pendingDeletions.map { $0.destination.deletingLastPathComponent().path })
        var flushedDevice = false
        for folder in folders.sorted() {
            guard let descriptor = try? posix.openDirectory(path: folder, call: .fullFlush) else { continue }
            if !flushedDevice {
                try posix.fullFlush(descriptor.fd, path: folder)
                flushedDevice = true
            } else {
                try posix.flush(descriptor.fd, path: folder)
            }
        }
        var batch = JournalEntry(.batchDurable)
        batch.count = pendingDeletions.count
        runtime.journal?.append(batch)
        runtime.journal?.makeDurable()
        let deletions = pendingDeletions
        let unlocks = pendingUnlocks
        pendingDeletions.removeAll()
        pendingUnlocks.removeAll()
        for (deletion, unlock) in zip(deletions, unlocks) {
            try runtime.checkpointIgnoringCancel()
            let removed = try deleteSource(deletion, unlock: unlock)
            guard removed else {
                if deletion.plannedIndex >= 0 { markIncomplete(deletion.plannedIndex) }
                if !deletion.isDirectory {
                    // The source stayed: the item is a copy now.
                    let destinationState = ItemStates.capture(deletion.destination, services: services)
                    undoItems.append(UndoRecord.Item(
                        before: .absent, after: .path(destinationState),
                        replacedOriginal: deletion.replaced?.trashedURL != nil ? deletion.replaced?.state : nil,
                        replacedOriginalInTrash: deletion.replaced?.trashedURL.map { ItemStates.capture($0, services: services) }
                    ))
                    undoPlanIndex.append(-1)
                }
                continue
            }
            var entry = JournalEntry(.sourceDeleted)
            entry.item = deletion.sourceState.path
            runtime.journal?.append(entry)
            restoredItem(URL(fileURLWithPath: deletion.sourceState.path))
            guard deletion.plannedIndex >= 0 else { continue }
            let destinationState = ItemStates.capture(deletion.destination, services: services)
            let before: UndoRecord.Placement = job.options.restoresFromTrash ? .trash(deletion.sourceState) : .path(deletion.sourceState)
            undoItems.append(UndoRecord.Item(
                before: before, after: .path(destinationState),
                replacedOriginal: deletion.replaced?.trashedURL != nil ? deletion.replaced?.state : nil,
                replacedOriginalInTrash: deletion.replaced?.trashedURL.map { ItemStates.capture($0, services: services) }
            ))
            undoPlanIndex.append(deletion.isTopLevel ? -(deletion.plannedIndex + 2) : deletion.plannedIndex)
        }
        runtime.journal?.barrier()
    }

    private func markIncomplete(_ index: Int) {
        incompletePlans.insert(index)
    }

    /// Deletes one moved source; `false` when it stays (the item is a copy then). Throws only an
    /// injected crash point.
    private func deleteSource(_ deletion: PendingDeletion, unlock: Bool) throws -> Bool {
        let path = deletion.sourceState.path
        let parentComponents = Array(deletion.components.dropLast())
        guard let name = deletion.components.last else { return false }
        do {
            let cursor = try DirectoryCursor(rootPath: deletion.rootPath, posix: posix, maximumOpen: 4, call: .readMetadata)
            for component in parentComponents { try cursor.descend(component, call: .readMetadata) }
            let parent = try cursor.descriptor()
            guard let info = try posix.status(parent, name) else { return true }
            if deletion.isDirectory {
                if unlinkat(parent, name, AT_REMOVEDIR) == 0 { return true }
                if errno == ENOTEMPTY || errno == EEXIST { return false }
                throw EngineIOError.posix(errno, call: .removeDirectory, path: path)
            }
            if unlock, info.isUserImmutable { try posix.setFlags(parent, name, info.st_flags & ~UInt32(UF_IMMUTABLE), isSymbolicLink: info.isSymbolicLink) }
            try posix.unlink(parent, name)
            return true
        } catch {
            if let crash = simulatedCrash(in: error) { throw crash }
            Log.ops.error("A moved source could not be deleted (\(path, privacy: .private)): \(ExplorerError.logDescription(of: error), privacy: .public)")
            failures.append(OperationFailure(error: ExplorerError(error, url: URL(fileURLWithPath: path)), item: URL(fileURLWithPath: path)))
            return false
        }
    }

    func finishDurability() throws {
        guard isMove else { return }
        try durabilityBarrier()
    }

    /// On cancel, completed copies of a move are durable-flushed and their sources deleted (the
    /// completed items stay moved, OPS-044).
    func completePendingMovesAfterCancel() {
        do {
            try durabilityBarrier()
        } catch {
            Log.ops.error("Finishing the moved items after a cancel failed: \(ExplorerError.logDescription(of: error), privacy: .public)")
        }
    }

    /// The final flush of removable, external and network destinations ("Finishing…", OPS-G008).
    func finalFlush() throws {
        guard !flushFolders.isEmpty else { return }
        runtime.context.setStatusDetail(.finishing)
        defer { runtime.context.setStatusDetail(nil) }
        var devices: Set<Int64> = []
        for (folder, volume) in flushFolders.sorted(by: { $0.key < $1.key }) where !devices.contains(volume.device) {
            devices.insert(volume.device)
            guard let descriptor = try? posix.openDirectory(path: folder, call: .fullFlush) else { continue }
            try posix.fullFlush(descriptor.fd, path: folder)
        }
    }

    // MARK: Helpers

    func copyOptions(_ plan: Planned, state: AttemptState) -> CopyOptions {
        var options = CopyOptions()
        let native = plan.destinationVolume?.storesExtendedAttributesNatively ?? true
        options.copiesExtendedAttributes = native || !settings.files.avoidAppleDoubleFiles
        options.newCreationDate = settings.files.copiesGetNewCreationDate ? services.now() : nil
        options.blockSize = state.blockSize
        options.rescue = state.rescue
        return options
    }

    /// The download phase (OPS-058, DEV-066): before anything is copied, the cloud-only items
    /// among the sources are downloaded, the row reading "Downloading 3 items from iCloud
    /// Drive…" / „3 Objekte werden aus iCloud Drive geladen …“ (one group per provider). It can
    /// be cancelled. An item whose download fails here is downloaded again when it is copied,
    /// where its error gets the usual Skip / Try Again handling.
    func downloadCloudOnlyItems(_ active: [Planned]) throws {
        var groups: [(provider: String, urls: [URL])] = []
        for plan in active where !(isMove && plan.sameVolume) {
            guard let node = plan.node else { continue }
            collectCloudOnly(node, url: plan.sourceURL, isTopLevel: true, into: &groups)
        }
        guard !groups.isEmpty else { return }
        defer { runtime.context.setStatusDetail(nil) }
        let context = runtime.context
        for group in groups {
            runtime.context.setStatusDetail(.downloading(itemCount: group.urls.count, providerName: group.provider))
            for url in group.urls {
                try runtime.checkpoint()
                do {
                    try services.ubiquity.download(url) { context.isCancellationRequested }
                    downloadedPlaceholders.insert(url.path)
                } catch {
                    try runtime.checkpoint()
                    Log.ops.error("A cloud-only item could not be downloaded before the copy: \(ExplorerError.logDescription(of: error), privacy: .public)")
                }
            }
        }
    }

    /// Adds the cloud-only items of a source tree (a dataless folder counts as one item and is
    /// downloaded with its contents).
    private func collectCloudOnly(_ node: SourceNode, url: URL, isTopLevel: Bool, into groups: inout [(provider: String, urls: [URL])]) {
        var dataless = node.status.isDataless
        var provider: String?
        if isTopLevel || dataless {
            let info = services.ubiquity.info(for: url)
            dataless = dataless || info.isDataless
            provider = info.providerName
        }
        if dataless {
            let name = provider ?? loc("ops.provider.defaultName")
            if let index = groups.firstIndex(where: { $0.provider == name }) {
                groups[index].urls.append(url)
            } else {
                groups.append((name, [url]))
            }
            return
        }
        guard node.kind == .directory || node.kind == .package else { return }
        for child in node.children {
            collectCloudOnly(child, url: url.appending(component: child.name, directoryHint: child.isContainer ? .isDirectory : .notDirectory), // posix-name: readdir name
                             isTopLevel: false, into: &groups)
        }
    }

    /// Downloads a cloud-only item right before it is copied, when the download phase did not
    /// (it failed there, or the provider evicted the item again).
    private func downloadIfNeeded(_ node: SourceNode, url: URL, isTopLevel: Bool) throws {
        var dataless = node.status.isDataless
        var provider: String?
        if isTopLevel || dataless {
            let info = services.ubiquity.info(for: url)
            dataless = info.isDataless || (dataless && !downloadedPlaceholders.contains(url.path))
            provider = info.providerName
        }
        guard dataless else { return }
        runtime.context.setStatusDetail(.downloading(itemCount: 1, providerName: provider ?? loc("ops.provider.defaultName")))
        defer { runtime.context.setStatusDetail(nil) }
        let context = runtime.context
        try services.ubiquity.download(url) { context.isCancellationRequested }
    }

    private func setFlagsOfCurrent(_ cursor: DirectoryCursor, _ flags: UInt32) -> Bool {
        guard let descriptor = try? cursor.descriptor() else { return false }
        return fchflags(descriptor, flags) == 0
    }

    private func commit(_ plan: Planned, sourceURL: URL, sourceStatus: stat, folder: String, name: String, identity: FileIdentity,
                        size: Int64, modification: Int64, relative: String) {
        var entry = JournalEntry(.committed)
        entry.folder = folder
        entry.name = name
        entry.devIno = identity
        entry.size = size
        entry.mtimeNs = modification
        entry.item = sourceURL.path
        entry.relPath = relative
        entry.sourceSize = Int64(sourceStatus.st_size)
        entry.sourceMtimeNs = sourceStatus.modificationNanoseconds
        entry.sourceDevIno = sourceStatus.identity
        runtime.journal?.append(entry)
    }

    /// Removes the ledger record of an item restored from the Trash (DEV-099).
    func restoredItem(_ sourceURL: URL) {
        guard let id = job.options.restoredLedgerRecords[sourceURL.standardizedFileURL] ?? job.options.restoredLedgerRecords[sourceURL] else { return }
        restoredRecordIDs.insert(id)
    }

    static func isNameTaken(_ error: any Error) -> Bool {
        (error as? EngineIOError)?.code == EEXIST
    }

    static func isCloneUnsupported(_ error: any Error) -> Bool {
        guard let code = (error as? EngineIOError)?.code else { return false }
        return code == ENOTSUP || code == EXDEV || code == EOPNOTSUPP || code == EINVAL
    }

    // MARK: Outcome

    func makeOutcome(cancelled: Bool) -> OperationOutcome {
        if let name = dropBoxName {
            notes.append(.putIntoDropBox(count: max(dropBoxCount, created.count + affected.count), folderName: name))
        }
        if !restoredRecordIDs.isEmpty { services.ledger.remove(ids: restoredRecordIDs) }
        var outcome = OperationOutcome(
            createdItems: created, affectedItems: affected, skippedItems: skipped, failures: failures, undo: nil,
            wasCancelled: cancelled, notes: notes, suppressesSelection: suppressesSelection
        )
        let items = Self.withoutNestedItems(collapsedUndoItems())
        if job.kind.isUndoable, !items.isEmpty, !notes.contains(.administratorRightsUsed) {
            outcome.undo = UndoRecord(kind: job.kind, items: items, date: services.now())
        }
        return outcome
    }

    /// Drops items that move back with a folder item of the same record: an item whose before
    /// and after places lie inside another item's before and after places at the same relative
    /// path (a nested folder that moved completely across volumes, while its parent did not).
    /// Items that replaced something keep their own entry, so the replaced original comes back.
    static func withoutNestedItems(_ items: [UndoRecord.Item]) -> [UndoRecord.Item] {
        let containers: [(before: String, after: String)] = items.compactMap { item in
            guard let before = item.before.state?.path, let after = item.after.state?.path else { return nil }
            return (before, after)
        }
        guard containers.count > 1 else { return items }
        return items.filter { item in
            guard item.replacedOriginal == nil, let before = item.before.state?.path, let after = item.after.state?.path else { return true }
            return !containers.contains { container in
                guard before.hasPrefix(container.before + "/"), after.hasPrefix(container.after + "/") else { return false }
                return before.dropFirst(container.before.count) == after.dropFirst(container.after.count)
            }
        }
    }

    /// Cross-volume moves record every moved file; a top-level folder that moved completely is
    /// one item again (moving it back moves the whole folder).
    private func collapsedUndoItems() -> [UndoRecord.Item] {
        var result: [UndoRecord.Item] = []
        var collapsed: Set<Int> = []
        for (item, marker) in zip(undoItems, undoPlanIndex) where marker <= -2 {
            let index = -(marker + 2)
            guard !incompletePlans.contains(index) else { continue }
            collapsed.insert(index)
            result.append(item)
        }
        for (item, marker) in zip(undoItems, undoPlanIndex) {
            if marker <= -2 {
                let index = -(marker + 2)
                if !collapsed.contains(index) { result.append(item) }
                continue
            }
            if marker >= 0, collapsed.contains(marker) { continue }
            result.append(item)
        }
        return result
    }
}

extension JobRuntime {
    /// Waits while paused but lets a cancelled job finish its durability step.
    func checkpointIgnoringCancel() throws {
        do {
            try context.waitWhilePausedBlocking()
        } catch is CancellationError {
            return
        }
    }
}
