import AppKit
import CoreServices
import ExplorerCore
import Foundation

/// The Automation (Apple Events) permission for one target app (DEV-202).
public enum AutomationPermission: String, Sendable, Hashable {
    /// The user allowed MacExplorer to control the app.
    case granted
    /// The user denied it (`errAEEventNotPermitted`, −1743).
    case denied
    /// The user has not been asked yet (`errAEEventWouldRequireUserConsent`, −1744).
    case notDetermined
    /// The target app is not running (`procNotFound`, −600), so the state is unknown.
    case targetNotRunning
}

/// A four-character Apple Event code ("misc", "mvis").
public struct AppleEventCode: Hashable, Sendable, CustomStringConvertible, ExpressibleByStringLiteral {
    public let rawValue: OSType

    /// The code of up to four ASCII characters; shorter codes are padded with spaces.
    public init(_ text: String) {
        let scalars = Array(text.unicodeScalars.prefix(4))
        var value: OSType = 0
        for index in 0..<4 {
            value = (value << 8) | OSType(index < scalars.count ? scalars[index].value & 0xFF : 0x20)
        }
        rawValue = value
    }

    public init(stringLiteral value: String) { self.init(value) }

    public init(rawValue: OSType) { self.rawValue = rawValue }

    public var description: String {
        let bytes = [24, 16, 8, 0].map { UInt8((rawValue >> OSType($0)) & 0xFF) }
        return String(decoding: bytes, as: UTF8.self)
    }
}

/// An Apple Event MacExplorer sends: the target app, the event and its parameters.
public struct AppleEventRequest: Sendable, Hashable {
    /// The direct object of the event.
    public enum DirectObject: Sendable, Hashable {
        case none
        /// A list of file URLs (`reveal`, `open`, `print`, `select`).
        case files([URL])
        /// A property of an item: `comment of <file>` (`property` = "comt").
        case property(AppleEventCode, ofFile: URL)
    }

    public var targetBundleIdentifier: String
    public var eventClass: AppleEventCode
    public var eventID: AppleEventCode
    public var directObject: DirectObject
    /// The `data` parameter (`set … to <text>`).
    public var textData: String?
    /// Launch the target first when it is not running.
    public var launchesTarget: Bool
    /// The reply timeout.
    public var timeout: Duration

    public init(
        targetBundleIdentifier: String, eventClass: AppleEventCode, eventID: AppleEventCode, directObject: DirectObject = .none,
        textData: String? = nil, launchesTarget: Bool = false, timeout: Duration = .seconds(10)
    ) {
        self.targetBundleIdentifier = targetBundleIdentifier
        self.eventClass = eventClass
        self.eventID = eventID
        self.directObject = directObject
        self.textData = textData
        self.launchesTarget = launchesTarget
        self.timeout = timeout
    }

    // MARK: Finder events (DEV-203, DEV-106, D-51)

    /// Finder's bundle identifier.
    public static let finderBundleIdentifier = "com.apple.finder"

    /// `reveal` (`miscmvis`): Finder shows the items selected in their folder.
    public static func finderReveal(_ urls: [URL]) -> AppleEventRequest {
        AppleEventRequest(targetBundleIdentifier: finderBundleIdentifier, eventClass: "misc", eventID: "mvis", directObject: .files(urls))
    }

    /// `activate` (`miscactv`): brings Finder to the front.
    public static func finderActivate() -> AppleEventRequest {
        AppleEventRequest(targetBundleIdentifier: finderBundleIdentifier, eventClass: "misc", eventID: "actv")
    }

    /// `empty trash` (`fndrempt`, DEV-106 "Empty Trash with Finder").
    public static func finderEmptyTrash() -> AppleEventRequest {
        AppleEventRequest(targetBundleIdentifier: finderBundleIdentifier, eventClass: "fndr", eventID: "empt", timeout: .seconds(60))
    }

    /// `set comment of <file> to <text>` (`coresetd`, D-51): Finder shows the comment in Get Info.
    public static func finderSetComment(_ comment: String, of url: URL) -> AppleEventRequest {
        AppleEventRequest(targetBundleIdentifier: finderBundleIdentifier, eventClass: "core", eventID: "setd",
                          directObject: .property("comt", ofFile: url), textData: comment)
    }

    /// `print` (`aevtpdoc`) to the owning app (DEV-147).
    public static func printDocuments(_ urls: [URL], bundleIdentifier: String) -> AppleEventRequest {
        AppleEventRequest(targetBundleIdentifier: bundleIdentifier, eventClass: "aevt", eventID: "pdoc", directObject: .files(urls),
                          launchesTarget: true, timeout: .seconds(30))
    }
}

