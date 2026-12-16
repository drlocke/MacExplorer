import AppKit
import ExplorerCore
import ExplorerPreview
import Foundation
import Observation
import Testing
@testable import ExplorerDesign

/// A11Y-G063, A11Y-G090, A11Y-G091, A11Y-G110: the accessibility environment.
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
struct AccessibilityEnvironmentTests {
    @Test func readsTheSourceAndRefreshesLive() async {
        let source = FakeAccessibilitySource()
        let environment = AccessibilityEnvironment(source: source)
        #expect(!environment.increasesContrast)
        var seen: [Bool] = []
        let tracker = ObservationTracker.track { seen.append(environment.increasesContrast) }
        source.change { $0.increaseContrast = true }
        await drainMainQueue()
        #expect(environment.increasesContrast)
        #expect(seen == [false, true])
        tracker.invalidate()
    }

    @Test func switchControlAndKeyboardNavigationKeepHoverAffordancesVisible() {
        let source = FakeAccessibilitySource(.init(switchControlEnabled: true))
        let environment = AccessibilityEnvironment(source: source)
        #expect(environment.showsHoverAffordancesPermanently)
        #expect(!environment.allowsSlowClickRename)
        source.change { $0 = .init(fullKeyboardAccessEnabled: true) }
        #expect(environment.showsHoverAffordancesPermanently)
        #expect(environment.allowsSlowClickRename)
        source.change { $0 = .standard }
        #expect(!environment.showsHoverAffordancesPermanently)
    }

    @Test func reduceMotionFollowsTheSystemOrTheAlwaysSetting() {
        let source = FakeAccessibilitySource()
        let environment = AccessibilityEnvironment(source: source)
        #expect(!environment.reducesMotion)
        environment.reduceMotionSetting = .always
        #expect(environment.reducesMotion)
        environment.reduceMotionSetting = .followSystem
        source.change { $0.reduceMotion = true }
        #expect(environment.reducesMotion)
    }

    @Test func increasedTextContrastFollowsItsSetting() {
        let source = FakeAccessibilitySource()
        let environment = AccessibilityEnvironment(source: source)
        #expect(!environment.increasesTextContrast)
        source.change { $0.increaseContrast = true }
        #expect(environment.increasesTextContrast)
        environment.increaseTextContrastSetting = .never
        #expect(!environment.increasesTextContrast)
        environment.increaseTextContrastSetting = .always
        source.change { $0.increaseContrast = false }
        #expect(environment.increasesTextContrast)
    }

    @Test func opaqueSurfacesWithReduceTransparencyOrIncreaseContrast() {
        let source = FakeAccessibilitySource()
        let environment = AccessibilityEnvironment(source: source)
        #expect(!environment.usesOpaqueSurfaces)
        source.change { $0.reduceTransparency = true }
        #expect(environment.usesOpaqueSurfaces)
        source.change { $0 = .init(increaseContrast: true) }
        #expect(environment.usesOpaqueSurfaces)
    }

    @Test func nonColorBadgesWithDifferentiateWithoutColorOrIncreaseContrast() {
        let source = FakeAccessibilitySource(.init(differentiateWithoutColor: true))
        let environment = AccessibilityEnvironment(source: source)
        #expect(environment.showsNonColorBadges && environment.differentiatesWithoutColor)
        source.change { $0 = .init(increaseContrast: true) }
        #expect(environment.showsNonColorBadges && !environment.differentiatesWithoutColor)
    }

    @Test func showBordersAndReduceHighlightingEffectsAreExposed() {
        let source = FakeAccessibilitySource(.init(showBorders: true, reduceHighlightingEffects: true))
        let environment = AccessibilityEnvironment(source: source)
        #expect(environment.showsButtonBorders)
        #expect(environment.reducesHighlightingEffects)
    }

