import Foundation

/// First-class project folders:
/// - `sample/` reference video(s) to follow for style only — never ship its branding.
/// - `assets/` files to USE in the video (logo, images, clips). `assets/logo.*`
///   replaces any logo seen in the sample.
public enum ProjectAssetKind: String, Codable, Sendable {
    case logo, image, video, audio, other

    public static func classify(filename: String) -> ProjectAssetKind {
        let name = filename.lowercased()
        let ext = (name as NSString).pathExtension
        let stem = (name as NSString).deletingPathExtension
        if stem == "logo" && ["svg", "png", "jpg", "jpeg", "webp"].contains(ext) { return .logo }
        if ["svg", "png", "jpg", "jpeg", "webp", "gif"].contains(ext) { return .image }
        if ["mp4", "mov", "webm", "m4v"].contains(ext) { return .video }
        if ["mp3", "wav", "m4a", "aac", "aiff"].contains(ext) { return .audio }
        return .other
    }
}

public struct ProjectAssetFile: Equatable, Sendable {
    public let name: String
    public let kind: ProjectAssetKind
    /// Path Remotion uses via staticFile(), e.g. "assets/logo.svg".
    public var staticPath: String { "assets/\(name)" }
    public init(name: String) {
        self.name = name
        self.kind = ProjectAssetKind.classify(filename: name)
    }
}

public enum ProjectAssets {
    public static func assetsDirectory(rootURL: URL) -> URL { rootURL.appendingPathComponent("assets") }
    public static func sampleDirectory(rootURL: URL) -> URL { rootURL.appendingPathComponent("sample") }

    public static func listFiles(in directory: URL) -> [ProjectAssetFile] {
        let fm = FileManager.default
        guard let entries = try? fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.isDirectoryKey]) else {
            return []
        }
        return entries
            .filter { !$0.lastPathComponent.hasPrefix(".") }
            .filter { ((try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false) == false }
            .map { ProjectAssetFile(name: $0.lastPathComponent) }
            .sorted { $0.name.lowercased() < $1.name.lowercased() }
    }

    public static func listAssets(rootURL: URL) -> [ProjectAssetFile] {
        listFiles(in: assetsDirectory(rootURL: rootURL))
    }

    public static func listSample(rootURL: URL) -> [ProjectAssetFile] {
        listFiles(in: sampleDirectory(rootURL: rootURL))
    }

    /// The user's own logo in assets/ (svg preferred), if present.
    public static func detectLogo(rootURL: URL) -> ProjectAssetFile? {
        let logos = listAssets(rootURL: rootURL).filter { $0.kind == .logo }
        return logos.first { $0.name.lowercased().hasSuffix(".svg") } ?? logos.first
    }

    /// Copies assets/* into codes/public/assets/ so Remotion staticFile()
    /// can load them in preview and render. Returns synced file names.
    /// Stale files in public/assets that no longer exist in assets/ are removed.
    @discardableResult
    public static func syncAssetsToPublic(rootURL: URL, codesURL: URL) -> [String] {
        let fm = FileManager.default
        let source = assetsDirectory(rootURL: rootURL)
        let dest = codesURL.appendingPathComponent("public/assets")
        try? fm.createDirectory(at: source, withIntermediateDirectories: true)
        try? fm.createDirectory(at: dest, withIntermediateDirectories: true)
        let assets = listAssets(rootURL: rootURL)
        let keep = Set(assets.map { $0.name })
        if let existing = try? fm.contentsOfDirectory(at: dest, includingPropertiesForKeys: nil) {
            for file in existing where !keep.contains(file.lastPathComponent) {
                try? fm.removeItem(at: file)
            }
        }
        var synced: [String] = []
        for asset in assets {
            let from = source.appendingPathComponent(asset.name)
            let to = dest.appendingPathComponent(asset.name)
            try? fm.removeItem(at: to)
            if (try? fm.copyItem(at: from, to: to)) != nil {
                synced.append(asset.name)
            }
        }
        return synced
    }

    /// Ensures sample/ + assets/ exist (legacy projects) and refreshes the
    /// composition logoPath from assets/logo.*. Returns true if logoPath changed.
    @discardableResult
    public static func applyLogo(rootURL: URL, project: inout RemotionProject) -> Bool {
        let fm = FileManager.default
        try? fm.createDirectory(at: assetsDirectory(rootURL: rootURL), withIntermediateDirectories: true)
        try? fm.createDirectory(at: sampleDirectory(rootURL: rootURL), withIntermediateDirectories: true)
        let detected = detectLogo(rootURL: rootURL)?.staticPath
        guard project.composition.logoPath != detected else { return false }
        project.composition.logoPath = detected
        return true
    }
}
