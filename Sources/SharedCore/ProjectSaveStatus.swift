import Foundation

/// Save state shown in the toolbar (v1.9.0). Every edit autosaves the
/// manifest immediately, so the normal resting state is `.saved` with
/// `autosave: true`; an edited-but-unsaved script (or a failed write)
/// shows `.unsaved` until Save (Cmd+S) persists everything.
public enum ProjectSaveStatus: Equatable {
    case unsaved
    case saved(at: Date, autosave: Bool)

    public var isDirty: Bool {
        if case .unsaved = self { return true }
        return false
    }

    public var lastSavedAt: Date? {
        if case .saved(let at, _) = self { return at }
        return nil
    }

    /// "Unsaved changes" / "Saved 17:02:31" / "Autosaved 17:02:31".
    public func label(timeZone: TimeZone = .current) -> String {
        switch self {
        case .unsaved:
            return "Unsaved changes"
        case .saved(let at, let autosave):
            let fmt = DateFormatter()
            fmt.locale = Locale(identifier: "en_US_POSIX")
            fmt.timeZone = timeZone
            fmt.dateFormat = "HH:mm:ss"
            return "\(autosave ? "Autosaved" : "Saved") \(fmt.string(from: at))"
        }
    }
}

/// Audio files the Add Audio picker / drag-drop accepts.
public enum AudioImport {
    public static let supportedExtensions: Set<String> = ["mp3", "wav", "m4a", "aac", "aiff", "caf"]

    public static func isSupported(_ url: URL) -> Bool {
        supportedExtensions.contains(url.pathExtension.lowercased())
    }
}