    @Test func pointerFactorIsClampedAndLargeLabelsUseTwoAndAHalf() {
        let environment = AccessibilityEnvironment(source: FakeAccessibilitySource())
        environment.update(pointerSizeFactor: 3)
        #expect(environment.pointerSizeFactor == 3)
        #expect(environment.dragLabelFactor == 3)
        environment.update(pointerSizeFactor: 9)
        #expect(environment.pointerSizeFactor == 4)
        environment.update(pointerSizeFactor: .nan)
        #expect(environment.pointerSizeFactor == 1)
        environment.update(pointerSizeFactor: -2)
        #expect(environment.pointerSizeFactor == 1)
        environment.dragLabelSize = .large
        #expect(environment.dragLabelFactor == 2.5)
    }

    @Test func systemTextScaleIsClamped() {
        let environment = AccessibilityEnvironment(source: FakeAccessibilitySource())
        environment.update(systemTextScale: 1.15)
        #expect(environment.systemTextScale == 1.15)
        environment.update(systemTextScale: 7)
        #expect(environment.systemTextScale == 2.25)
    }

    @Test func slowKeysExtendTheTypeAheadTimeoutToThreeSeconds() async {
        let environment = AccessibilityEnvironment(source: FakeAccessibilitySource())
        #expect(!environment.slowKeysEnabled)
        #expect(environment.typeAheadTimeout(delaySetting: 1.0, keyRepeatDelay: 0.25) == 1.0)
        // Three times the key-repeat delay wins over a shorter setting.
        #expect(environment.typeAheadTimeout(delaySetting: 0.5, keyRepeatDelay: 0.5) == 1.5)
        var seen: [Bool] = []
        let tracker = ObservationTracker.track { seen.append(environment.slowKeysEnabled) }
        environment.update(slowKeysEnabled: true)
        await drainMainQueue()
        #expect(seen == [false, true])
        #expect(environment.typeAheadTimeout(delaySetting: 1.0, keyRepeatDelay: 0.25) == 3.0)
        #expect(environment.typeAheadTimeout(delaySetting: 5.0, keyRepeatDelay: 0.25) == 5.0)
        // An unchanged value does not notify observers.
        environment.update(slowKeysEnabled: true)
        await drainMainQueue()
        #expect(seen == [false, true])
        tracker.invalidate()
    }

    @Test func typeAheadSettingsOutsideTheirRangeAreClamped() {
        #expect(AccessibilityEnvironment.typeAheadTimeout(delaySetting: 0.1, keyRepeatDelay: 0, slowKeysEnabled: false) == 0.5)
        #expect(AccessibilityEnvironment.typeAheadTimeout(delaySetting: 60, keyRepeatDelay: 0, slowKeysEnabled: false) == 5.0)
        #expect(AccessibilityEnvironment.typeAheadTimeout(delaySetting: .nan, keyRepeatDelay: .infinity, slowKeysEnabled: false) == 1.0)
        #expect(AccessibilityEnvironment.typeAheadTimeout(delaySetting: .nan, keyRepeatDelay: -1, slowKeysEnabled: true) == 3.0)
    }

    @Test func settingsAreApplied() {
        var settings = AppSettings()
        settings.accessibility.reduceMotion = .always
        settings.accessibility.increaseTextContrast = .always
        settings.accessibility.dragLabelSize = .large
        let environment = AccessibilityEnvironment(source: FakeAccessibilitySource())
        environment.apply(settings: settings)
        #expect(environment.reducesMotion)
        #expect(environment.increasesTextContrast)
        #expect(environment.dragLabelFactor == 2.5)
    }

    @Test func theSystemSourceReadsWithoutCrashing() {
        let snapshot = AccessibilityEnvironment.SystemSource().snapshot()
        // The machine's values are unknown; reading them must work and be stable.
        #expect(snapshot == AccessibilityEnvironment.SystemSource().snapshot())
    }
}

/// A11Y-G100: every animation site has a reduced variant.
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
struct MotionRegistryTests {
    @Test func everyRegisteredSiteHasAReducedVariantThatDoesNotMove() {
        #expect(Motion.validationIssues().isEmpty, "\(Motion.validationIssues())")
        #expect(Motion.standardSites.count >= 20)
        let ids = Motion.standardSites.map(\.id)
        #expect(Set(ids).count == ids.count)
    }

