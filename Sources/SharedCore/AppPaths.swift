import Foundation

/// Resolves install-relative locations so the app and MCP server work on any
/// Mac, not only the author's. Search order for Templates:
/// 1. $REMOTION_EDITOR_TEMPLATES
/// 2. App bundle: Contents/Resources/Templates
/// 3. Relative to the executable (repo checkout: .build/release/../../Templates,
///    or a Templates folder next to the binary)
/// 4. Current working directory /Templates
/// 5. ~/Library/Application Support/RemotionStudio/Templates (user templates)
public enum AppPaths {
    private static func env(_ key: String) -> String? {
        let v = ProcessInfo.processInfo.environment[key]?
            .trimmingCharacters(in: .whitespaces)
        return (v?.isEmpty == false) ? v : nil
    }

    public static var applicationSupportURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("RemotionStudio")
    }

    private static var executableURL: URL? {
        Bundle.main.executableURL
            ?? CommandLine.arguments.first.map { URL(fileURLWithPath: $0).standardizedFileURL }
    }

    public static var templatesRootURL: URL {
        let fm = FileManager.default
        var candidates: [URL] = []
        if let e = env("REMOTION_EDITOR_TEMPLATES") {
            candidates.append(URL(fileURLWithPath: (e as NSString).expandingTildeInPath))
        }
        if let res = Bundle.main.resourceURL {
            candidates.append(res.appendingPathComponent("Templates"))
        }
        if let exe = executableURL {
            let dir = exe.deletingLastPathComponent()
            candidates.append(dir.appendingPathComponent("Templates"))
            candidates.append(dir.deletingLastPathComponent().appendingPathComponent("Templates"))
            candidates.append(dir.deletingLastPathComponent().deletingLastPathComponent()
                .appendingPathComponent("Templates"))
            // .build/release/<bin> inside a repo checkout
            candidates.append(dir.deletingLastPathComponent().deletingLastPathComponent()
                .deletingLastPathComponent().appendingPathComponent("Templates"))
            // App bundle: Contents/MacOS/<bin> -> Contents/Resources/Templates
            candidates.append(dir.deletingLastPathComponent()
                .appendingPathComponent("Resources/Templates"))
        }
        candidates.append(URL(fileURLWithPath: fm.currentDirectoryPath).appendingPathComponent("Templates"))
        candidates.append(applicationSupportURL.appendingPathComponent("Templates"))
        for c in candidates where fm.fileExists(atPath: c.path) {
            return c.standardizedFileURL
        }
        // Nothing found yet: user-writable default (save-as-template works there).
        return applicationSupportURL.appendingPathComponent("Templates")
    }

    public static var defaultTemplateURL: URL {
        templatesRootURL.appendingPathComponent("SaasPromoTemplate")
    }

    public static var blankTemplateURL: URL {
        templatesRootURL.appendingPathComponent("BlankVideoTemplate")
    }

    /// Default folder for new projects / open-panel start.
    public static var defaultProjectsURL: URL {
        if let e = env("REMOTION_EDITOR_PROJECTS") {
            return URL(fileURLWithPath: (e as NSString).expandingTildeInPath)
        }
        if let saved = UserDefaults.standard.string(forKey: "defaultProjectsFolder"), !saved.isEmpty {
            return URL(fileURLWithPath: saved)
        }
        let movies = FileManager.default.urls(for: .moviesDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Movies")
        return movies.appendingPathComponent("RemotionStudio")
    }

    /// Absolute path of the remotion-editor-mcp binary, resolved at runtime.
    public static var mcpBinaryPath: String {
        let fm = FileManager.default
        if let e = env("REMOTION_EDITOR_MCP") { return (e as NSString).expandingTildeInPath }
        var candidates: [URL] = []
        if let exe = executableURL {
            let dir = exe.deletingLastPathComponent()
            if exe.lastPathComponent == "remotion-editor-mcp" { return exe.path }
            candidates.append(dir.appendingPathComponent("remotion-editor-mcp"))
            candidates.append(dir.deletingLastPathComponent().appendingPathComponent("remotion-editor-mcp"))
        }
        if let res = Bundle.main.resourceURL {
            candidates.append(res.appendingPathComponent("remotion-editor-mcp"))
        }
        candidates.append(URL(fileURLWithPath: fm.currentDirectoryPath)
            .appendingPathComponent(".build/release/remotion-editor-mcp"))
        for c in candidates where fm.fileExists(atPath: c.path) {
            return c.standardizedFileURL.path
        }
        // Fall back to PATH lookup name; generated .mcp.json stays portable.
        return "remotion-editor-mcp"
    }
}
