import Foundation

/// `src/PlayerHost.tsx` is app-owned bridge code (Swift <-> Remotion
/// Player), not creative scene code. Existing projects carry a copy
/// from when they were created, so a bridge fix in Templates/shared
/// would never reach them — the preview would keep the old bug.
/// On rebuild, refresh the project's copy from the bundled shared
/// host unless the project explicitly opted out.
public enum PlayerHostSync {
    /// Put this comment in a project's PlayerHost.tsx to keep a
    /// hand-customised host and skip the automatic refresh.
    public static let optOutMarker = "custom-player-host"

    public static func shouldSync(projectContent: String, sharedContent: String) -> Bool {
        if projectContent == sharedContent { return false }
        if projectContent.contains(optOutMarker) { return false }
        return true
    }

    /// Copies Templates/shared/PlayerHost.tsx over the project's copy
    /// when they differ. Returns true when the project file changed
    /// (caller must rebundle player.js).
    @discardableResult
    public static func syncProjectPlayerHost(codesURL: URL, templatesRoot: URL) -> Bool {
        let shared = templatesRoot.appendingPathComponent("shared/PlayerHost.tsx")
        let project = codesURL.appendingPathComponent("src/PlayerHost.tsx")
        guard let sharedContent = try? String(contentsOf: shared, encoding: .utf8),
              let projectContent = try? String(contentsOf: project, encoding: .utf8),
              shouldSync(projectContent: projectContent, sharedContent: sharedContent)
        else { return false }
        do {
            try sharedContent.write(to: project, atomically: true, encoding: .utf8)
            return true
        } catch {
            return false
        }
    }
}