    @Test func aSiteWithoutAReducedVariantFailsTheRegistry() {
        Motion.register(site: "test.missingReduced", featureID: "TEST", normal: .animate(duration: 0.3), reduced: nil)
        let issues = Motion.validationIssues()
        Motion.unregister("test.missingReduced")
        #expect(issues.contains { $0.hasPrefix("test.missingReduced") })
        #expect(Motion.validationIssues().isEmpty)
    }

    @Test func reducedVariantsThatMoveOrFadeTooLongFail() {
        Motion.register(site: "test.moving", featureID: "TEST", normal: .animate(duration: 0.3), reduced: .animate(duration: 0.1))
        Motion.register(site: "test.slowFade", featureID: "TEST", normal: .fade(duration: 0.3), reduced: .fade(duration: 0.3))
        let issues = Motion.validationIssues()
        Motion.unregister("test.moving")
        Motion.unregister("test.slowFade")
        #expect(issues.contains { $0.hasPrefix("test.moving") })
        #expect(issues.contains { $0.hasPrefix("test.slowFade") })
    }

    @Test func reducedMotionMakesTheInventoryInstant() {
        #expect(Motion.duration(for: Motion.tabReorder, level: .reduced) == 0)
        #expect(Motion.duration(for: Motion.groupCollapse, level: .reduced) == 0)
        #expect(Motion.duration(for: Motion.rowInsertRemove, level: .reduced) == 0)
        #expect(Motion.duration(for: Motion.layoutSwitch, level: .reduced) == 0)
        #expect(Motion.duration(for: Motion.iconZoom, level: .reduced) == 0)
        #expect(Motion.duration(for: Motion.scrollToItem, level: .reduced) == 0)
        #expect(Motion.duration(for: Motion.tabReorder, level: .full) > 0)
        #expect(Motion.tabTearOut.behavior(at: .reduced) == .directManipulation)
        #expect(Motion.springLoadingFlash.behavior(at: .reduced) == .staticHighlight)
        #expect(Motion.tabInsertRemove.behavior(at: .reduced).duration <= Motion.maximumReducedFade)
    }

    @Test func tableAnimationsAreNoneWhileReduced() {
        #expect(Motion.tableAnimation(for: Motion.rowInsertRemove, level: .reduced) == [])
        #expect(Motion.tableAnimation(for: Motion.rowInsertRemove, level: .full).contains(.effectFade))
        #expect(Motion.tableAnimation(for: Motion.rowInsertRemove, level: .none) == [])
    }

    @Test func levelFollowsTheEnvironment() {
        let source = FakeAccessibilitySource()
        let environment = AccessibilityEnvironment(source: source)
        #expect(Motion.level(in: environment) == .full)
        environment.reduceMotionSetting = .always
        #expect(Motion.level(in: environment) == .reduced)
    }

    @Test func animateRunsChangesWithDurationZeroWhenReduced() {
        var duration: TimeInterval = -1
        Motion.animate(Motion.groupCollapse, level: .reduced) { context in duration = context.duration }
        #expect(duration == 0)
        Motion.animate(Motion.groupCollapse, level: .full) { context in duration = context.duration }
        #expect(duration == 0.2)
    }

    @Test func theThumbnailSwapUsesThePreviewPackagesCrossfade() {
        #expect(Motion.duration(for: Motion.thumbnailSwap, level: .full) == ThumbnailViews.crossfadeDuration)
        #expect(Motion.duration(for: Motion.thumbnailSwap, level: .reduced) == 0)
    }

    @Test func crossfadeAddsATransitionOnlyWithFullMotion() {
        let layer = CALayer()
        Motion.crossfade(Motion.thumbnailSwap, level: .reduced, on: layer)
        #expect(layer.animationKeys() == nil)
        Motion.crossfade(Motion.thumbnailSwap, level: .full, on: layer)
        #expect(layer.animationKeys()?.isEmpty == false)
    }
}

/// A11Y-G091: glass surfaces fall back to opaque fills live.
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
struct GlassSurfaceTests {
    @Test func representationsFollowTheAccessibilityState() {
        #expect(GlassSurfaceView.representation(for: .chrome, usesOpaqueSurfaces: false) == .glass)
        #expect(GlassSurfaceView.representation(for: .hud, usesOpaqueSurfaces: false) == .vibrancy(.hudWindow))
        #expect(GlassSurfaceView.representation(for: .chrome, usesOpaqueSurfaces: true) == .opaque)
        #expect(GlassSurfaceView.representation(for: .popover, usesOpaqueSurfaces: true) == .opaque)
        #expect(GlassSurfaceView.opaqueColor(for: .chrome) == NSColor.windowBackgroundColor)
        #expect(GlassSurfaceView.opaqueColor(for: .hud) == NSColor.controlBackgroundColor)
    }

