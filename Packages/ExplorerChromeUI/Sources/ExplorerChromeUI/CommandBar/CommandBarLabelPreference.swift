import ExplorerCore
import ExplorerModel
import Foundation

/// `view.commandBarLabels` (Appendix A §6.4, CMD-001): Automatic, Always Show Labels or Icons
/// Only, global for every window. The typed settings key `AppSettings.Keys.viewCommandBarLabels`
/// holds it (a supplementary settings row); View ▸ Command Bar Labels ▸ writes it through the
/// command handlers.
@MainActor
public enum CommandBarLabelPreference {
    /// The settings key.
    public static let settingKey = AppSettings.Keys.viewCommandBarLabels.name

    /// The mode in effect.
    public static func mode(in settings: AppSettings) -> CommandBarLayout.LabelMode {
        settings[AppSettings.Keys.viewCommandBarLabels]
    }

    /// Stores a mode (every window follows within one run-loop turn of the settings mirror).
    @discardableResult
    public static func set(_ mode: CommandBarLayout.LabelMode, in app: AppModel) -> Bool {
        app.stores.settings.set(mode, for: AppSettings.Keys.viewCommandBarLabels)
    }
}
