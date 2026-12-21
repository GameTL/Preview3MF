import Foundation

/// Preferences shared between the host app and its sandboxed Quick Look extensions
/// through the app group container. Only the app writes them: Quick Look's sandbox lets
/// the extensions read the app group's defaults but refuses its writes.
enum SharedPreferences {
    static let suiteName = "XPBX8CKBGU.com.preview3mf"
    static let autoRotateByDefaultKey = "autoRotateByDefault"
    static let showModelInfoKey = "showModelInfo"
    static let zoomThumbnailsKey = "zoomThumbnails"
    static let orthographicThumbnailsKey = "orthographicThumbnails"

    /// Shared app-group defaults store, falling back to `.standard` if the suite
    /// cannot be opened (for example, in unsigned local builds).
    static let defaults: UserDefaults = UserDefaults(suiteName: suiteName) ?? .standard

    static func autoRotateByDefault(in store: UserDefaults = defaults) -> Bool {
        if let value = store.object(forKey: autoRotateByDefaultKey) as? Bool {
            return value
        }
        return true
    }

    static func showModelInfo(in store: UserDefaults = defaults) -> Bool {
        if let value = store.object(forKey: showModelInfoKey) as? Bool {
            return value
        }
        return true
    }

    /// Whether Finder icons zoom in on the model.
    static func zoomThumbnails(in store: UserDefaults = defaults) -> Bool {
        if let value = store.object(forKey: zoomThumbnailsKey) as? Bool {
            return value
        }
        return true
    }

    /// Whether Finder icons of models are drawn without perspective.
    static func orthographicThumbnails(in store: UserDefaults = defaults) -> Bool {
        if let value = store.object(forKey: orthographicThumbnailsKey) as? Bool {
            return value
        }
        return true
    }
}
