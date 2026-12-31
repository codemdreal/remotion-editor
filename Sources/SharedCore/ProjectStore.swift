import Foundation

public enum ProjectStoreError: Error, LocalizedError {
    case directoryNotFound(String)
    case invalidManifest(String)
    case templateNotFound(String)
    case topicRequired(String)

    public var errorDescription: String? {
        switch self {
        case .directoryNotFound(let path): return "Project directory not found: \(path)"
        case .invalidManifest(let msg): return "Invalid project manifest: \(msg)"
        case .templateNotFound(let path): return "Template not found: \(path)"
        case .topicRequired(let msg): return msg
        }
    }
}

public final class ProjectStore {
    public static let manifestFilename = "project.remotion.json"
    public static let selectionFilename = "selection.remotion.json"
    public static var mcpBinaryPath: String { AppPaths.mcpBinaryPath }

    public init() {}

    /// Token-economy rules written into every generated project AGENTS.md
    /// (v2.2.0). Agent harnesses resend the whole history per request, so
    /// request count and context size are the credit cost.
    public static let tokenEconomySection = """
    ## Token Economy (MANDATORY — keep credit cost low)
    Every request resends the whole session history, so fewer, larger steps = far less credit.
    - **Batch edits**: plan the whole change, then edit many files/scenes in as few steps as possible. Never one tiny edit per request.
    - **Compact between phases**: after script, after sample analysis, and before render, run `/compact` (or start a fresh session) so old context leaves the history.
    - **Sample once**: analyse `sample/` ONE time, write a short `style.md` (style, motion, layout, pacing, colours, type), then compact — work from `style.md`, never re-read sample frames.
    - **Never read big generated files**: do NOT read/grep `codes/node_modules/`, `codes/public/player.js` (minified bundle), `codes/package-lock.json`, `outputs/`, or rendered media. They are in `.gitignore` for this reason.
    - **Alignment cheaply**: use `get_alignment` (sentences only by default) or `alignment-summary.json`; fetch word timings only for the scene you are animating (`get_alignment` level=words, sentenceIndex=N). Do not read the full `alignment.json` into context.
    - **Project state cheaply**: `get_project_state` summary is enough; only pass full=true when you truly need every scene prop.
    - **Edit with diffs**: never rewrite a whole scene file for a small change. Prefer shared components + params in projectData over new code per scene.
    - **Cap logs**: build/render output — read only the error tail (last ~40 lines), never dump full logs into context.
    """

    /// .gitignore written into every scaffolded project root (v2.2.0).
    public static let projectGitignore = """
    # Generated / huge — never read these into an AI session
    codes/node_modules/
    codes/.remotion/
    codes/public/player.js
    codes/package-lock.json
    outputs/
    *.mp4
    .DS_Store
    """

