import AppKit
import ExplorerCore
import ExplorerModel
import ExplorerPreview
import Foundation
import UniformTypeIdentifiers

/// The media commands (DEV-146 … DEV-149, MAC-G005, MAC-G006): Play, Play All, Play on AirPlay
/// Device…, Add to Music Playlist… and Slide Show (⌥⌘Y).
///
/// Play and Play All use the built-in player of Quick Look (Play All plays every audio and video
/// file of the folder in name order); AirPlay opens QuickTime Player, whose controls choose the
/// device; Add to Music adds the files to the Music library through Music's Apple Event.
final class MediaCommands: CommandHandler {
    let environment: CommandEnvironment

    init(environment: CommandEnvironment) {
        self.environment = environment
    }

    let commandIDs: [CommandID] = [.mediaMenu, .mediaPlay, .mediaPlayAll, .mediaPlayOnAirPlay, .mediaAddToMusicPlaylist, .mediaSlideShow]

    /// QuickTime Player (AirPlay).
    static let quickTimeBundleIdentifier = "com.apple.QuickTimePlayerX"

    /// Whether an item is an audio or video file.
    static func isMedia(_ item: FileItem) -> Bool {
        guard !item.isFolderLike else { return false }
        return ImageCommands.contentType(of: item)?.conforms(to: .audiovisualContent) == true
    }

    /// The selected media files, `nil` unless every targeted item is one.
    static func media(in context: CommandContext) -> [FileItem]? {
        let files = context.fileItems.filter { $0.archivePath == nil }
        guard !files.isEmpty, files.count == context.items.count, files.allSatisfy(isMedia) else { return nil }
        return files
    }

    /// The media files of the tab's folder in name order.
    static func folderMedia(in context: CommandContext) -> [FileItem] {
        guard let tab = context.tab else { return [] }
        let compare = NaturalCompare()
        return tab.contents.snapshot.items.filter(isMedia).sorted { compare.compare($0.displayName, $1.displayName) == .orderedAscending }
    }

    // MARK: Validation

    func state(for command: CommandID, in context: CommandContext) -> CommandState {
        switch command {
        case .mediaMenu:
            return .enabledIf(Self.media(in: context) != nil)
        case .mediaPlay:
            return .enabledIf(Self.media(in: context) != nil && context.window?.preview != nil)
        case .mediaPlayAll:
            return .enabledIf(context.window?.preview != nil && !Self.folderMedia(in: context).isEmpty)
        case .mediaPlayOnAirPlay:
            guard let media = Self.media(in: context) else { return .disabled }
            return .enabledIf(media.count == 1)
        case .mediaAddToMusicPlaylist:
            guard let media = Self.media(in: context), environment.music != nil else { return .disabled }
            return .enabledIf(media.allSatisfy { ImageCommands.contentType(of: $0)?.conforms(to: .audio) == true })
        case .mediaSlideShow:
            guard let tab = context.tab else { return .disabled }
            if environment.slideShow == nil { return .enabledIf(tab.window?.preview != nil && !tab.selection.isEmpty) }
            return .enabledIf(!tab.contents.snapshot.items.isEmpty)
        default:
            return .disabled
        }
    }

    // MARK: Performing

    func perform(_ command: CommandID, in context: CommandContext) async -> CommandResult {
        let app = context.app
        switch command {
        case .mediaMenu:
            return .performed
        case .mediaPlay:
            guard let media = Self.media(in: context) else { return .unavailable }
            return await play(media, in: context)
        case .mediaPlayAll:
            return await play(Self.folderMedia(in: context), in: context)
        case .mediaPlayOnAirPlay:
            guard let item = Self.media(in: context)?.first else { return .unavailable }
            guard let player = await InstalledApplications.url(forBundleIdentifier: Self.quickTimeBundleIdentifier) else {
                await app.openIntents.openFiles([item.url], window: context.window)
                return .performed
            }
            await app.openIntents.open([item.url], withApplication: player, window: context.window)
        case .mediaAddToMusicPlaylist:
            return await addToMusic(in: context)
        case .mediaSlideShow:
            return await slideShow(in: context)
        default:
            return .unhandled
        }
        return .performed
    }

