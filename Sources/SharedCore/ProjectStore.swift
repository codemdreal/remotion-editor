import Foundation

public enum ProjectStoreError: Error, LocalizedError {
    case directoryNotFound(String)
    case invalidManifest(String)
    case templateNotFound(String)

    public var errorDescription: String? {
        switch self {
        case .directoryNotFound(let path): return "Project directory not found: \(path)"
        case .invalidManifest(let msg): return "Invalid project manifest: \(msg)"
        case .templateNotFound(let path): return "Template not found: \(path)"
        }
    }
}

public final class ProjectStore {
    public static let manifestFilename = "project.remotion.json"
    public static let selectionFilename = "selection.remotion.json"
    public static var mcpBinaryPath: String { AppPaths.mcpBinaryPath }

    public init() {}

    /// Resolves either a project root folder (containing `codes/`) or a direct Remotion code folder.
    public func resolveDirectories(from url: URL) -> (rootURL: URL, codesURL: URL, outputsURL: URL, sampleURL: URL) {
        let fm = FileManager.default
        let codesChild = url.appendingPathComponent("codes")
        if fm.fileExists(atPath: codesChild.path) {
            return (
                rootURL: url,
                codesURL: codesChild,
                outputsURL: url.appendingPathComponent("outputs"),
                sampleURL: url.appendingPathComponent("sample")
            )
        }
        // If user opened `<ProjectRoot>/codes`, infer parent as root if `outputs` or `sample` exists
        if url.lastPathComponent == "codes" {
            let parent = url.deletingLastPathComponent()
            return (
                rootURL: parent,
                codesURL: url,
                outputsURL: parent.appendingPathComponent("outputs"),
                sampleURL: parent.appendingPathComponent("sample")
            )
        }
        return (
            rootURL: url,
            codesURL: url,
            outputsURL: url.appendingPathComponent("outputs"),
            sampleURL: url.appendingPathComponent("sample")
        )
    }

    public func saveSelection(_ selection: CanvasAreaSelection?, to directoryURL: URL) throws {
        let selURL = directoryURL.appendingPathComponent(Self.selectionFilename)
        if let selection {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(selection)
            try data.write(to: selURL, options: .atomic)
        } else if FileManager.default.fileExists(atPath: selURL.path) {
            try FileManager.default.removeItem(at: selURL)
        }
    }

    public func loadSelection(from directoryURL: URL) -> CanvasAreaSelection? {
        let selURL = directoryURL.appendingPathComponent(Self.selectionFilename)
        guard let data = try? Data(contentsOf: selURL) else { return nil }
        return try? JSONDecoder().decode(CanvasAreaSelection.self, from: data)
    }

    public func load(from directoryURL: URL) throws -> RemotionProject {
        let targetDir = resolveDirectories(from: directoryURL).codesURL
        let manifestURL = targetDir.appendingPathComponent(Self.manifestFilename)
        let projectDataURL = targetDir.appendingPathComponent("src/projectData.json")
        let fm = FileManager.default

        guard fm.fileExists(atPath: manifestURL.path) else {
            if fm.fileExists(atPath: projectDataURL.path),
               let data = try? Data(contentsOf: projectDataURL),
               let decoded = try? JSONDecoder().decode(RemotionProject.self, from: data) {
                try? save(decoded, to: targetDir)
                return decoded
            }
            // If directory has package.json (existing Remotion project) but no manifest, create default
            let pkgURL = targetDir.appendingPathComponent("package.json")
            if fm.fileExists(atPath: pkgURL.path) {
                let project = RemotionProject(projectName: targetDir.lastPathComponent)
                try save(project, to: targetDir)
                return project
            }
            throw ProjectStoreError.directoryNotFound(manifestURL.path)
        }

        // If external tooling updated src/projectData.json significantly after project.remotion.json, honor it
        if fm.fileExists(atPath: projectDataURL.path),
           let mDate = (try? fm.attributesOfItem(atPath: manifestURL.path)[.modificationDate]) as? Date,
           let pDate = (try? fm.attributesOfItem(atPath: projectDataURL.path)[.modificationDate]) as? Date,
           pDate > mDate.addingTimeInterval(1.0),
           let pData = try? Data(contentsOf: projectDataURL),
           let decoded = try? JSONDecoder().decode(RemotionProject.self, from: pData) {
            return decoded
        }

        let data = try Data(contentsOf: manifestURL)
        let decoder = JSONDecoder()
        return try decoder.decode(RemotionProject.self, from: data)
    }

