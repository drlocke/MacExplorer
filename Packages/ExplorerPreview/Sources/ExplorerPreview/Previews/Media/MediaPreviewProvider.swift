import Accessibility
import AppKit
import AVFoundation
import AVKit
import ExplorerCore
import Foundation
import ImageIO

/// A playable audio or video file (PANE-087).
public struct MediaPreviewContent: PreviewContent {
    public let providerID: PreviewProviderID = .media
    public var item: PreviewItem
    /// The file has no video track.
    public var isAudio: Bool
    /// The duration in seconds, when known.
    public var duration: Double?
    public var title: String?
    public var artist: String?
    public var album: String?
    /// Embedded artwork (audio, PANE-087).
    public var artwork: CGImage?
    /// The asset has subtitles or captions (A11Y-G120: the media-options button appears).
    public var hasLegibleOptions: Bool
    /// The asset has alternative audio (audio descriptions, languages).
    public var hasAudibleOptions: Bool

    /// "Title — Artist · 3:12" for the audio header.
    public var summary: String {
        var parts: [String] = []
        if let artist, !artist.isEmpty { parts.append(artist) }
        if let album, !album.isEmpty { parts.append(album) }
        if let duration { parts.append(MediaDurationFormatter.string(seconds: duration)) }
        return parts.joined(separator: " · ")
    }

    @MainActor
    public func makeViewController(context: PreviewViewContext) -> PreviewContentViewController {
        MediaPreviewViewController(content: self, context: context)
    }
}

/// Audio and video through AVFoundation (PANE-087, A11Y-G120, DEV-148). Containers the system
/// cannot play (MKV, AVI, WMV, most WebM) show "No preview available." with the hint to open
/// them in another app.
public struct MediaPreviewProvider: PreviewProvider {
    public let id: PreviewProviderID = .media
    public init() {}
    public var displayName: String { loc("preview.previewer.media") }

    /// Containers AVFoundation does not open; recognized so the hint appears without probing.
    static let unsupportedContainers: Set<String> = ["mkv", "mka", "mk3d", "avi", "wmv", "wma", "asf", "flv", "f4v", "rm", "rmvb", "vob", "ogv", "divx", "3gp2"]

    public func canPreview(_ item: PreviewItem) -> Bool {
        if Self.unsupportedContainers.contains(item.fileExtension) || item.fileExtension == "webm" || item.fileExtension == "ogg" { return true }
        return item.conforms(to: .audiovisualContent) || item.conforms(to: .audio) || item.conforms(to: .movie)
    }

    public func prepare(_ item: PreviewItem, context: PreviewContext) async throws -> any PreviewContent {
        if Self.unsupportedContainers.contains(item.fileExtension) { throw PreviewError.unsupported(.unsupportedMediaFormat) }
        // No options: passing `AVURLAssetPreferPreciseDurationAndTimingKey: false` explicitly makes
        // WAV, AIFF and CAF assets fail to load their tracks (-11800 / -17770, macOS 27).
        let asset = AVURLAsset(url: item.url)
        let playable: Bool
        let tracks: [AVAssetTrack]
        let duration: CMTime
        let metadata: [AVMetadataItem]
        do {
            (playable, tracks, duration, metadata) = try await asset.load(.isPlayable, .tracks, .duration, .commonMetadata)
        } catch {
            if Task.isCancelled { throw CancellationError() }
            throw PreviewError.unsupported(.unsupportedMediaFormat)
        }
        guard playable, !tracks.isEmpty else { throw PreviewError.unsupported(.unsupportedMediaFormat) }
        var hasVideo = false
        for track in tracks where track.mediaType == .video {
            let size = (try? await track.load(.naturalSize)) ?? .zero
            if size.width > 0, size.height > 0 { hasVideo = true }
        }
        let legible = try? await asset.loadMediaSelectionGroup(for: .legible)
        let audible = try? await asset.loadMediaSelectionGroup(for: .audible)
        let seconds = CMTimeGetSeconds(duration)
        let title = await Self.string(metadata, .commonIdentifierTitle)
        let artist = await Self.string(metadata, .commonIdentifierArtist)
        let album = await Self.string(metadata, .commonIdentifierAlbumName)
        var artwork: CGImage?
        if !hasVideo, let item = AVMetadataItem.metadataItems(from: metadata, filteredByIdentifier: .commonIdentifierArtwork).first,
           let data = try? await item.load(.dataValue), let source = ImageDecoding.source(for: data) {
            artwork = ImageDecoding.image(from: source, maximumPixelSize: context.maximumPixelSize)
        }
        try Task.checkCancellation()
        return MediaPreviewContent(
            item: item, isAudio: !hasVideo, duration: seconds.isFinite && seconds > 0 ? seconds : nil, title: title, artist: artist, album: album,
            artwork: artwork, hasLegibleOptions: !(legible?.options.isEmpty ?? true), hasAudibleOptions: (audible?.options.count ?? 0) > 1
        )
    }

    static func string(_ metadata: [AVMetadataItem], _ identifier: AVMetadataIdentifier) async -> String? {
        guard let item = AVMetadataItem.metadataItems(from: metadata, filteredByIdentifier: identifier).first else { return nil }
        return try? await item.load(.stringValue)
    }
}