    /// The Quick Look player over the files (one after the other with ←/→).
    private func play(_ media: [FileItem], in context: CommandContext) async -> CommandResult {
        guard !media.isEmpty, let tab = context.tab, let preview = tab.window?.preview,
              let snapshot = await context.app.quickLook.snapshot(selection: media, focused: media.first?.id, visible: media, location: tab.location,
                                                                  isCollection: true) else { return .unavailable }
        preview.openQuickLook(snapshot, fullScreen: false)
        return .performed
    }

    /// The option of the playlist sheet that only imports into the library.
    static let libraryOnlyOption = "library"

    /// The playlist sheet of Add to Music Playlist…: the library only, then every playlist that
    /// takes songs; the first playlist is preselected.
    static func playlistRequest(_ playlists: [String]) -> OptionChoiceRequest {
        let options = [OptionChoiceRequest.Option(id: libraryOnlyOption, title: CommandTexts.musicLibraryOnly)]
            + playlists.enumerated().map { OptionChoiceRequest.Option(id: "playlist.\($0.offset)", title: $0.element) }
        return OptionChoiceRequest(title: DriveCommands.withoutEllipsis(CommandCatalog.title(of: .mediaAddToMusicPlaylist)),
                                   label: CommandTexts.musicPlaylistLabel, options: options, selectedID: options.dropFirst().first?.id ?? libraryOnlyOption,
                                   confirmTitle: CommandTexts.musicAddButton)
    }

    /// Add to Music Playlist… (DEV-149): the user chooses a playlist (or the library only);
    /// Music imports the files and adds them to it. A denied Automation permission shows the
    /// guidance with Open Privacy Settings.
    private func addToMusic(in context: CommandContext) async -> CommandResult {
        let app = context.app
        guard let media = Self.media(in: context), let music = environment.music else { return .unavailable }
        let urls = media.map(\.url)
        do throws(ExplorerError) {
            let playlists = try await music.playlists()
            var playlist: String?
            if !playlists.isEmpty, let panels = environment.panels {
                switch await panels.chooseOption(Self.playlistRequest(playlists), anchor: context.dialogAnchor) {
                case .cancelled:
                    return .cancelled
                case .unsupported:
                    break
                case .chosen(let id):
                    if id != Self.libraryOnlyOption, let index = Int(id.dropFirst("playlist.".count)), playlists.indices.contains(index) {
                        playlist = playlists[index]
                    }
                }
            }
            if let playlist {
                try await music.add(urls, toPlaylist: playlist)
                context.report(CommandTexts.addedToPlaylist(playlist))
            } else {
                try await music.addToMusic(urls)
                context.report(CommandTexts.addedToMusic(media.count))
            }
        } catch {
            guard error.kind == .privacyDenied, let dialogs = app.dialogs else {
                context.report(error)
                return .performed
            }
            let request = AlertRequest(message: error.message, informativeText: CommandTexts.automationGuidance("Music"), buttons: [
                AlertButton(id: "settings", title: CommandTexts.openPrivacySettingsButton, role: .default), .ok,
            ], style: .warning)
            if await dialogs.showAlert(request, anchor: context.dialogAnchor).buttonID == "settings" {
                if let links = environment.systemLinks {
                    await links.open(.automation)
                } else {
                    _ = await app.services.privacy.openPrivacySettings(for: .automation)
                }
            }
        }
        return .performed
    }

    /// Slide Show (DEV-146): the selected images (two or more), else every image of the folder
    /// from the selected one; without images Quick Look opens in full screen (MAC-G005).
    private func slideShow(in context: CommandContext) async -> CommandResult {
        guard let tab = context.tab else { return .unavailable }
        let selection = tab.selection.selectedItems.map(\.url)
        let folderItems = tab.contents.snapshot.items.filter { $0.kind != .virtual && !$0.isFolderLike }.map(\.url)
        if let slideShow = environment.slideShow, let show = SlideShowModel.items(selection: selection, folderItems: folderItems) {
            slideShow.startSlideShow(of: show.items, startIndex: show.start)
            return .performed
        }
        return await context.app.quickLook.toggle(in: tab, fullScreen: true) ? .performed : .unavailable
    }
}