/// Sends Apple Events and asks for the Automation permission; tests inject a fake transport,
/// so no real event is ever sent from tests.
public protocol AppleEventTransport: Sendable {
    /// The permission state; with `askUserIfNeeded` the system consent prompt may appear
    /// (this call then blocks until the user answers).
    func permission(forBundleIdentifier bundleIdentifier: String, askUserIfNeeded: Bool) -> AutomationPermission
    /// Sends the event and waits for the reply; throws the `OSStatus` error of the reply.
    func send(_ request: AppleEventRequest) throws
}

/// The production transport on `AEDeterminePermissionToAutomateTarget` and
/// `NSAppleEventDescriptor.sendEvent(options:timeout:)`.
public struct SystemAppleEventTransport: AppleEventTransport {
    public init() {}

    public func permission(forBundleIdentifier bundleIdentifier: String, askUserIfNeeded: Bool) -> AutomationPermission {
        let target = NSAppleEventDescriptor(bundleIdentifier: bundleIdentifier)
        guard let descriptor = target.aeDesc else { return .notDetermined }
        let status = AEDeterminePermissionToAutomateTarget(descriptor, typeWildCard, typeWildCard, askUserIfNeeded)
        return AppleEventsClient.permission(for: status)
    }

    public func send(_ request: AppleEventRequest) throws {
        let event = Self.descriptor(for: request)
        let seconds = Double(request.timeout.components.seconds) + Double(request.timeout.components.attoseconds) / 1e18
        _ = try event.sendEvent(options: [.waitForReply, .canInteract], timeout: seconds)
    }

    /// Builds the event descriptor of a request.
    public static func descriptor(for request: AppleEventRequest) -> NSAppleEventDescriptor {
        let target = NSAppleEventDescriptor(bundleIdentifier: request.targetBundleIdentifier)
        let event = NSAppleEventDescriptor(
            eventClass: request.eventClass.rawValue, eventID: request.eventID.rawValue, targetDescriptor: target,
            returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID)
        )
        switch request.directObject {
        case .none:
            break
        case .files(let urls):
            let list = NSAppleEventDescriptor.list()
            for (index, url) in urls.enumerated() {
                list.insert(NSAppleEventDescriptor(fileURL: url), at: index + 1)
            }
            event.setParam(list, forKeyword: keyDirectObject)
        case .property(let property, let url):
            event.setParam(propertySpecifier(property.rawValue, of: NSAppleEventDescriptor(fileURL: url)), forKeyword: keyDirectObject)
        }
        if let textData = request.textData {
            event.setParam(NSAppleEventDescriptor(string: textData), forKeyword: keyAEData)
        }
        return event
    }

    /// `obj { want: prop, from: <container>, form: prop, seld: <property> }`.
    static func propertySpecifier(_ property: OSType, of container: NSAppleEventDescriptor) -> NSAppleEventDescriptor {
        let record = NSAppleEventDescriptor.record()
        let specifier = record.coerce(toDescriptorType: typeObjectSpecifier) ?? record
        specifier.setDescriptor(NSAppleEventDescriptor(typeCode: OSType(cProperty)), forKeyword: AEKeyword(keyAEDesiredClass))
        specifier.setDescriptor(NSAppleEventDescriptor(enumCode: OSType(formPropertyID)), forKeyword: AEKeyword(keyAEKeyForm))
        specifier.setDescriptor(NSAppleEventDescriptor(typeCode: property), forKeyword: AEKeyword(keyAEKeyData))
        specifier.setDescriptor(container, forKeyword: AEKeyword(keyAEContainer))
        return specifier
    }
}

/// Sends the optional Apple Events of MacExplorer (DEV-202): Finder fallbacks (reveal with
/// selection, empty Trash without Full Disk Access, Finder comments) and printing through the
/// owning app.
///
/// Rules: events are only sent for an explicit user action, never at launch; the permission
/// is requested lazily on first use (the system asks once per target app); a denial is
/// reported as ``ExplorerError`` `privacyDenied` naming the app, with ``denialMessage(appName:)``
/// and the Automation pane.
public final class AppleEventsClient: Sendable {
    /// `errAEEventNotPermitted`.
    public static let notPermittedStatus: OSStatus = -1743
    /// `errAEEventWouldRequireUserConsent`.
    public static let requiresConsentStatus: OSStatus = -1744
    /// `procNotFound`.
    public static let processNotFoundStatus: OSStatus = -600

    private let transport: any AppleEventTransport
    private let workspace: any WorkspaceClient
    private let metadata: ApplicationMetadataReader
    private let queue = IntegrationSupport.makeQueue("appleEvents")