@MainActor
final class MediaPreviewViewController: PreviewContentViewController {
    let content: MediaPreviewContent
    private(set) var player: AVPlayer?
    private(set) var playerView: AVPlayerView!
    private(set) var routePicker: AVRoutePickerView!
    private(set) var artworkView: PreviewImageView?
    private(set) var captionSettingsItem: NSMenuItem?

    init(content: MediaPreviewContent, context: PreviewViewContext) {
        self.content = content
        super.init(context: context)
    }

    override func loadView() {
        // No autoplay (D-48, A11Y-G101): the player is created paused and only user actions play it.
        let player = AVPlayer(url: content.item.url)
        player.actionAtItemEnd = .pause
        player.preventsDisplaySleepDuringVideoPlayback = true
        // Captions and audio descriptions follow System Settings ▸ Accessibility (A11Y-G120);
        // `closedCaptionDisplayEnabled` is deliberately never set.
        player.appliesMediaSelectionCriteriaAutomatically = true
        self.player = player

        let playerView = AVPlayerView()
        playerView.player = player
        playerView.controlsStyle = .inline
        playerView.showsFullScreenToggleButton = true
        playerView.allowsPictureInPicturePlayback = true
        playerView.showsSharingServiceButton = false
        playerView.updatesNowPlayingInfoCenter = false
        playerView.setAccessibilityLabel(loc("preview.media.accessibility \(content.item.displayName)"))
        self.playerView = playerView

        let picker = AVRoutePickerView()
        picker.player = player
        picker.isRoutePickerButtonBordered = false
        picker.setAccessibilityLabel(loc("preview.media.airPlay"))
        picker.toolTip = loc("preview.media.airPlay")
        routePicker = picker

        let menu = NSMenu()
        if #available(macOS 26.4, *), AccessibilitySettings.canOpenSettings(for: .captionStyles) {
            let item = NSMenuItem(title: loc("preview.media.captionSettings"), action: #selector(openCaptionSettings(_:)), keyEquivalent: "")
            item.target = self
            menu.addItem(item)
            captionSettingsItem = item
        }
        playerView.menu = menu.items.isEmpty ? nil : menu

        let container = PreviewContainerView()
        var views: [NSView] = []
        if content.isAudio {
            let artwork = PreviewImageView()
            artwork.imageScaling = .scaleProportionallyUpOrDown
            artwork.fileURL = content.item.url
            if let image = content.artwork {
                artwork.image = NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
            } else {
                artwork.image = NSImage(systemSymbolName: "music.note", accessibilityDescription: nil)?
                    .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 72, weight: .light))
                artwork.contentTintColor = .tertiaryLabelColor
            }
            artwork.setAccessibilityLabel(loc("preview.media.artwork \(content.title ?? content.item.displayName)"))
            artwork.onDoubleClick = { [weak self] in
                guard let self else { return }
                self.context.open(self.content.item.url)
            }
            artworkView = artwork
            let title = PreviewUI.label(content.title ?? content.item.displayName, font: .boldSystemFont(ofSize: NSFont.systemFontSize), color: .labelColor, lines: 2)
            title.alignment = .center
            let summary = PreviewUI.label(content.summary, lines: 2)
            summary.alignment = .center
            let info = NSStackView(views: [artwork, title, summary])
            info.orientation = .vertical
            info.alignment = .centerX
            info.spacing = 8
            info.edgeInsets = NSEdgeInsets(top: 16, left: 16, bottom: 8, right: 16)
            artwork.translatesAutoresizingMaskIntoConstraints = false
            artwork.heightAnchor.constraint(lessThanOrEqualToConstant: 240).isActive = true
            artwork.widthAnchor.constraint(equalTo: artwork.heightAnchor).isActive = true
            views.append(info)
            playerView.translatesAutoresizingMaskIntoConstraints = false
            playerView.heightAnchor.constraint(equalToConstant: 60).isActive = true
        }
        let bar = PreviewUI.bar([PreviewUI.label(content.item.displayName), PreviewUI.spacer(), picker])
        let stack = NSStackView(views: views + [playerView, bar])
        stack.orientation = .vertical
        stack.spacing = 0
        stack.distribution = content.isAudio ? .fill : .fill
        container.addSubview(stack)
        stack.pin(to: container)
        for view in views + [playerView, bar] {
            view.translatesAutoresizingMaskIntoConstraints = false
            view.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }
        if !content.isAudio { playerView.setContentHuggingPriority(.init(1), for: .vertical) } else { views.first?.setContentHuggingPriority(.init(1), for: .vertical) }
        view = container
    }

    @objc private func openCaptionSettings(_ sender: Any?) {
        if #available(macOS 26.4, *) {
            Task { try? await AccessibilitySettings.openSettings(for: .captionStyles) }
        }
    }

    /// Whether the player is playing.
    var isPlaying: Bool { (player?.rate ?? 0) != 0 }

    override var mediaURL: URL? { content.item.url }
    override var preferredFocusView: NSView? { playerView }
    override var handlesSpace: Bool { true }

    override func pauseMedia() { player?.pause() }

    override func togglePlayback() -> Bool {
        guard let player else { return false }
        if player.rate == 0 { player.play() } else { player.pause() }
        return true
    }

    /// Stops playback and releases the player (selection change, pane closed, PANE-087).
    override func tearDown() {
        player?.pause()
        player?.replaceCurrentItem(with: nil)
        playerView?.player = nil
        routePicker?.player = nil
        player = nil
    }
}
