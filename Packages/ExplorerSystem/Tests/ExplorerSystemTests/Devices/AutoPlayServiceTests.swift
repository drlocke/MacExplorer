import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerSystem

/// DEV-025: AutoPlay for removable drives, memory cards and cameras.
@Suite(.timeLimit(.minutes(3)))
struct AutoPlayServiceTests {
    static let stick = DeviceFixtures.record(.usbDrive, name: "KINGSTON", type: "exfat", uuid: "K", removable: true, ejectable: true)
    static let card = DeviceFixtures.record(.memoryCard, name: "EOS_DIGITAL", type: "exfat", uuid: "C", removable: true, dcim: true)
    static let dcimStick = DeviceFixtures.record(.usbDrive, name: "PHOTOS", type: "exfat", uuid: "P", removable: true, dcim: true)
    static let camera = CaptureDevice(id: DeviceID(rawValue: "cam"), name: "Canon EOS R6", kind: .camera)
    /// Settings with AutoPlay turned on (it is off by default, D-133).
    static var enabled: AppSettings {
        var settings = AppSettings()
        settings.integrations.autoPlayEnabled = true
        return settings
    }

    /// D-133: AutoPlay is off by default, so connecting a drive or a camera asks nothing.
    @Test func autoPlayIsOffByDefault() async {
        let notifier = DeviceRecordingNotifier()
        let service = AutoPlayService(notifier: notifier)
        #expect(AppSettings().integrations.autoPlayEnabled == false)
        #expect(await service.volumeMounted(Self.stick, settings: AppSettings()) == .ignored)
        #expect(await service.volumeMounted(Self.card, settings: AppSettings()) == .ignored)
        #expect(await service.deviceConnected(Self.camera, settings: AppSettings()) == .ignored)
        #expect(notifier.posted.isEmpty)
    }

    /// A prompt's notification is withdrawn by its identifier (the drive went away).
    @Test func withdrawingAPromptRemovesItsNotification() async throws {
        let notifier = DeviceRecordingNotifier()
        let service = AutoPlayService(notifier: notifier)
        guard case .notified(let prompt) = await service.volumeMounted(Self.stick, settings: Self.enabled) else {
            Issue.record("posted")
            return
        }
        await service.withdraw(prompt)
        #expect(notifier.removed == ["autoplay.volume:K"])
    }

    @Test func askEveryTimePostsTheChooser() async throws {
        let notifier = DeviceRecordingNotifier()
        let service = AutoPlayService(notifier: notifier)
        let decision = await LocalizationOverride.withLanguage("en") { await service.volumeMounted(Self.stick, settings: Self.enabled) }
        guard case .notified(let prompt) = decision else { Issue.record("\(decision)"); return }
        #expect(prompt.title == "USB Drive “KINGSTON”")
        #expect(prompt.message == "Choose what happens with removable drives.")
        #expect(prompt.actions == [.openFolder, .takeNoAction])
        let notification = try #require(notifier.posted.first)
        #expect(notification.actions.map(\.title) == ["Open folder to view files", "Take no action"])
        #expect(notification.actions.map(\.id) == ["autoplay.openFolder", "autoplay.takeNoAction"])
        #expect(notification.actions.map(\.opensApp) == [true, false])
        #expect(notification.categoryIdentifier == "de.macexplorer.autoplay.removableDrive")
        #expect(notification.userInfo["target"] == "volume:K")
        #expect(notification.id == "autoplay.volume:K")
    }