    @Test func theSurfaceSwapsItsBackingLiveAndKeepsItsContent() async {
        let source = FakeAccessibilitySource()
        let environment = AccessibilityEnvironment(source: source)
        let surface = GlassSurfaceView(material: .chrome, environment: environment)
        let content = NSView()
        surface.contentView = content
        #expect(surface.representation == .glass)
        #expect(surface.backingView is NSGlassEffectView)
        #expect((surface.backingView as? NSGlassEffectView)?.contentView === content)

        source.change { $0.reduceTransparency = true }
        await drainMainQueue()
        #expect(surface.representation == .opaque)
        #expect(!(surface.backingView is NSGlassEffectView))
        #expect(content.superview === surface.backingView)

        source.change { $0.reduceTransparency = false }
        await drainMainQueue()
        #expect(surface.representation == .glass)
        #expect((surface.backingView as? NSGlassEffectView)?.contentView === content)
    }

    @Test func hudSurfacesUseAVisualEffectMaterial() {
        let surface = GlassSurfaceView(material: .hud)
        #expect((surface.backingView as? NSVisualEffectView)?.material == .hudWindow)
        surface.cornerRadius = 8
        #expect(surface.backingView?.layer?.cornerRadius == 8)
    }
}

/// Plan §4.4: `@Observable` models drive AppKit views through the tracker.
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
struct ObservationTrackerTests {
    @Observable
    @MainActor
    final class Model {
        var title = "a"
        var count = 0
        var usesCount = false
        var unrelated = 0
    }

    @Test func runsOnceAtStartAndOnceAfterCoalescedChanges() async {
        let model = Model()
        var titles: [String] = []
        let tracker = ObservationTracker.track { titles.append(model.title) }
        #expect(titles == ["a"])
        model.title = "b"
        model.title = "c"
        model.title = "d"
        #expect(titles == ["a"])
        await drainMainQueue()
        #expect(titles == ["a", "d"])
        #expect(tracker.updateCount == 2)
        tracker.invalidate()
    }

    @Test func changesOfUnreadPropertiesDoNotUpdate() async {
        let model = Model()
        var runs = 0
        let tracker = ObservationTracker.track { runs += 1; _ = model.title }
        model.unrelated += 1
        await drainMainQueue()
        #expect(runs == 1)
        tracker.invalidate()
    }

    @Test func conditionalReadsAreReRegistered() async {
        let model = Model()
        var values: [Int] = []
        let tracker = ObservationTracker.track { values.append(model.usesCount ? model.count : -1) }
        model.count = 5
        await drainMainQueue()
        #expect(values == [-1])
        model.usesCount = true
        await drainMainQueue()
        #expect(values == [-1, 5])
        model.count = 6
        await drainMainQueue()
        #expect(values == [-1, 5, 6])
        tracker.invalidate()
    }

    @Test func invalidateStopsUpdates() async {
        let model = Model()
        var runs = 0
        let tracker = ObservationTracker.track { runs += 1; _ = model.count }
        tracker.invalidate()
        model.count = 1
        await drainMainQueue()
        #expect(runs == 1)
        #expect(!tracker.isActive)
    }

    @Test func releasingTheTrackerStopsUpdates() async {
        let model = Model()
        var runs = 0
        var tracker: ObservationTracker? = ObservationTracker.track { runs += 1; _ = model.count }
        #expect(tracker != nil)
        tracker = nil
        model.count = 1
        await drainMainQueue()
        #expect(runs == 1)
    }

    @Test func updateNowRunsImmediately() {
        let model = Model()
        var runs = 0
        let tracker = ObservationTracker.track { runs += 1; _ = model.count }
        tracker.updateNow()
        #expect(runs == 2)
        tracker.invalidate()
    }
}