    /// Resolves either a project root folder (containing `codes/`) or a direct Remotion code folder.
    public func resolveDirectories(from url: URL) -> (rootURL: URL, codesURL: URL, outputsURL: URL, sampleURL: URL, assetsURL: URL) {
        let fm = FileManager.default
        let codesChild = url.appendingPathComponent("codes")
        if fm.fileExists(atPath: codesChild.path) {
            return (
                rootURL: url,
                codesURL: codesChild,
                outputsURL: url.appendingPathComponent("outputs"),
                sampleURL: url.appendingPathComponent("sample"),
                assetsURL: url.appendingPathComponent("assets")
            )
        }
        // If user opened `<ProjectRoot>/codes`, infer parent as root if `outputs` or `sample` exists
        if url.lastPathComponent == "codes" {
            let parent = url.deletingLastPathComponent()
            return (
                rootURL: parent,
                codesURL: url,
                outputsURL: parent.appendingPathComponent("outputs"),
                sampleURL: parent.appendingPathComponent("sample"),
                assetsURL: parent.appendingPathComponent("assets")
            )
        }
        return (
            rootURL: url,
            codesURL: url,
            outputsURL: url.appendingPathComponent("outputs"),
            sampleURL: url.appendingPathComponent("sample"),
            assetsURL: url.appendingPathComponent("assets")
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
        var project = try decoder.decode(RemotionProject.self, from: data)
        // Legacy projects (pre audio-first flow) with a voiceover track are
        // treated as already synced so rendering is not locked forever.
        if project.composition.flowState == nil,
           project.audioTracks.contains(where: { $0.kind == .voiceover && $0.durationFrames > 0 }) {
            project.composition.flowState = .audioSynced
        }
        return project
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
                name: "Blank Project (Empty Timeline)",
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
        scriptNotes: String = "",
        languages: [LanguageAllocation] = [LanguageAllocation(code: "en", name: "English", nativeName: "English", ratioPercent: 100)],
        scriptSource: ScriptSource? = nil,
        sfxEnabled: Bool = true,
        userScript: String = "",
        templateMode: TemplateMode = .template,
        sampleFileURL: URL? = nil,
        duration: DurationSpec? = nil,
        exportFormats: [ExportFormat] = [],
        brandEndCardEnabled: Bool = true,
        exportQuality: ExportQuality = .p1080
    ) throws -> RemotionProject {
        let resolvedSourceForValidation = scriptSource ?? (autoWriteScript ? .aiGenerated : .userProvided)
        if let topicError = CompositionSettings.topicValidationError(source: resolvedSourceForValidation, topic: scriptTopic) {
            throw ProjectStoreError.topicRequired(topicError)
        }
        let fm = FileManager.default
        let fromSample = templateMode == .fromSample
        // Sample mode: no template scenes/code — only the minimal blank
        // player host so preview/render plumbing exists; AI builds scenes
        // from scratch after analysing sample/.
        let sourceTemplate = fromSample ? (blankTemplateURL ?? templateURL)
            : (customTemplateURL ?? (templateKind == .blank ? (blankTemplateURL ?? templateURL) : templateURL))
        guard fm.fileExists(atPath: sourceTemplate.path) else {
            throw ProjectStoreError.templateNotFound(sourceTemplate.path)
        }

        let codesURL = rootURL.appendingPathComponent("codes")
        let outputsURL = rootURL.appendingPathComponent("outputs")
        let sampleURL = rootURL.appendingPathComponent("sample")
        let scriptsURL = rootURL.appendingPathComponent("scripts")
        let audioURL = rootURL.appendingPathComponent("audio")
        let assetsURL = rootURL.appendingPathComponent("assets")

        for dir in [rootURL, codesURL, outputsURL, sampleURL, assetsURL, scriptsURL, audioURL] {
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
        if fromSample || (templateKind == .blank && customTemplateURL == nil) {
            let sampleVoice = codesURL.appendingPathComponent("public/voiceover.wav")
            try? fm.removeItem(at: sampleVoice)
        }

        // Templates without their own node_modules (e.g. SaasPromo) share the
        // blank template's, so render never falls back to an npx download.
        let codesNodeModules = codesURL.appendingPathComponent("node_modules")
        if !fm.fileExists(atPath: codesNodeModules.path),
           let blankTemplateURL,
           fm.fileExists(atPath: blankTemplateURL.appendingPathComponent("node_modules").path) {
            try? fm.createSymbolicLink(
                at: codesNodeModules,
                withDestinationURL: blankTemplateURL.appendingPathComponent("node_modules"))
        }

        var project: RemotionProject
        if !fromSample && (templateKind == .seoPromo || customTemplateURL != nil) {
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
        let effectiveDuration = duration ?? DurationSpec(mode: .flexible, targetSeconds: targetDurationSeconds, toleranceSeconds: 30)
        project.composition.duration = effectiveDuration
        project.composition.targetDurationSeconds = effectiveDuration.planningSeconds
        let resolvedScriptSource = scriptSource ?? (autoWriteScript ? .aiGenerated : .userProvided)
        project.composition.autoWriteScript = resolvedScriptSource == .aiGenerated
        project.composition.scriptTopic = scriptTopic.trimmingCharacters(in: .whitespacesAndNewlines)
        project.composition.scriptNotes = scriptNotes.trimmingCharacters(in: .whitespacesAndNewlines)
        project.composition.languages = activeLangs
        project.composition.scriptSource = resolvedScriptSource
        project.composition.sfxEnabled = sfxEnabled
        project.composition.exportFormats = exportFormats.isEmpty
            ? [ExportFormat.matching(width: width, height: height) ?? .vertical9x16]
            : ExportFormat.normalized(exportFormats)
        project.composition.brandEndCardEnabled = brandEndCardEnabled
        project.composition.exportQuality = exportQuality
        // Script stage only: no video timing is final until real audio arrives.
        let hasScript = resolvedScriptSource == .aiGenerated
            || !userScript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        project.composition.flowState = hasScript ? .waitingForAudio : .scriptReady
        project.composition.templateMode = templateMode
        project.composition.templateName = fromSample ? nil : sourceTemplate.lastPathComponent
        if fromSample { project.scenes = [] }
        if let sampleFileURL, fm.fileExists(atPath: sampleFileURL.path) {
            let dest = sampleURL.appendingPathComponent(sampleFileURL.lastPathComponent)
            if sampleFileURL.standardizedFileURL != dest.standardizedFileURL {
                try? fm.removeItem(at: dest)
                try fm.copyItem(at: sampleFileURL, to: dest)
            }
        }
        if !brandName.isEmpty { project.composition.brandName = brandName }
        if !websiteUrl.isEmpty { project.composition.websiteUrl = websiteUrl }
        if !ctaText.isEmpty { project.composition.ctaText = ctaText }
        _ = ProjectAssets.applyLogo(rootURL: rootURL, project: &project)
        ProjectAssets.syncAssetsToPublic(rootURL: rootURL, codesURL: codesURL)
        try save(project, to: codesURL)

        // Three voiceover script files: timestamped, plain, and the
        // ElevenLabs expression version ([tags], no timestamps).
        let timedScriptPath = scriptsURL.appendingPathComponent("voiceover-script-with-timestamps.txt")
        let cleanScriptPath = scriptsURL.appendingPathComponent("voiceover-script-clean.txt")
        let expressionScriptPath = scriptsURL.appendingPathComponent("voiceover-script-expression-elevenlabs.txt")
        if resolvedScriptSource == .aiGenerated {
            let generated = ScriptGenerator().generate(
                projectName: projectName,
                brandName: project.composition.brandName,
                websiteUrl: project.composition.websiteUrl,
                ctaText: project.composition.ctaText,
                topic: scriptTopic,
                notes: scriptNotes,
                targetDurationSeconds: effectiveDuration.planningSeconds,
                duration: effectiveDuration,
                languages: activeLangs
            )
            try generated.withTimestamps.write(to: timedScriptPath, atomically: true, encoding: .utf8)
            try generated.cleanWithoutTimestamps.write(to: cleanScriptPath, atomically: true, encoding: .utf8)
            try generated.expressionForElevenLabs.write(to: expressionScriptPath, atomically: true, encoding: .utf8)
        } else {
            let clean = userScript.trimmingCharacters(in: .whitespacesAndNewlines)
            let beats = ScriptBeats.beats(fromCleanScript: clean)
            try (clean.isEmpty ? "" : clean + "\n").write(to: cleanScriptPath, atomically: true, encoding: .utf8)
            try ScriptBeats.timedScript(projectName: projectName, beats: beats, targetDurationSeconds: effectiveDuration.planningSeconds, duration: effectiveDuration)
                .write(to: timedScriptPath, atomically: true, encoding: .utf8)
            try ScriptExpression.expressionScript(fromCleanScript: clean)
                .write(to: expressionScriptPath, atomically: true, encoding: .utf8)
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
        try Self.projectGitignore.write(to: rootURL.appendingPathComponent(".gitignore"), atomically: true, encoding: .utf8)

        // Write README.md documenting project settings
        let readme = """
        # \(projectName)

        - **Aspect Ratio**: \(ratioLabel)
        - **Resolution**: \(width)×\(height)
        - **Frame Rate**: \(fps) fps
        - **Video Length**: \(effectiveDuration.displayLabel) — cover all topics/animations, never cut content for exact seconds; audio decides final length
        - **Languages**: \(langSummary)
        - **Script Source**: \(resolvedScriptSource.displayName) (editable in the app / `scripts/`)
        \(scriptTopic.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "" : "- **Topic**: \(scriptTopic.trimmingCharacters(in: .whitespacesAndNewlines))\n")\(scriptNotes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "" : "- **Angle / Notes**: \(scriptNotes.trimmingCharacters(in: .whitespacesAndNewlines))\n")
        - **SFX**: \(sfxEnabled ? "On (Whoosh one-third volume, Tick, Sting — never Pop)" : "Off")
        - **Export Formats**: \(project.composition.effectiveExportFormats.map { "\($0.rawValue) (\($0.width(quality: project.composition.effectiveExportQuality))x\($0.height(quality: project.composition.effectiveExportQuality)))" }.joined(separator: ", ")) at \(project.composition.effectiveExportQuality.displayName) — one project, multi-format export, outputs named `<name>-16x9.mp4` (non-1080p adds a quality suffix, e.g. `<name>-16x9-4k.mp4`).
        - **Brand End Card**: \(brandEndCardEnabled ? "On — brand/logo/CTA end card at the end" : "Off — NO brand end card, no logo/CTA outro")
        - **Start Mode**: \(fromSample ? "From my sample video (no template) — AI analyses `sample/` and builds scenes from scratch in that style" : "Template: \(sourceTemplate.lastPathComponent)")
        - **State**: \(project.composition.effectiveFlowState.displayName) — audio is the master clock
        - **Brand**: \(project.composition.brandName) (\(project.composition.websiteUrl))

        Agent workflow, folder rules and token-economy rules live in `AGENTS.md` (single source — not duplicated here).
        """
        try readme.write(to: rootURL.appendingPathComponent("README.md"), atomically: true, encoding: .utf8)

        // Write AGENTS.md so Antigravity IDE automatically follows project specs, language mix, scripts, sample isolation, and MCP workflow
        let sampleModeSection = fromSample ? """
        ## NO TEMPLATE — Build From the Sample Video (MANDATORY, DO THIS FIRST)
        This project was created in **fromSample** mode: there is deliberately NO template and no pre-made scenes. Do NOT fall back to any built-in template scenes.
        1. **FIRST analyse the sample video in `sample/`** (`\(sampleURL.path)`, `list_sample` MCP tool): extract/watch frames and note its style, motion, layout, pacing, typography, colours, transitions and scene structure.
        2. Then **build the scenes and code from scratch** in `codes/src/scenes/` in that analysed style, matched to the script beats and the flexible duration below.
        3. If `sample/` is still empty, ask the user to drop their sample video there before building scenes — do not invent a style from a template.
        4. Assets still come from `assets/` (below): your logo/branding replaces the sample's. Script -> audio -> sync order and the render gate are unchanged.

        """ : ""
        let agentsMd = """
        # AGENTS.md — \(projectName)

        ## Required Skills
        Before writing or modifying any video code in this workspace, you MUST read and follow:
        - Remotion best practices: follow the official Remotion documentation for compositions, sequences, and rendering.

        \(sampleModeSection)## Sample vs Assets (MANDATORY — BOTH rules together, read before building any scene)
        These two rules apply AT THE SAME TIME — never one instead of the other:
        1. **STYLE comes from the sample video** (`sample/`, `\(sampleURL.path)`): follow its style, motion, layout, typography and pacing closely. Do NOT forget or drop the sample style just because assets are provided — the finished video must look and move like the sample.
        2. **ASSETS come from `assets/`** (`\(assetsURL.path)`): FIRST check `assets/` with the `list_assets` MCP tool. **If assets exist there, you MUST use those exact files in the video** — the user's logo, images and clips. Do not substitute stock, AI-generated or sample media for an asset the user provided.
        - Where the sample shows another logo/branding, REPLACE it with the `assets/` logo/branding: `assets/logo.svg`/`logo.png` is the user's own logo, composition `logoPath` points to it, and it replaces the sample logo everywhere. **NEVER ship the sample's branding**, and never AI-draw, redraw or recolor a logo.
        - Example: the sample is a fast kinetic-typography promo carrying another company's logo, and `assets/` contains the user's `logo.svg` — rebuild the same kinetic style, pacing and layout as the sample, but with the user's `assets/logo.svg` in place of the sample logo. Same style, user's assets.
        - Use other assets (images/clips) via `staticFile("assets/<name>")`; they sync to `codes/public/assets/` on rebuild (`list_assets` MCP tool shows them).
        - **NEVER** copy scenes/themes from `video 1` or any other unrelated project directory.
        - Design every scene in `codes/src/scenes/` freshly to match the sample style.\n\n        ## Duration (FLEXIBLE — coverage wins over seconds)\n        \(effectiveDuration.agentInstruction)

        ## Export Formats (RESPONSIVE layout — design for every selected format)
        This project exports to: \(project.composition.effectiveExportFormats.map { $0.displayName(quality: project.composition.effectiveExportQuality) }.joined(separator: "; ")) at \(project.composition.effectiveExportQuality.displayName) quality.
        The same scenes render once per format; composition `width`/`height` props change per format, so layout MUST adapt — never hard-code pixel positions for one size. Use `useVideoConfig()` width/height, percentage/flex layout, and scale type from the smaller dimension.
        Text safe zones per format:
        \(project.composition.effectiveExportFormats.map { "- " + $0.safeAreaGuidance }.joined(separator: "\n"))
        Check every scene in the narrowest selected format: nothing clipped, captions inside the safe zone, logo clear of platform UI.

        ## Brand End Card: \(brandEndCardEnabled ? "ON" : "OFF")
        \(brandEndCardEnabled
            ? "Finish with a brand end card: user's logo from `assets/` (exact file, never redrawn), brand name, website and CTA. Keep it inside every format's safe zone."
            : "The user disabled the brand end card for this project: do NOT add a brand/logo/CTA end card or outro scene, and do not end on a pricing/CTA card. End on the last content scene. (A small corner logo during content is only allowed if the user asks.)")

        ## Language & Script Rules
        - **Target Languages & Ratios**: \(langSummary)
        - **All On-Screen Video Texts & Spoken Voiceover Scripts** MUST follow the selected language(s) and ratio above.
        - **Auto-Script Writing**: \(autoWriteScript ? "ENABLED" : "Optional")
        \(scriptTopic.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "" : "- **Script Topic (generate the script ABOUT this)**: \(scriptTopic.trimmingCharacters(in: .whitespacesAndNewlines))\n")\(scriptNotes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "" : "- **Angle / Notes**: \(scriptNotes.trimmingCharacters(in: .whitespacesAndNewlines))\n")- When writing or updating scripts for the video:
          1. Write **`\(timedScriptPath.path)`** WITH `[MM:SS - MM:SS]` timestamps as a planning guide for the duration **\(effectiveDuration.displayLabel)** and scene cuts. \(effectiveDuration.agentInstruction)
          2. Write **`\(cleanScriptPath.path)`** WITHOUT timestamps, labels, or stage directions (pure spoken text ready for external TTS/voiceover generation).
          3. Write **`\(expressionScriptPath.path)`** — the ElevenLabs version: the SAME plain spoken text with expression audio tags in square brackets before the sentence/phrase they colour, e.g. `[excited]`, `[curious]`, `[serious]`, `[sighs]`, `[whispers]`, `[laughs]`, `[confident]`, `[enthusiastic]`, `[warm]`, `[pause]`. NO timestamps in this file, ever. One or two tags per beat, matched to the emotion of that line; do not tag every sentence.

        ## Project Information
        - **Project Name**: \(projectName)
        - **Workspace Path**: `\(rootURL.path)`
        - **Codes Directory**: `\(codesURL.path)`
        - **Outputs Directory**: `\(outputsURL.path)`
        - **Sample Directory**: `\(sampleURL.path)` (style reference only)
        - **Assets Directory**: `\(assetsURL.path)` (use these exact files; logo here replaces sample logo)
        - **Scripts Directory**: `\(scriptsURL.path)`
        - **Duration**: \(effectiveDuration.displayLabel) (planning guide \(effectiveDuration.planningSeconds)s)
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

        ## Audio-First Flow (MANDATORY ORDER)
        Audio is the master clock. Never build final scene timing or render before real audio is synced — that is what breaks audio/video sync.
        1. **Script**: source = \(resolvedScriptSource.displayName). The script in `scripts/` is editable by the user in the app; respect their edited version, never overwrite it silently.
        2. **Audio**: the user drops the finished voiceover into `\(audioURL.path)` (`voiceover.mp3`/`.wav`). Check with the `check_audio` MCP tool; `wait_for_audio` blocks until it appears and syncs.
        3. **Sync + Align**: the app aligns the voice to the script with Whisper and writes `alignment.json` in the project root (copy in `audio/`). If the script is edited after sync, state returns to waiting-for-audio and re-sync + re-align are required.

        ## Voice Alignment (MANDATORY when building scenes)
        When the user says "video create করো" (create the video) after audio is synced, FIRST call `get_alignment` (sentences only by default — cheap) or read `alignment-summary.json`. Do NOT read the full word-level `alignment.json` into context.
        - Sentences carry exact `start`/`end` seconds. **Scenes are bound to sentences** — a scene starts/ends only on a sentence boundary, never mid-sentence. Group whole sentences per scene; never split a sentence across scenes.
        - Word-by-word times (inner animation: kinetic reveals, counters, highlights on the spoken word): fetch ONLY the sentence you are animating via `get_alignment` level=words, sentenceIndex=N.
        - The script text is the truth (Whisper timings force-aligned onto it); if audio and script disagree, follow the alignment.
        - If no alignment exists, call `align_audio` MCP tool; if that fails, fall back to speech pauses and say so.
        4. **SFX**: \(sfxEnabled ? "enabled — Whoosh at one-third volume on scene changes, Tick on counters, Sting on the end card. NEVER Pop/Pop Strong." : "disabled for this project — add no SFX.")
        5. **Render**: only when project state is `audioSynced`/`done`. `render_video` refuses earlier states.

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

        \(Self.tokenEconomySection)
        """
        try agentsMd.write(to: rootURL.appendingPathComponent("AGENTS.md"), atomically: true, encoding: .utf8)

        return project
    }


    // MARK: - Audio-first workflow

    public func scriptsDirectory(rootURL: URL) -> URL { rootURL.appendingPathComponent("scripts") }
    public func audioDirectory(rootURL: URL) -> URL { rootURL.appendingPathComponent("audio") }

    /// Whisper word+sentence alignment for the synced voiceover.
    public func alignmentURL(rootURL: URL) -> URL {
        rootURL.appendingPathComponent("alignment.json")
    }
    public func alignmentSummaryURL(rootURL: URL) -> URL {
        rootURL.appendingPathComponent("alignment-summary.json")
    }

    public func readAlignment(rootURL: URL) -> VoiceAlignment? {
        guard let data = try? Data(contentsOf: alignmentURL(rootURL: rootURL)) else { return nil }
        return try? JSONDecoder().decode(VoiceAlignment.self, from: data)
    }

    /// Writes alignment.json (project root + audio/ copy), retimes scenes
    /// to sentence boundaries, re-places SFX, and makes sure the project
    /// AGENTS.md tells the code editor to use it. Returns updated project.
    @discardableResult
    public func applyAlignment(_ alignment: VoiceAlignment, rootURL: URL) throws -> RemotionProject {
        let resolved = resolveDirectories(from: rootURL)
        var project = try load(from: resolved.codesURL)
        let fps = max(1, project.composition.fps)
        if project.scenes.isEmpty {
            project.scenes = alignment.sentences.map { sentence in
                SceneClip(type: .blankTitle,
                          title: String(sentence.text.prefix(48)),
                          transitionIn: TransitionSpec())
            }
            if !project.scenes.isEmpty {
                project.scenes[0].transitionIn = TransitionSpec(type: .none, durationFrames: 0)
            }
        }
        project.scenes = SentenceSceneRetiming.retime(
            scenes: project.scenes, alignment: alignment, fps: fps)
        if project.composition.effectiveSfxEnabled {
            var tracks = project.audioTracks.filter { $0.kind != .sfx }
            for cue in SfxPlanner.plan(scenes: project.scenes, fps: fps, enabled: true) {
                tracks.append(AudioClip(
                    name: "SFX \(cue.type.rawValue.capitalized)",
                    filePath: cue.type.fileName,
                    startFrame: cue.startFrame,
                    durationFrames: fps,
                    volume: cue.volume,
                    kind: .sfx,
                    sfxType: cue.type))
            }
            project.audioTracks = tracks
        }
        project.composition.flowState = .audioSynced
        // Compact (not pretty-printed): alignment.json is machine-read and
        // word-level; pretty printing roughly doubles its size/tokens.
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(alignment)
        try data.write(to: alignmentURL(rootURL: resolved.rootURL), options: .atomic)
        try? FileManager.default.createDirectory(
            at: audioDirectory(rootURL: resolved.rootURL), withIntermediateDirectories: true)
        try? data.write(to: audioDirectory(rootURL: resolved.rootURL)
            .appendingPathComponent("alignment.json"), options: .atomic)
        // Sentences-only summary: what agents read by default.
        if let summaryData = try? encoder.encode(alignment.summary) {
            try? summaryData.write(to: alignmentSummaryURL(rootURL: resolved.rootURL), options: .atomic)
        }
        ensureAlignmentInstruction(rootURL: resolved.rootURL)
        try save(project, to: resolved.codesURL)
        return project
    }

    /// Existing projects predate alignment.json: append the instruction to
    /// their AGENTS.md once so the code editor knows to read it.
    private func ensureAlignmentInstruction(rootURL: URL) {
        let agentsURL = rootURL.appendingPathComponent("AGENTS.md")
        guard var text = try? String(contentsOf: agentsURL, encoding: .utf8) else { return }
        var changed = false
        if !text.contains("alignment.json") && !text.contains("get_alignment") {
            text += """

            ## Voice Alignment (MANDATORY when building scenes)
            When the user says "video create করো" (create the video) after audio is synced, FIRST call `get_alignment` (sentences only by default) or read `alignment-summary.json`. Scenes are bound to sentences — cuts only on sentence boundaries, group whole sentences per scene. Word times for inner animation: `get_alignment` level=words, sentenceIndex=N, only for the scene being animated. Script text is the truth. If no alignment exists, call `align_audio`; if that fails, fall back to speech pauses and say so.
            """
            changed = true
        }
        // v2.2.0 migration: existing projects gain token-economy rules once.
        if !text.contains("Token Economy") {
            text += "\n\n" + Self.tokenEconomySection + "\n"
            changed = true
        }
        // v2.2.0 migration: scaffold .gitignore for existing projects.
        let gitignoreURL = rootURL.appendingPathComponent(".gitignore")
        if !FileManager.default.fileExists(atPath: gitignoreURL.path) {
            try? Self.projectGitignore.write(to: gitignoreURL, atomically: true, encoding: .utf8)
        }
        if changed { try? text.write(to: agentsURL, atomically: true, encoding: .utf8) }
    }
    public func assetsDirectory(rootURL: URL) -> URL { ProjectAssets.assetsDirectory(rootURL: rootURL) }
    public func sampleDirectory(rootURL: URL) -> URL { ProjectAssets.sampleDirectory(rootURL: rootURL) }
    public func timedScriptURL(rootURL: URL) -> URL {
        scriptsDirectory(rootURL: rootURL).appendingPathComponent("voiceover-script-with-timestamps.txt")
    }
    public func cleanScriptURL(rootURL: URL) -> URL {
        scriptsDirectory(rootURL: rootURL).appendingPathComponent("voiceover-script-clean.txt")
    }

    public func expressionScriptURL(rootURL: URL) -> URL {
        scriptsDirectory(rootURL: rootURL).appendingPathComponent("voiceover-script-expression-elevenlabs.txt")
    }

    public func readScripts(rootURL: URL) -> (timed: String, clean: String, expression: String) {
        let timed = (try? String(contentsOf: timedScriptURL(rootURL: rootURL), encoding: .utf8)) ?? ""
        let clean = (try? String(contentsOf: cleanScriptURL(rootURL: rootURL), encoding: .utf8)) ?? ""
        var expression = (try? String(contentsOf: expressionScriptURL(rootURL: rootURL), encoding: .utf8)) ?? ""
        // Older projects have no expression file yet: derive it on the fly.
        if expression.isEmpty, !clean.isEmpty {
            expression = ScriptExpression.expressionScript(fromCleanScript: clean)
        }
        return (timed, clean, expression)
    }

    /// Save a hand-edited ElevenLabs expression script as-is (manual tags).
    public func saveExpressionScript(_ expression: String, rootURL: URL) throws {
        let resolved = resolveDirectories(from: rootURL)
        try FileManager.default.createDirectory(at: scriptsDirectory(rootURL: resolved.rootURL), withIntermediateDirectories: true)
        let text = expression.trimmingCharacters(in: .whitespacesAndNewlines)
        try (text.isEmpty ? "" : text + "\n").write(to: expressionScriptURL(rootURL: resolved.rootURL), atomically: true, encoding: .utf8)
    }

    /// Saves an edited clean script, regenerates the timestamped version from
    /// it, and moves the project back to waiting-for-audio if audio was
    /// already synced (timing no longer matches the words).
    /// Returns true when a re-sync is now required.
    @discardableResult
    public func saveEditedScript(cleanScript: String, rootURL: URL) throws -> Bool {
        try saveEditedScriptDetailed(cleanScript: cleanScript, rootURL: rootURL).needsResync
    }

    /// As above, plus the ElevenLabs expression version: regenerated from the
    /// new clean script UNLESS the existing expression file was hand-edited
    /// (its spoken words differ from the previous clean script) — then it is
    /// preserved untouched and `expressionPreserved` reports that, so the UI
    /// can warn instead of silently overwriting manual tags.
    @discardableResult
    public func saveEditedScriptDetailed(
        cleanScript: String, rootURL: URL
    ) throws -> (needsResync: Bool, expressionPreserved: Bool) {
        let resolved = resolveDirectories(from: rootURL)
        var project = try load(from: resolved.codesURL)
        let previous = readScripts(rootURL: resolved.rootURL)
        let clean = cleanScript.trimmingCharacters(in: .whitespacesAndNewlines)
        try FileManager.default.createDirectory(at: scriptsDirectory(rootURL: resolved.rootURL), withIntermediateDirectories: true)
        try (clean.isEmpty ? "" : clean + "\n").write(to: cleanScriptURL(rootURL: resolved.rootURL), atomically: true, encoding: .utf8)
        let beats = ScriptBeats.beats(fromCleanScript: clean)
        try ScriptBeats.timedScript(
            projectName: project.projectName,
            beats: beats,
            targetDurationSeconds: project.composition.effectiveDuration.planningSeconds,
            duration: project.composition.effectiveDuration
        ).write(to: timedScriptURL(rootURL: resolved.rootURL), atomically: true, encoding: .utf8)

        // Preserved when the file on disk differs at all from what we would
        // auto-generate from the previous plain script (hand-tuned tags too).
        let expressionPreserved = !previous.expression.isEmpty
            && previous.expression.trimmingCharacters(in: .whitespacesAndNewlines)
                != ScriptExpression.expressionScript(fromCleanScript: previous.clean)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
        if !expressionPreserved {
            try ScriptExpression.expressionScript(fromCleanScript: clean)
                .write(to: expressionScriptURL(rootURL: resolved.rootURL), atomically: true, encoding: .utf8)
        }

        let wasSynced = project.composition.effectiveFlowState == .audioSynced
            || project.composition.effectiveFlowState == .done
        project.composition.flowState = clean.isEmpty ? .scriptReady : .waitingForAudio
        try save(project, to: resolved.codesURL)
        return (wasSynced && !clean.isEmpty, expressionPreserved)
    }

    /// Newest voiceover file waiting in `<root>/audio/`, if any.
    public func findVoiceoverInAudioFolder(rootURL: URL) -> URL? {
        let dir = audioDirectory(rootURL: rootURL)
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.contentModificationDateKey]) else {
            return nil
        }
        let audioExts: Set<String> = ["mp3", "wav", "m4a", "aac", "aiff", "caf"]
        let candidates = files.filter { audioExts.contains($0.pathExtension.lowercased()) && !$0.lastPathComponent.hasPrefix(".") }
        return candidates.max { a, b in
            let da = (try? a.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            let db = (try? b.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            return da < db
        }
    }

    /// Imports a voiceover file, retimes every scene from its real pauses,
    /// (re)places SFX cues when enabled, and marks the project audioSynced.
    /// This is the one place scene timing becomes final.
    @discardableResult
    public func syncProjectToVoiceover(rootURL: URL, voiceoverURL: URL) throws -> RemotionProject {
        let resolved = resolveDirectories(from: rootURL)
        var project = try load(from: resolved.codesURL)
        let fps = max(1, project.composition.fps)

        let publicDir = resolved.codesURL.appendingPathComponent("public")
        try FileManager.default.createDirectory(at: publicDir, withIntermediateDirectories: true)
        let destName = "voiceover.\(voiceoverURL.pathExtension.lowercased())"
        let destURL = publicDir.appendingPathComponent(destName)
        if voiceoverURL.standardizedFileURL != destURL.standardizedFileURL {
            try? FileManager.default.removeItem(at: destURL)
            try FileManager.default.copyItem(at: voiceoverURL, to: destURL)
        }

        let analysis = try AudioAnalyzer().analyze(url: destURL)
        guard analysis.durationSeconds > 0 else {
            throw ProjectStoreError.invalidManifest("Voiceover audio has zero duration: \(voiceoverURL.lastPathComponent)")
        }

        // No scenes yet: one starter scene per script beat.
        if project.scenes.isEmpty {
            let beats = ScriptBeats.beats(fromCleanScript: readScripts(rootURL: resolved.rootURL).clean)
            let count = max(1, beats.count)
            project.scenes = (0..<count).map { i in
                SceneClip(
                    type: .blankTitle,
                    title: beats.indices.contains(i) ? String(beats[i].prefix(48)) : "Scene \(i + 1)",
                    transitionIn: i == 0 ? TransitionSpec(type: .none, durationFrames: 0) : TransitionSpec()
                )
            }
        }

        project.scenes = SceneRetiming.retime(
            scenes: project.scenes,
            pauseTimestampsSec: analysis.pauseTimestampsSec,
            audioDurationSec: analysis.durationSeconds,
            fps: fps
        )

        // Replace voiceover + SFX tracks; keep music/other layers untouched.
        var tracks = project.audioTracks.filter { $0.kind == .music || $0.kind == .other }
        tracks.insert(AudioClip(
            name: voiceoverURL.lastPathComponent,
            filePath: destName,
            startFrame: 0,
            durationFrames: Int(round(analysis.durationSeconds * Double(fps))),
            volume: 1.0,
            detectedPausesSec: analysis.pauseTimestampsSec,
            kind: .voiceover
        ), at: 0)

        if project.composition.effectiveSfxEnabled {
            for cue in SfxPlanner.plan(scenes: project.scenes, fps: fps, enabled: true) {
                tracks.append(AudioClip(
                    name: "SFX \(cue.type.rawValue.capitalized)",
                    filePath: cue.type.fileName,
                    startFrame: cue.startFrame,
                    durationFrames: fps,
                    volume: cue.volume,
                    kind: .sfx,
                    sfxType: cue.type
                ))
            }
        }
        project.audioTracks = tracks
        project.composition.flowState = .audioSynced
        try save(project, to: resolved.codesURL)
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
        // assets/ -> codes/public/assets/ so staticFile() works; refresh logoPath.
        let resolvedDirs = resolveDirectories(from: codesURL)
        ProjectAssets.syncAssetsToPublic(rootURL: resolvedDirs.rootURL, codesURL: codesURL)
        if var proj = try? load(from: codesURL), ProjectAssets.applyLogo(rootURL: resolvedDirs.rootURL, project: &proj) {
            try? save(proj, to: codesURL)
        }
        let playerJS = codesURL.appendingPathComponent("public/player.js")
        let playerHost = codesURL.appendingPathComponent("src/PlayerHost.tsx")
        let esbuildBin = codesURL.appendingPathComponent("node_modules/.bin/esbuild")

        guard fm.fileExists(atPath: playerHost.path) else {
            return RebuildResult(rebuilt: false, errorMessage: "src/PlayerHost.tsx not found in \(codesURL.path)")
        }
        guard fm.fileExists(atPath: esbuildBin.path) else {
            return RebuildResult(rebuilt: false, errorMessage: "esbuild not found at \(esbuildBin.path). Run npm install in the project codes folder first.")
        }

        // PlayerHost.tsx is app-owned bridge code: refresh the
        // project's copy from Templates/shared so bridge fixes
        // (e.g. v1.7.1 playhead) reach existing projects.
        let hostSynced = PlayerHostSync.syncProjectPlayerHost(
            codesURL: codesURL, templatesRoot: AppPaths.templatesRootURL)

        var needsRebuild = force || hostSynced || !fm.fileExists(atPath: playerJS.path)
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