    public init(
        transport: any AppleEventTransport = SystemAppleEventTransport(),
        workspace: any WorkspaceClient = SystemWorkspace(),
        metadata: ApplicationMetadataReader = ApplicationMetadataReader()
    ) {
        self.transport = transport
        self.workspace = workspace
        self.metadata = metadata
    }

    /// The permission state without prompting.
    public func permission(forBundleIdentifier bundleIdentifier: String) async -> AutomationPermission {
        let transport = transport
        return await IntegrationSupport.run(on: queue) { transport.permission(forBundleIdentifier: bundleIdentifier, askUserIfNeeded: false) }
    }

    /// Asks for the permission when it was never decided (the system prompt appears once per
    /// app) and returns the resulting state.
    public func requestPermission(forBundleIdentifier bundleIdentifier: String) async -> AutomationPermission {
        let transport = transport
        return await IntegrationSupport.run(on: queue) { transport.permission(forBundleIdentifier: bundleIdentifier, askUserIfNeeded: true) }
    }

    /// Sends an event. A target that is not running is launched first when the request says so
    /// (and the event is retried once). Errors: `privacyDenied` for a denied permission,
    /// `notFound` for a missing app, `timeout`, otherwise `underlying` with the `OSStatus`.
    public func send(_ request: AppleEventRequest) async throws(ExplorerError) {
        let transport = transport
        do {
            try await IntegrationSupport.run(on: queue) { try transport.send(request) }
            return
        } catch {
            let status = Self.status(of: error)
            if status == Self.processNotFoundStatus, request.launchesTarget {
                try await launch(request.targetBundleIdentifier)
                do {
                    try await IntegrationSupport.run(on: queue) { try transport.send(request) }
                    return
                } catch {
                    throw await mapped(error, request: request)
                }
            }
            throw await mapped(error, request: request)
        }
    }

    /// "MacExplorer isn’t allowed to control “Music”. You can allow it in System Settings ▸
    /// Privacy & Security ▸ Automation." (DEV-202).
    public static func denialMessage(appName: String) -> String {
        loc("appleEvents.denied \(appName)")
    }

    /// The permission of an `OSStatus` returned by `AEDeterminePermissionToAutomateTarget`.
    public static func permission(for status: OSStatus) -> AutomationPermission {
        switch status {
        case noErr: .granted
        case notPermittedStatus: .denied
        case requiresConsentStatus: .notDetermined
        case processNotFoundStatus: .targetNotRunning
        default: .denied
        }
    }

    /// The `OSStatus` behind an error of `sendEvent` (domain `NSOSStatusErrorDomain`).
    static func status(of error: any Error) -> OSStatus? {
        let nsError = error as NSError
        guard nsError.domain == NSOSStatusErrorDomain else { return nil }
        return OSStatus(truncatingIfNeeded: nsError.code)
    }

    private func launch(_ bundleIdentifier: String) async throws(ExplorerError) {
        let workspace = workspace
        guard let url = await IntegrationSupport.run(on: queue, { workspace.applicationURL(bundleIdentifier: bundleIdentifier) }) else {
            throw ExplorerError(.notFound, itemName: bundleIdentifier)
        }
        do {
            try await workspace.openApplication(at: url, options: AppOpenOptions(activates: false, addsToRecentItems: false))
        } catch {
            throw ExplorerError(error, url: url)
        }
    }

    private func mapped(_ error: any Error, request: AppleEventRequest) async -> ExplorerError {
        let appName = await applicationName(request.targetBundleIdentifier)
        let status = Self.status(of: error)
        var result: ExplorerError
        switch status {
        case Self.notPermittedStatus?, Self.requiresConsentStatus?:
            result = ExplorerError(.privacyDenied, itemName: appName, domain: NSOSStatusErrorDomain, code: Int(status ?? 0),
                                   underlyingDescription: Self.denialMessage(appName: appName))
        case Self.processNotFoundStatus?:
            result = ExplorerError(.notFound, itemName: appName, domain: NSOSStatusErrorDomain, code: Int(status ?? 0))
        case OSStatus(errAETimeout)?:
            result = ExplorerError(.timeout, itemName: appName, domain: NSOSStatusErrorDomain, code: Int(errAETimeout))
        default:
            result = ExplorerError(error)
            result.itemName = appName
        }
        Log.error(result, category: .system, context: "Apple Event \(request.eventClass)\(request.eventID) failed")
        return result
    }

    private func applicationName(_ bundleIdentifier: String) async -> String {
        let workspace = workspace, metadata = metadata
        return await IntegrationSupport.run(on: queue) {
            workspace.applicationURL(bundleIdentifier: bundleIdentifier).map { metadata.info(for: $0).name } ?? bundleIdentifier
        }
    }
}