    public func save(_ project: RemotionProject, to directoryURL: URL) throws {
        let targetDir = resolveDirectories(from: directoryURL).codesURL
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(project)
        let manifestURL = targetDir.appendingPathComponent(Self.manifestFilename)
        try data.write(to: manifestURL, options: .atomic)

        // Also sync to src/projectData.json if src/ exists so Remotion bundle/CLI reads it directly
        let srcDir = targetDir.appendingPathComponent("src")
        if FileManager.default.fileExists(atPath: srcDir.path) {
            let projectDataURL = srcDir.appendingPathComponent("projectData.json")
            try data.write(to: projectDataURL, options: .atomic)
        }
    }

    public func createFromTemplate(templateURL: URL, destinationURL: URL, projectName: String) throws -> RemotionProject {
        let fm = FileManager.default
        guard fm.fileExists(atPath: templateURL.path) else {
            throw ProjectStoreError.templateNotFound(templateURL.path)
        }
        if !fm.fileExists(atPath: destinationURL.path) {
            try fm.createDirectory(at: destinationURL, withIntermediateDirectories: true)
        }

        let items = try fm.contentsOfDirectory(at: templateURL, includingPropertiesForKeys: nil)
        for item in items {
            let name = item.lastPathComponent
            if name == "node_modules" || name == ".remotion" { continue }
            let destItem = destinationURL.appendingPathComponent(name)
            if fm.fileExists(atPath: destItem.path) {
                try fm.removeItem(at: destItem)
            }
            try fm.copyItem(at: item, to: destItem)
        }

        var project = RemotionProject(projectName: projectName)
        let existingManifest = destinationURL.appendingPathComponent(Self.manifestFilename)
        if fm.fileExists(atPath: existingManifest.path) {
            project = try load(from: destinationURL)
            project.projectName = projectName
        }
        try save(project, to: destinationURL)
        return project
    }