    @Test func memoryCardsAlsoOfferTheImport() async {
        let notifier = DeviceRecordingNotifier()
        let service = AutoPlayService(notifier: notifier)
        let decision = await LocalizationOverride.withLanguage("de") { await service.volumeMounted(Self.card, settings: Self.enabled) }
        guard case .notified(let prompt) = decision else { Issue.record("\(decision)"); return }
        #expect(prompt.autoPlayClass == .memoryCard)
        #expect(prompt.actions == [.importPhotos, .openFolder, .takeNoAction])
        #expect(prompt.title == "Speicherkarte „EOS_DIGITAL“")
        #expect(prompt.message == "Wähle aus, was mit Speicherkarten geschehen soll.")
        #expect(notifier.posted.first?.actions.map(\.title) == ["Fotos und Videos importieren", "Ordner öffnen, um Dateien anzuzeigen",
                                                                "Keine Aktion durchführen"])
        #expect(AutoPlayService.autoPlayClass(for: Self.dcimStick) == .memoryCard, "a DCIM folder makes a card")
    }

    @Test func germanRemovableDriveTexts() {
        let prompt = LocalizationOverride.withLanguage("de") { AutoPlayService.prompt(for: Self.stick) }
        #expect(prompt?.title == "USB-Laufwerk „KINGSTON“")
        #expect(prompt?.message == "Wähle aus, was mit Wechseldatenträgern geschehen soll.")
    }

    @Test func disabledAutoPlayPostsNothing() async {
        let notifier = DeviceRecordingNotifier()
        var settings = AppSettings()
        settings.integrations.autoPlayEnabled = false
        let service = AutoPlayService(notifier: notifier)
        #expect(await service.volumeMounted(Self.stick, settings: settings) == .ignored)
        #expect(await service.deviceConnected(Self.camera, settings: settings) == .ignored)
        #expect(notifier.posted.isEmpty)
    }

    @Test func deniedNotificationsShowTheHUD() async {
        let service = AutoPlayService(notifier: DeviceRecordingNotifier(authorization: .denied))
        guard case .showHUD(let prompt) = await service.volumeMounted(Self.stick, settings: Self.enabled) else {
            Issue.record("the in-app HUD is used")
            return
        }
        #expect(prompt.autoPlayClass == .removableDrive)
        guard case .showHUD = await AutoPlayService(notifier: nil).volumeMounted(Self.stick, settings: Self.enabled) else {
            Issue.record("without a notifier the HUD is used")
            return
        }
    }

    @Test func rememberedActionsRunWithoutAsking() async {
        let notifier = DeviceRecordingNotifier()
        let service = AutoPlayService(notifier: notifier)
        var settings = Self.enabled
        AutoPlayService.remember(.openFolder, for: .removableDrive, in: &settings)
        #expect(settings.integrations.autoPlayRemovableDrive == .openFolder)
        #expect(await service.volumeMounted(Self.stick, settings: settings) == .perform(.openFolder, .volume(Self.stick)))
        AutoPlayService.remember(.takeNoAction, for: .removableDrive, in: &settings)
        #expect(await service.volumeMounted(Self.stick, settings: settings) == .ignored, "“Take no action” does nothing")
        AutoPlayService.remember(.importPhotos, for: .memoryCard, in: &settings)
        #expect(settings.integrations.autoPlayMemoryCard == .importPhotos)
        #expect(await service.volumeMounted(Self.card, settings: settings) == .perform(.importPhotos, .volume(Self.card)))
        AutoPlayService.remember(.openImageCapture, for: .memoryCard, in: &settings)
        #expect(settings.integrations.autoPlayMemoryCard == .importPhotos, "not a memory card action")
        AutoPlayService.remember(.importPhotos, for: .removableDrive, in: &settings)
        #expect(settings.integrations.autoPlayRemovableDrive == .takeNoAction)
        AutoPlayService.remember(.openFolder, for: .camera, in: &settings)
        #expect(AutoPlayService.rememberedAction(for: .camera, settings: settings) == nil, "cameras always ask")
        #expect(notifier.posted.isEmpty)
    }

    @Test func onlyRemovableClassesTrigger() async {
        let service = AutoPlayService(notifier: DeviceRecordingNotifier())
        for kind in [VolumeKind.startup, .internalDisk, .diskImage, .network] {
            #expect(await service.volumeMounted(DeviceFixtures.record(kind, name: "X"), settings: Self.enabled) == .ignored, "\(kind)")
            #expect(AutoPlayService.autoPlayClass(for: DeviceFixtures.record(kind, name: "X")) == nil)
        }
        #expect(AutoPlayService.autoPlayClass(for: DeviceFixtures.record(.optical, name: "CD")) == .removableDrive)
        #expect(AutoPlayService.autoPlayClass(for: DeviceFixtures.record(.externalDisk, name: "T7")) == .removableDrive)
    }

    @Test func camerasOfferImportAndImageCapture() async {
        let notifier = DeviceRecordingNotifier()
        let decision = await LocalizationOverride.withLanguage("en") {
            await AutoPlayService(notifier: notifier).deviceConnected(Self.camera, settings: Self.enabled)
        }
        guard case .notified(let prompt) = decision else { Issue.record("\(decision)"); return }
        #expect(prompt.title == "Canon EOS R6")
        #expect(prompt.actions == [.importPhotos, .openImageCapture, .takeNoAction])
        #expect(prompt.message == "Choose what happens with this device.")
        #expect(prompt.target.identifier == "device:cam")
        #expect(prompt.target.displayName == "Canon EOS R6")
    }

    @Test func notificationResponsesMapBackToActions() {
        for action in AutoPlayAction.allCases {
            #expect(AutoPlayAction(notificationActionID: action.notificationActionID) == action)
        }
        #expect(AutoPlayAction(notificationActionID: "com.apple.UNNotificationDefaultActionIdentifier") == nil)
        #expect(AutoPlayAction(notificationActionID: "autoplay.unknown") == nil)
    }

    @Test func rememberTitles() {
        #expect(LocalizationOverride.withLanguage("en") { AutoPlayService.rememberTitle(for: .removableDrive) } == "Always do this for removable drives")
        #expect(LocalizationOverride.withLanguage("de") { AutoPlayService.rememberTitle(for: .memoryCard) } == "Immer so für Speicherkarten verfahren")
        #expect(LocalizationOverride.withLanguage("en") { AutoPlayService.rememberTitle(for: .camera) } == "Always do this for this device")
        #expect(LocalizationOverride.withLanguage("de") { AutoPlayAction.openImageCapture.localizedTitle } == "Digitale Bilder öffnen")
    }
}