    /// Creates a full structured video workspace:
    /// `<root>/<projectName>/` with `codes/`, `outputs/`, `sample/`, `.mcp.json`, and `README.md`.
    public func listTemplates(templatesRoot: URL) -> [CustomTemplateInfo] {
        let fm = FileManager.default
        var list: [CustomTemplateInfo] = [
            CustomTemplateInfo(
                name: "Blank Project (Empty Timeline — Uses Your Sample Folder)",
                path: templatesRoot.appendingPathComponent("BlankVideoTemplate").path,
                isBlankStarter: true
            )
        ]

        guard let entries = try? fm.contentsOfDirectory(at: templatesRoot, includingPropertiesForKeys: nil) else {
            return list
        }
        for url in entries.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
            let name = url.lastPathComponent
            if name.hasPrefix(".") || name == "BlankVideoTemplate" { continue }
            var isDir: ObjCBool = false
            if fm.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue {
                let pkg = url.appendingPathComponent("package.json")
                let manifest = url.appendingPathComponent(Self.manifestFilename)
                if fm.fileExists(atPath: pkg.path) || fm.fileExists(atPath: manifest.path) {
                    list.append(CustomTemplateInfo(name: name, path: url.path, isBlankStarter: false))
                }
            }
        }
        return list
    }

    public func saveAsTemplate(from codesURL: URL, templatesRoot: URL, templateName: String) throws -> URL {
        let fm = FileManager.default
        let cleanName = templateName
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "/", with: "-")
        let finalName = cleanName.isEmpty ? "CustomTemplate" : cleanName
        let destURL = templatesRoot.appendingPathComponent(finalName)

        try? fm.removeItem(at: destURL)
        try fm.createDirectory(at: destURL, withIntermediateDirectories: true)

        let blankNodeModules = templatesRoot.appendingPathComponent("BlankVideoTemplate/node_modules")
        let items = try fm.contentsOfDirectory(at: codesURL, includingPropertiesForKeys: nil)
        for item in items {
            let name = item.lastPathComponent
            if name == ".remotion" || name == "selection.remotion.json" { continue }
            let destItem = destURL.appendingPathComponent(name)
            try? fm.removeItem(at: destItem)
            if name == "node_modules" {
                let target = fm.fileExists(atPath: blankNodeModules.path) ? blankNodeModules : item
                try fm.createSymbolicLink(at: destItem, withDestinationURL: target)
            } else {
                try fm.copyItem(at: item, to: destItem)
            }
        }
        return destURL
    }

    public func createStructuredProject(
        templateURL: URL,
        blankTemplateURL: URL? = nil,
        customTemplateURL: URL? = nil,
        rootURL: URL,
        projectName: String,
        templateKind: ProjectTemplateKind = .blank,
        width: Int,
        height: Int,
        fps: Int,
        targetDurationSeconds: Int = 45,
        brandName: String,
        websiteUrl: String,
        ctaText: String,
        ratioLabel: String,
        autoWriteScript: Bool = false,
        scriptTopic: String = "",
        languages: [LanguageAllocation] = [LanguageAllocation(code: "en", name: "English", nativeName: "English", ratioPercent: 100)]
    ) throws -> RemotionProject {
        let fm = FileManager.default
        let sourceTemplate = customTemplateURL ?? (templateKind == .blank ? (blankTemplateURL ?? templateURL) : templateURL)
        guard fm.fileExists(atPath: sourceTemplate.path) else {
            throw ProjectStoreError.templateNotFound(sourceTemplate.path)
        }

        let codesURL = rootURL.appendingPathComponent("codes")
        let outputsURL = rootURL.appendingPathComponent("outputs")
        let sampleURL = rootURL.appendingPathComponent("sample")
        let scriptsURL = rootURL.appendingPathComponent("scripts")

        for dir in [rootURL, codesURL, outputsURL, sampleURL, scriptsURL] {
            if !fm.fileExists(atPath: dir.path) {
                try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            }
        }

        let items = try fm.contentsOfDirectory(at: sourceTemplate, includingPropertiesForKeys: nil)
        for item in items {
            let name = item.lastPathComponent
            if name == ".remotion" || name == "selection.remotion.json" { continue }
            let destItem = codesURL.appendingPathComponent(name)
            try? fm.removeItem(at: destItem)
            if name == "node_modules" {
                let realDest = (try? fm.destinationOfSymbolicLink(atPath: item.path)).map { URL(fileURLWithPath: $0) } ?? item
                try fm.createSymbolicLink(at: destItem, withDestinationURL: realDest)
            } else {
                try fm.copyItem(at: item, to: destItem)
            }
        }

        // For clean blank projects, remove any sample voiceover from public/
        if templateKind == .blank && customTemplateURL == nil {
            let sampleVoice = codesURL.appendingPathComponent("public/voiceover.wav")
            try? fm.removeItem(at: sampleVoice)
        }

        var project: RemotionProject
        if templateKind == .seoPromo || customTemplateURL != nil {
            let existingManifest = codesURL.appendingPathComponent(Self.manifestFilename)
            if fm.fileExists(atPath: existingManifest.path) {
                project = try load(from: codesURL)
            } else {
                project = RemotionProject(projectName: projectName)
            }
        } else {
            project = RemotionProject(
                projectName: projectName,
                composition: CompositionSettings(id: "MainVideo", targetDurationSeconds: targetDurationSeconds),
                scenes: RemotionProject.blankStarterScenes(projectName: projectName),
                audioTracks: []
            )
        }

        let activeLangs = languages.isEmpty
            ? [LanguageAllocation(code: "en", name: "English", nativeName: "English", ratioPercent: 100)]
            : languages

        project.projectName = projectName
        project.composition.width = width
        project.composition.height = height
        project.composition.fps = fps
        project.composition.targetDurationSeconds = targetDurationSeconds
        project.composition.autoWriteScript = autoWriteScript
        project.composition.scriptTopic = scriptTopic
        project.composition.languages = activeLangs
        if !brandName.isEmpty { project.composition.brandName = brandName }
        if !websiteUrl.isEmpty { project.composition.websiteUrl = websiteUrl }
        if !ctaText.isEmpty { project.composition.ctaText = ctaText }
        try save(project, to: codesURL)

        // Generate two separate voiceover script files (with timestamps & clean without timestamps) if enabled
        let timedScriptPath = scriptsURL.appendingPathComponent("voiceover-script-with-timestamps.txt")
        let cleanScriptPath = scriptsURL.appendingPathComponent("voiceover-script-clean.txt")
        if autoWriteScript {
            let generated = ScriptGenerator().generate(
                projectName: projectName,
                brandName: project.composition.brandName,
                websiteUrl: project.composition.websiteUrl,
                ctaText: project.composition.ctaText,
                topic: scriptTopic,
                targetDurationSeconds: targetDurationSeconds,
                languages: activeLangs
            )
            try generated.withTimestamps.write(to: timedScriptPath, atomically: true, encoding: .utf8)
            try generated.cleanWithoutTimestamps.write(to: cleanScriptPath, atomically: true, encoding: .utf8)
        }

        let langSummary = activeLangs.map { "\($0.displayLabel): \($0.ratioPercent)%" }.joined(separator: ", ")

        // Write .mcp.json at workspace root so Antigravity IDE immediately recognizes Remotion Editor MCP
        let mcpConfig = """
        {
          "mcpServers": {
            "remotion-editor": {
              "command": "\(Self.mcpBinaryPath)",
              "args": []
            }
          }
        }
        """
        try mcpConfig.write(to: rootURL.appendingPathComponent(".mcp.json"), atomically: true, encoding: .utf8)

        // Write README.md documenting project settings
        let readme = """
        # \(projectName)

        - **Aspect Ratio**: \(ratioLabel)
        - **Resolution**: \(width)×\(height)
        - **Frame Rate**: \(fps) fps
        - **Target Video Length**: \(targetDurationSeconds)s (\(targetDurationSeconds * fps) frames)
        - **Languages**: \(langSummary)
        - **Auto-Generated Scripts**: \(autoWriteScript ? "Yes (`scripts/`)" : "No")
        - **Brand**: \(project.composition.brandName) (\(project.composition.websiteUrl))

        ## Folders
        - `codes/` — Remotion project source, `project.remotion.json`, and assets
        - `outputs/` — Rendered MP4 exports
        - `sample/` — Reference videos and source materials (ONLY follow samples in this folder)
        - `scripts/` — Voiceover scripts (`voiceover-script-with-timestamps.txt` and `voiceover-script-clean.txt`)
        """
        try readme.write(to: rootURL.appendingPathComponent("README.md"), atomically: true, encoding: .utf8)

        // Write AGENTS.md so Antigravity IDE automatically follows project specs, language mix, scripts, sample isolation, and MCP workflow
        let agentsMd = """
        # AGENTS.md — \(projectName)

        ## Required Skills
        Before writing or modifying any video code in this workspace, you MUST read and follow:
        - Remotion best practices: follow the official Remotion documentation for compositions, sequences, and rendering.

        ## Strict Sample & Asset Isolation Rule
        - **ONLY** use reference videos, colors, pacing, typography, and motion patterns found inside `\(sampleURL.path)`.
        - **NEVER** copy, reuse, or fall back to scenes, color themes, or sample assets from `video 1` or any other unrelated project directory.
        - Design every scene in `codes/src/scenes/` freshly to match the sample video(s) inside `\(sampleURL.path)` and the target duration of **\(targetDurationSeconds) seconds**.

        ## Language & Script Rules
        - **Target Languages & Ratios**: \(langSummary)
        - **All On-Screen Video Texts & Spoken Voiceover Scripts** MUST follow the selected language(s) and ratio above.
        - **Auto-Script Writing**: \(autoWriteScript ? "ENABLED" : "Optional")
        \(scriptTopic.isEmpty ? "" : "- **Script Topic / Brief**: \(scriptTopic)\n")- When writing or updating scripts for the video:
          1. Write **`\(timedScriptPath.path)`** WITH `[MM:SS - MM:SS]` timestamps matched to the **\(targetDurationSeconds)s** duration and scene cuts.
          2. Write **`\(cleanScriptPath.path)`** WITHOUT timestamps, labels, or stage directions (pure spoken text ready for external TTS/voiceover generation).

        ## Project Information
        - **Project Name**: \(projectName)
        - **Workspace Path**: `\(rootURL.path)`
        - **Codes Directory**: `\(codesURL.path)`
        - **Outputs Directory**: `\(outputsURL.path)`
        - **Sample Directory**: `\(sampleURL.path)`
        - **Scripts Directory**: `\(scriptsURL.path)`
        - **Target Duration**: \(targetDurationSeconds) seconds (\(targetDurationSeconds * fps) frames)
        - **Aspect Ratio**: \(ratioLabel)
        - **Resolution**: \(width)×\(height)
        - **Frame Rate**: \(fps) fps

        ## Brand Quick-Start Data
        - **Brand Name**: \(project.composition.brandName)
        - **Website URL**: \(project.composition.websiteUrl)
        - **Headline Tag**: \(project.composition.headlineTag)
        - **CTA Text**: \(project.composition.ctaText)
        - **Primary Accent Color**: `\(project.composition.primaryColor)`
        - **Dark Background**: `\(project.composition.darkBgColor)`
        - **Light Background**: `\(project.composition.lightBgColor)`

        ## Remotion Studio Mac & Live Preview Sync
        1. **Visual Editor Sync**: This project is paired with `Remotion Studio.app` via `.mcp.json` (`remotion-editor` MCP server).
        2. **Keep Preview Color & Code 100% Synced with Render**:
           - `Remotion Studio.app` renders the timeline preview using `codes/public/player.js` (bundled from `codes/src/PlayerHost.tsx`).
           - Whenever you modify any `.ts`/`.tsx`/`.json` file in `codes/src/` (colors in `theme.ts`, scenes, components), you **MUST** re-bundle `public/player.js` and notify the editor so the timeline preview colors & animations match the rendered MP4:
             ```bash
             cd "\(codesURL.path)" && ./node_modules/.bin/esbuild src/PlayerHost.tsx --bundle --outfile=public/player.js --platform=browser --jsx=automatic --minify
             ```
           - Or call the `rebuild_preview` MCP tool!
        3. **Canvas Area Selection**: When the user selects an area on the video canvas in `Remotion Studio.app`, call `get_selected_area` (or inspect `codes/selection.remotion.json`) to see the exact `frame`, `sceneId`, `sourceFile`, `region`, and `elements`.
        4. **Voiceover & Audio Sync**: Use `import_audio` and `sync_scenes_to_audio` to align scenes to detected speech pauses across multiple audio layers.
        5. **Rendering**: Render final MP4s into `\(outputsURL.path)/` via `render_video` MCP tool or:
           ```bash
           cd "\(codesURL.path)" && npx remotion render \(project.composition.id) "\(outputsURL.path)/\(projectName.lowercased().replacingOccurrences(of: " ", with: "-")).mp4" --codec h264 --browser-executable="/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
           ```
        """
        try agentsMd.write(to: rootURL.appendingPathComponent("AGENTS.md"), atomically: true, encoding: .utf8)

        return project
    }

    /// Rebuilds `codes/public/player.js` using local esbuild if any file in `src/` is newer than `public/player.js` (or if `force == true`).
    public struct RebuildResult: Sendable {
        public let rebuilt: Bool
        public let errorMessage: String?
    }

    @discardableResult
    public func rebuildPlayerBundleIfNeeded(codesURL: URL, force: Bool = false) -> Bool {
        rebuildPlayerBundle(codesURL: codesURL, force: force).rebuilt
    }

    public func rebuildPlayerBundle(codesURL: URL, force: Bool = false) -> RebuildResult {
        let fm = FileManager.default
        let playerJS = codesURL.appendingPathComponent("public/player.js")
        let playerHost = codesURL.appendingPathComponent("src/PlayerHost.tsx")
        let esbuildBin = codesURL.appendingPathComponent("node_modules/.bin/esbuild")

        guard fm.fileExists(atPath: playerHost.path) else {
            return RebuildResult(rebuilt: false, errorMessage: "src/PlayerHost.tsx not found in \(codesURL.path)")
        }
        guard fm.fileExists(atPath: esbuildBin.path) else {
            return RebuildResult(rebuilt: false, errorMessage: "esbuild not found at \(esbuildBin.path). Run npm install in the project codes folder first.")
        }

        var needsRebuild = force || !fm.fileExists(atPath: playerJS.path)
        if !needsRebuild,
           let playerDate = (try? fm.attributesOfItem(atPath: playerJS.path)[.modificationDate]) as? Date {
            let srcDir = codesURL.appendingPathComponent("src")
            if let enumerator = fm.enumerator(at: srcDir, includingPropertiesForKeys: [.contentModificationDateKey]) {
                for case let fileURL as URL in enumerator {
                    let ext = fileURL.pathExtension.lowercased()
                    if ["ts", "tsx", "json", "css"].contains(ext),
                       let attrs = try? fm.attributesOfItem(atPath: fileURL.path),
                       let modDate = attrs[.modificationDate] as? Date,
                       modDate > playerDate {
                        needsRebuild = true
                        break
                    }
                }
            }
        }

        guard needsRebuild else { return RebuildResult(rebuilt: false, errorMessage: nil) }

        let proc = Process()
        proc.currentDirectoryURL = codesURL
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        proc.arguments = [
            esbuildBin.path,
            "src/PlayerHost.tsx",
            "--bundle",
            "--outfile=public/player.js",
            "--platform=browser",
            "--jsx=automatic",
            "--minify"
        ]
        var env = ProcessInfo.processInfo.environment
        let existingPath = env["PATH"] ?? "/usr/bin:/bin"
        env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:\(existingPath)"
        proc.environment = env

        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = pipe
        do {
            try proc.run()
            let outData = pipe.fileHandleForReading.readDataToEndOfFile()
            proc.waitUntilExit()
            if proc.terminationStatus == 0 {
                return RebuildResult(rebuilt: true, errorMessage: nil)
            }
            let tail = String(data: outData, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let detail = tail.isEmpty ? "esbuild exited with code \(proc.terminationStatus)" : String(tail.suffix(2000))
            return RebuildResult(rebuilt: false, errorMessage: detail)
        } catch {
            return RebuildResult(rebuilt: false, errorMessage: "Could not run esbuild: \(error.localizedDescription)")
        }
    }
}
