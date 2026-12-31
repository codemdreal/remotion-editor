import Foundation
import SharedCore

// MARK: - JSON-RPC / MCP Types

struct RPCRequest: Decodable {
    let jsonrpc: String?
    let id: JSONValue?
    let method: String
    let params: [String: JSONValue]?
}

struct RPCResponse: Encodable {
    var jsonrpc: String = "2.0"
    let id: JSONValue?
    let result: JSONValue?
    let error: RPCError?

    init(id: JSONValue?, result: JSONValue?, error: RPCError?) {
        self.id = id
        self.result = result
        self.error = error
    }
}

struct RPCError: Encodable {
    let code: Int
    let message: String
}

// MARK: - MCP Server State

final class MCPHandler {
    private let store = ProjectStore()
    private let analyzer = AudioAnalyzer()
    private let renderManager = RenderManager()
    private let ipc = IPCClient()
    private var defaultTemplate: URL { AppPaths.defaultTemplateURL }
    private var blankTemplate: URL { AppPaths.blankTemplateURL }

    private var activeProjectPath: String?

    func handle(_ req: RPCRequest) async -> RPCResponse? {
        switch req.method {
        case "initialize":
            let res: JSONValue = .object([
                "protocolVersion": .string("2024-11-05"),
                "capabilities": .object(["tools": .object([:])]),
                "serverInfo": .object([
                    "name": .string("remotion-editor-mcp"),
                    "version": .string("1.7.0")
                ])
            ])
            return RPCResponse(id: req.id, result: res, error: nil)

        case "notifications/initialized":
            return nil

        case "tools/list":
            return RPCResponse(id: req.id, result: .object(["tools": toolDefinitions()]), error: nil)

        case "tools/call":
            guard let params = req.params,
                  let name = params["name"]?.stringValue else {
                return RPCResponse(id: req.id, result: nil, error: RPCError(code: -32602, message: "Missing tool name"))
            }
            let args: [String: JSONValue]
            if case .object(let a) = params["arguments"] {
                args = a
            } else {
                args = [:]
            }
            let output = await callTool(name: name, args: args)
            return RPCResponse(id: req.id, result: output, error: nil)

        default:
            if req.id == nil { return nil }
            return RPCResponse(id: req.id, result: nil, error: RPCError(code: -32601, message: "Method not found: \(req.method)"))
        }
    }

    private func resolveProjectURL(_ args: [String: JSONValue]) async -> URL? {
        if let path = args["projectPath"]?.stringValue, !path.isEmpty {
            let resolved = store.resolveDirectories(from: URL(fileURLWithPath: path))
            activeProjectPath = resolved.codesURL.path
            return resolved.codesURL
        }
        if let active = activeProjectPath {
            return store.resolveDirectories(from: URL(fileURLWithPath: active)).codesURL
        }
        if let resp = await ipc.send(IPCCommand(action: "get_state")),
           let path = resp.data?["projectDirectory"]?.stringValue, !path.isEmpty {
            let resolved = store.resolveDirectories(from: URL(fileURLWithPath: path))
            activeProjectPath = resolved.codesURL.path
            return resolved.codesURL
        }
        return defaultTemplate
    }

    private func notifyGUIReload() async {
        _ = await ipc.send(IPCCommand(action: "reload_from_disk"))
    }

    private func textResult(_ text: String, isError: Bool = false) -> JSONValue {
        .object([
            "content": .array([.object(["type": .string("text"), "text": .string(text)])]),
            "isError": .bool(isError)
        ])
    }

    private func callTool(name: String, args: [String: JSONValue]) async -> JSONValue {
        do {
            switch name {
            case "list_scene_types":
                let list = SceneType.allBuiltIn.map { "\($0.rawValue): \($0.displayName) (default \($0.defaultDurationFrames)f, theme: \($0.defaultTheme.rawValue))" }.joined(separator: "\n")
                return textResult(list)

            case "create_project_from_template":
                guard let dest = args["destinationPath"]?.stringValue else {
                    return textResult("Missing destinationPath", isError: true)
                }
                let projName = args["projectName"]?.stringValue ?? "New Remotion Video"
                // mode/templateMode: "template" (default) or "fromSample" (no
                // template — AI analyses sample/ and builds from scratch).
                let modeRaw = args["mode"]?.stringValue ?? args["templateMode"]?.stringValue ?? "template"
                guard let templateMode = TemplateMode(rawValue: modeRaw) else {
                    return textResult("Invalid mode '\(modeRaw)'. Use 'template' or 'fromSample'.", isError: true)
                }
                let templateKind = ProjectTemplateKind(rawValue: args["templateKind"]?.stringValue ?? "blank") ?? .blank
                let samplePath = args["samplePath"]?.stringValue
                if templateMode == .fromSample, let samplePath,
                   !FileManager.default.fileExists(atPath: samplePath) {
                    return textResult("samplePath not found: \(samplePath)", isError: true)
                }
                let preset = VideoAspectPreset(rawValue: args["aspectPreset"]?.stringValue ?? "") ?? .vertical720
                let width = args["width"]?.doubleValue.map { Int($0) } ?? preset.width
                let height = args["height"]?.doubleValue.map { Int($0) } ?? preset.height
                let fps = args["fps"]?.doubleValue.map { Int($0) } ?? 60
                let targetDuration = args["targetDurationSeconds"]?.doubleValue.map { max(5, Int($0)) } ?? 60
                let durationModeRaw = args["durationMode"]?.stringValue ?? "flexible"
                guard let durationMode = DurationMode(rawValue: durationModeRaw) else {
                    return textResult("Invalid durationMode '\(durationModeRaw)'. Use flexible, range or noFixed.", isError: true)
                }
                let durationSpec = DurationSpec(
                    mode: durationMode,
                    targetSeconds: targetDuration,
                    toleranceSeconds: args["durationToleranceSeconds"]?.doubleValue.map { max(0, Int($0)) } ?? 30,
                    minSeconds: args["durationMinSeconds"]?.doubleValue.map { max(5, Int($0)) } ?? 30,
                    maxSeconds: args["durationMaxSeconds"]?.doubleValue.map { max(5, Int($0)) } ?? 120)
                let brandName = args["brandName"]?.stringValue ?? "My Brand"
                let websiteUrl = args["websiteUrl"]?.stringValue ?? "www.example.com"
                let ctaText = args["ctaText"]?.stringValue ?? "Get Started"
                let scriptSource = ScriptSource(rawValue: args["scriptSource"]?.stringValue ?? "")
                    ?? ((args["autoWriteScript"]?.boolValue ?? false) ? .aiGenerated : .userProvided)
                let autoWriteScript = scriptSource == .aiGenerated
                let scriptTopic = args["topic"]?.stringValue ?? args["scriptTopic"]?.stringValue ?? ""
                let scriptNotes = args["scriptNotes"]?.stringValue ?? args["notes"]?.stringValue ?? ""
                let sfxEnabled = args["sfxEnabled"]?.boolValue ?? true
                var exportFormats: [ExportFormat] = []
                if let rawFormats = args["exportFormats"]?.arrayValue {
                    for raw in rawFormats.compactMap({ $0.stringValue }) {
                        guard let f = ExportFormat.parse(raw) else {
                            return textResult("Invalid export format '\(raw)'. Use 16:9, 9:16, 1:1, 4:5.", isError: true)
                        }
                        exportFormats.append(f)
                    }
                }
                let brandEndCardEnabled = args["brandEndCardEnabled"]?.boolValue ?? true
                let captionsEnabled = args["captionsEnabled"]?.boolValue ?? true
                let exportQuality: ExportQuality
                if let rawQuality = args["exportQuality"]?.stringValue {
                    guard let parsed = ExportQuality.parse(rawQuality) else {
                        return textResult("Invalid exportQuality '\(rawQuality)'. Use 720p, 1080p or 4k.", isError: true)
                    }
                    exportQuality = parsed
                } else {
                    exportQuality = preset.exportQuality
                }
                let userScript = args["userScript"]?.stringValue ?? ""
                let targetSceneSeconds = args["targetSceneSeconds"]?.doubleValue
                    .map { min(max($0, 2), 20) } ?? SceneCountSuggestion.defaultTargetSceneSec

                var langAllocs: [LanguageAllocation] = []
                if let langCodes = args["languages"]?.arrayValue {
                    let codes = langCodes.compactMap { $0.stringValue }
                    let pct = codes.isEmpty ? 100 : (100 / codes.count)
                    for (idx, code) in codes.enumerated() {
                        let found = VideoLanguage.allMajor.first(where: { $0.code == code })
                        langAllocs.append(LanguageAllocation(
                            code: code,
                            name: found?.name ?? code.uppercased(),
                            nativeName: found?.nativeName ?? code.uppercased(),
                            ratioPercent: pct + (idx == 0 ? (100 % max(1, codes.count)) : 0)
                        ))
                    }
                }
                if langAllocs.isEmpty {
                    langAllocs = [LanguageAllocation(code: "en", name: "English", nativeName: "English", ratioPercent: 100)]
                }

                let rootURL = URL(fileURLWithPath: dest)
                let proj = try store.createStructuredProject(
                    templateURL: defaultTemplate,
                    blankTemplateURL: blankTemplate,
                    rootURL: rootURL,
                    projectName: projName,
                    templateKind: templateKind,
                    width: width,
                    height: height,
                    fps: fps,
                    targetDurationSeconds: durationSpec.planningSeconds,
                    brandName: brandName,
                    websiteUrl: websiteUrl,
                    ctaText: ctaText,
                    ratioLabel: preset.ratioLabel,
                    autoWriteScript: autoWriteScript,
                    scriptTopic: scriptTopic,
                    scriptNotes: scriptNotes,
                    languages: langAllocs,
                    scriptSource: scriptSource,
                    sfxEnabled: sfxEnabled,
                    userScript: userScript,
                    templateMode: templateMode,
                    sampleFileURL: samplePath.map { URL(fileURLWithPath: $0) },
                    duration: durationSpec,
                    exportFormats: exportFormats,
                    brandEndCardEnabled: brandEndCardEnabled,
                    captionsEnabled: captionsEnabled,
                    exportQuality: exportQuality,
                    targetSceneSeconds: targetSceneSeconds
                )
                let codesURL = rootURL.appendingPathComponent("codes")
                activeProjectPath = codesURL.path
                _ = await ipc.send(IPCCommand(action: "open_project", payload: ["path": .string(rootURL.path)]))
                return textResult("Created '\(proj.projectName)' at \(dest) (\(width)x\(height), duration \(durationSpec.displayLabel) @ \(fps)fps). Length rule: \(durationSpec.agentInstruction). Mode: \(proj.composition.effectiveTemplateMode.rawValue)\(proj.composition.templateName.map { " (\($0))" } ?? ""). State: \(proj.composition.effectiveFlowState.rawValue). Script source: \(scriptSource.rawValue)\(scriptTopic.isEmpty ? "" : ", topic: \(scriptTopic)"), SFX: \(sfxEnabled ? "on" : "off"). Export formats: \(proj.composition.effectiveExportFormats.map { $0.rawValue }.joined(separator: ", ")) at \(proj.composition.effectiveExportQuality.displayName) (responsive layout, per-format safe zones in AGENTS.md). Brand end card: \(proj.composition.effectiveBrandEndCardEnabled ? "on" : "OFF — no brand/logo/CTA outro"). Captions: \(proj.composition.effectiveCaptionsEnabled ? "ON (running bottom captions from alignment times)" : "OFF (no caption overlays)"). Sample style: if sample/ has a video, write/reuse detailed sample/style-profile.md first (see AGENTS.md). Folders (both rules together): sample/ = style comes from the sample video, follow its style/motion/layout/pacing closely, never ship its branding; assets/ = assets come from here, use those exact logo/images/clips in the video (assets/logo.* replaces sample logo). Short commands (full rules in project AGENTS.md): user says 'generate script' (read saved topic/details, write timestamped/plain/ElevenLabs-expression scripts + storyboard DRAFT, report word count + duration estimate, then wait for audio), imports ElevenLabs audio, says 'generate visual script' (finalize storyboard from alignment + real audio duration, approximate scenes), then 'make the video' (build scenes from FINAL storyboard + alignment and render; audio is the truth, never cut/shorten). Audio is the truth: never cut/shorten it; scene count is approximate, derived from real audio (~\(Int(targetSceneSeconds.rounded()))s/scene). Next: review/edit scripts/, make audio, drop it in \(dest)/audio/ as voiceover.mp3, then check_audio / wait_for_audio. Do NOT render before audioSynced.")

            case "open_project":
                guard let path = args["projectPath"]?.stringValue else {
                    return textResult("Missing projectPath", isError: true)
                }
                let resolved = store.resolveDirectories(from: URL(fileURLWithPath: path))
                let proj = try store.load(from: resolved.codesURL)
                activeProjectPath = resolved.codesURL.path
                _ = await ipc.send(IPCCommand(action: "open_project", payload: ["path": .string(resolved.rootURL.path)]))
                return textResult("Opened '\(proj.projectName)' (\(proj.scenes.count) scenes, \(proj.totalDurationFrames) frames @ \(proj.composition.fps)fps).")

            case "get_project_state":
                guard let url = await resolveProjectURL(args) else {
                    return textResult("No active project", isError: true)
                }
                let proj = try store.load(from: url)
                let root = store.resolveDirectories(from: url).rootURL
                // Summary by default (v2.2.0 token economy); full=true appends
                // the whole project JSON only when explicitly requested.
                let sceneLines = proj.scenes.enumerated().map {
                    "scene[\($0.offset)] id=\($0.element.id) type=\($0.element.type.rawValue) title=\"\($0.element.title)\" frames=\($0.element.durationFrames)"
                }.joined(separator: "\n")
                let estimate = ScriptDurationEstimate.estimate(cleanScript: store.readScripts(rootURL: root).clean)
                let voiceoverSec = proj.audioTracks.first(where: { $0.kind == .voiceover })
                    .map { Double($0.durationFrames) / Double(max(1, proj.composition.fps)) } ?? 0
                let suggestedScenes = voiceoverSec > 0
                    ? SceneCountSuggestion.suggestedCount(audioDurationSec: voiceoverSec, targetSceneSec: proj.composition.effectiveTargetSceneSeconds)
                    : 0
                var stateText = "duration=\(proj.composition.effectiveDuration.displayLabel) templateMode=\(proj.composition.effectiveTemplateMode.rawValue) templateName=\(proj.composition.templateName ?? "none") topic=\(proj.composition.effectiveScriptTopic ?? "none") flowState=\(proj.composition.effectiveFlowState.rawValue) scriptSource=\(proj.composition.effectiveScriptSource.rawValue) sfxEnabled=\(proj.composition.effectiveSfxEnabled) exportFormats=[\(proj.composition.effectiveExportFormats.map { $0.rawValue }.joined(separator: ","))] exportQuality=\(proj.composition.effectiveExportQuality.rawValue) targetSceneSec=\(proj.composition.effectiveTargetSceneSeconds) scriptWords=\(estimate.wordCount) scriptEstimateSec=\(Int(estimate.estimatedSeconds.rounded())) audioSec=\(String(format: "%.1f", voiceoverSec)) suggestedScenes=\(suggestedScenes) brandEndCardEnabled=\(proj.composition.effectiveBrandEndCardEnabled) captionsEnabled=\(proj.composition.effectiveCaptionsEnabled) canRender=\(proj.composition.effectiveFlowState.canRender) audioFolder=\(store.audioDirectory(rootURL: root).path) assets=[\(ProjectAssets.listAssets(rootURL: root).map { $0.name }.joined(separator: ","))] sample=[\(ProjectAssets.listSample(rootURL: root).map { $0.name }.joined(separator: ","))] logoPath=\(proj.composition.logoPath ?? "none") scenes=\(proj.scenes.count) totalFrames=\(proj.totalDurationFrames)\n" + sceneLines
                if args["full"]?.boolValue == true,
                   let data = try? JSONEncoder().encode(proj),
                   let jsonStr = String(data: data, encoding: .utf8) {
                    stateText += "\n" + jsonStr
                }
                return textResult(stateText)

            case "update_brand_props":
                guard let url = await resolveProjectURL(args) else {
                    return textResult("No active project", isError: true)
                }
                var proj = try store.load(from: url)
                if let v = args["brandName"]?.stringValue { proj.composition.brandName = v }
                if let v = args["websiteUrl"]?.stringValue { proj.composition.websiteUrl = v }
                if let v = args["ctaText"]?.stringValue { proj.composition.ctaText = v }
                if let v = args["headlineTag"]?.stringValue { proj.composition.headlineTag = v }
                if let v = args["logoPath"]?.stringValue { proj.composition.logoPath = v.isEmpty ? nil : v }
                if let v = args["brandEndCardEnabled"]?.boolValue { proj.composition.brandEndCardEnabled = v }
                if let v = args["captionsEnabled"]?.boolValue { proj.composition.captionsEnabled = v }
                if let rawQuality = args["exportQuality"]?.stringValue {
                    guard let parsed = ExportQuality.parse(rawQuality) else {
                        return textResult("Invalid exportQuality '\(rawQuality)'. Use 720p, 1080p or 4k.", isError: true)
                    }
                    proj.composition.exportQuality = parsed
                }
                if let rawFormats = args["exportFormats"]?.arrayValue {
                    var parsed: [ExportFormat] = []
                    for raw in rawFormats.compactMap({ $0.stringValue }) {
                        guard let f = ExportFormat.parse(raw) else {
                            return textResult("Invalid export format '\(raw)'. Use 16:9, 9:16, 1:1, 4:5.", isError: true)
                        }
                        parsed.append(f)
                    }
                    guard !parsed.isEmpty else {
                        return textResult("exportFormats must contain at least one of 16:9, 9:16, 1:1, 4:5.", isError: true)
                    }
                    proj.composition.exportFormats = ExportFormat.normalized(parsed)
                }
                if let v = args["width"]?.doubleValue { proj.composition.width = Int(v) }
                if let v = args["height"]?.doubleValue { proj.composition.height = Int(v) }
                if let v = args["fps"]?.doubleValue { proj.composition.fps = Int(v) }
                if let v = args["targetDurationSeconds"]?.doubleValue { proj.composition.targetDurationSeconds = max(5, Int(v)) }
                if let v = args["targetSceneSeconds"]?.doubleValue { proj.composition.targetSceneSeconds = min(max(v, 2), 20) }
                if args["durationMode"]?.stringValue != nil || args["durationToleranceSeconds"] != nil
                    || args["durationMinSeconds"] != nil || args["durationMaxSeconds"] != nil {
                    let cur = proj.composition.effectiveDuration
                    let mode = DurationMode(rawValue: args["durationMode"]?.stringValue ?? cur.mode.rawValue) ?? cur.mode
                    proj.composition.duration = DurationSpec(
                        mode: mode,
                        targetSeconds: proj.composition.targetDurationSeconds ?? cur.targetSeconds,
                        toleranceSeconds: args["durationToleranceSeconds"]?.doubleValue.map { max(0, Int($0)) } ?? cur.toleranceSeconds,
                        minSeconds: args["durationMinSeconds"]?.doubleValue.map { max(5, Int($0)) } ?? cur.minSeconds,
                        maxSeconds: args["durationMaxSeconds"]?.doubleValue.map { max(5, Int($0)) } ?? cur.maxSeconds)
                    proj.composition.targetDurationSeconds = proj.composition.duration?.planningSeconds
                }
                try store.save(proj, to: url)
                await notifyGUIReload()
                return textResult("Updated brand props for '\(proj.composition.brandName)' (\(proj.composition.width)x\(proj.composition.height)). Export formats: \(proj.composition.effectiveExportFormats.map { $0.rawValue }.joined(separator: ", ")). Brand end card: \(proj.composition.effectiveBrandEndCardEnabled ? "on" : "off").")

            case "add_scene":
                guard let url = await resolveProjectURL(args),
                      let typeRaw = args["sceneType"]?.stringValue, !typeRaw.isEmpty else {
                    return textResult("Invalid or missing sceneType", isError: true)
                }
                let sceneType = SceneType(rawValue: typeRaw)
                var proj = try store.load(from: url)
                let transType = TransitionType(rawValue: args["transitionType"]?.stringValue ?? "fade") ?? .fade
                let dur = args["durationFrames"]?.doubleValue.map { Int($0) } ?? sceneType.defaultDurationFrames
                let title = args["title"]?.stringValue ?? sceneType.displayName
                let clip = SceneClip(
                    type: sceneType,
                    title: title,
                    durationFrames: dur,
                    transitionIn: proj.scenes.isEmpty ? TransitionSpec(type: .none, durationFrames: 0) : TransitionSpec(type: transType, durationFrames: 18)
                )
                proj.scenes.append(clip)
                try store.save(proj, to: url)
                await notifyGUIReload()
                return textResult("Added scene '\(clip.title)' (id: \(clip.id)). Total frames: \(proj.totalDurationFrames).")

            case "update_scene":
                guard let url = await resolveProjectURL(args) else {
                    return textResult("No active project", isError: true)
                }
                var proj = try store.load(from: url)
                let idx: Int?
                if let idStr = args["sceneId"]?.stringValue {
                    idx = proj.scenes.firstIndex(where: { $0.id == idStr })
                } else if let i = args["sceneIndex"]?.doubleValue {
                    let intI = Int(i)
                    idx = (intI >= 0 && intI < proj.scenes.count) ? intI : nil
                } else {
                    idx = nil
                }
                guard let targetIdx = idx else {
                    return textResult("Scene not found (provide valid sceneId or sceneIndex)", isError: true)
                }
                if let t = args["title"]?.stringValue { proj.scenes[targetIdx].title = t }
                if let d = args["durationFrames"]?.doubleValue { proj.scenes[targetIdx].durationFrames = max(30, Int(d)) }
                if let th = args["theme"]?.stringValue, let theme = SceneTheme(rawValue: th) { proj.scenes[targetIdx].theme = theme }
                if let tr = args["transitionType"]?.stringValue, let trans = TransitionType(rawValue: tr) {
                    proj.scenes[targetIdx].transitionIn.type = trans
                }
                if let td = args["transitionDurationFrames"]?.doubleValue {
                    proj.scenes[targetIdx].transitionIn.durationFrames = max(0, Int(td))
                }
                try store.save(proj, to: url)
                await notifyGUIReload()
                return textResult("Updated scene #\(targetIdx) '\(proj.scenes[targetIdx].title)'. Total frames: \(proj.totalDurationFrames).")

            case "reorder_scenes":
                guard let url = await resolveProjectURL(args),
                      let fromD = args["fromIndex"]?.doubleValue,
                      let toD = args["toIndex"]?.doubleValue else {
                    return textResult("Missing fromIndex or toIndex", isError: true)
                }
                var proj = try store.load(from: url)
                let fromIdx = Int(fromD)
                let toIdx = Int(toD)
                guard fromIdx >= 0 && fromIdx < proj.scenes.count && toIdx >= 0 && toIdx < proj.scenes.count else {
                    return textResult("Index out of range", isError: true)
                }
                let item = proj.scenes.remove(at: fromIdx)
                proj.scenes.insert(item, at: toIdx)
                if !proj.scenes.isEmpty {
                    proj.scenes[0].transitionIn = TransitionSpec(type: .none, durationFrames: 0)
                }
                try store.save(proj, to: url)
                await notifyGUIReload()
                return textResult("Moved scene from \(fromIdx) to \(toIdx).")

            case "delete_scene":
                guard let url = await resolveProjectURL(args),
                      let idxD = args["sceneIndex"]?.doubleValue else {
                    return textResult("Missing sceneIndex", isError: true)
                }
                var proj = try store.load(from: url)
                let idx = Int(idxD)
                guard idx >= 0 && idx < proj.scenes.count else {
                    return textResult("Cannot delete scene (index out of range)", isError: true)
                }
                let removed = proj.scenes.remove(at: idx)
                try store.save(proj, to: url)
                await notifyGUIReload()
                return textResult("Deleted scene '\(removed.title)'.")

            case "import_audio":
                guard let url = await resolveProjectURL(args),
                      let audioPath = args["audioFilePath"]?.stringValue else {
                    return textResult("Missing audioFilePath", isError: true)
                }
                var proj = try store.load(from: url)
                let srcURL = URL(fileURLWithPath: audioPath)
                let publicDir = url.appendingPathComponent("public")
                try FileManager.default.createDirectory(at: publicDir, withIntermediateDirectories: true)
                let destURL = publicDir.appendingPathComponent(srcURL.lastPathComponent)
                if srcURL != destURL {
                    try? FileManager.default.removeItem(at: destURL)
                    try FileManager.default.copyItem(at: srcURL, to: destURL)
                }
                let analysis = try analyzer.analyze(url: destURL)
                let frames = Int(round(analysis.durationSeconds * Double(proj.composition.fps)))
                let startFrame = args["startFrame"]?.doubleValue.map { max(0, Int($0)) } ?? 0
                let volume = args["volume"]?.doubleValue ?? 1.0
                let replace = args["replace"]?.boolValue ?? false
                let clip = AudioClip(
                    name: srcURL.lastPathComponent,
                    filePath: srcURL.lastPathComponent,
                    startFrame: startFrame,
                    durationFrames: frames,
                    volume: min(1.0, max(0.0, volume)),
                    detectedPausesSec: analysis.pauseTimestampsSec
                )
                if replace {
                    proj.audioTracks = [clip]
                } else {
                    proj.audioTracks.append(clip)
                }
                try store.save(proj, to: url)
                await notifyGUIReload()
                return textResult("Added audio layer '\(clip.name)' (layer #\(proj.audioTracks.count), \(String(format: "%.2f", analysis.durationSeconds))s, \(analysis.pauseTimestampsSec.count) pauses).")

            case "sync_scenes_to_audio":
                guard let url = await resolveProjectURL(args) else {
                    return textResult("No active project", isError: true)
                }
                var proj = try store.load(from: url)
                guard let audio = proj.audioTracks.first else {
                    return textResult("No audio track found in project", isError: true)
                }
                let fps = proj.composition.fps
                proj.scenes = SceneRetiming.retime(
                    scenes: proj.scenes,
                    pauseTimestampsSec: audio.detectedPausesSec,
                    audioDurationSec: Double(audio.durationFrames) / Double(max(1, fps)),
                    fps: fps
                )
                proj.composition.flowState = .audioSynced
                try store.save(proj, to: url)
                await notifyGUIReload()
                return textResult("Synced \(proj.scenes.count) scenes to audio pauses. Total frames: \(proj.totalDurationFrames).")


            case "set_script":
                guard let url = await resolveProjectURL(args),
                      let script = args["script"]?.stringValue else {
                    return textResult("Missing script text", isError: true)
                }
                let root = store.resolveDirectories(from: url).rootURL
                // version=final: exact ElevenLabs text actually spoken;
                // tags stripped -> clean script regenerated (v2.5.0).
                if (args["version"]?.stringValue ?? "plain").lowercased() == "final" {
                    let result = try store.applyFinalScript(finalText: script, rootURL: root)
                    await notifyGUIReload()
                    let estimate = result.estimate.label(targetSeconds: nil)
                    return textResult(!result.wordsChanged
                        ? "Final script applied — only expression tags changed, words identical, alignment unaffected. \(estimate)"
                        : result.needsResync
                            ? "Final script applied — spoken words changed, clean script regenerated, storyboard marked for re-binding. Re-sync (check_audio) to re-align. \(estimate)"
                            : "Final script applied — spoken words changed, clean script regenerated; storyboard binds after audio sync. \(estimate)")
                }
                // version=visual saves the storyboard as-is (agent visuals).
                if ["visual", "storyboard"].contains((args["version"]?.stringValue ?? "plain").lowercased()) {
                    try store.saveVisualScript(script, rootURL: root)
                    await notifyGUIReload()
                    return textResult("Visual storyboard saved to scripts/visual-script-storyboard.txt (preserved on plain-script edits once it has real visuals; bound to sentence times after alignment).")
                }
                // version=expression saves hand-tuned ElevenLabs [tags] as-is.
                if (args["version"]?.stringValue ?? "plain").lowercased() == "expression" {
                    try store.saveExpressionScript(script, rootURL: root)
                    await notifyGUIReload()
                    return textResult("ElevenLabs expression script saved to scripts/voiceover-script-expression-elevenlabs.txt (kept as-is on future plain-script edits).")
                }
                let result = try store.saveEditedScriptDetailed(cleanScript: script, rootURL: root)
                await notifyGUIReload()
                let preserved = (result.expressionPreserved || result.storyboardPreserved)
                    ? " NOTE: hand-edited expression/storyboard versions were preserved, not regenerated."
                    : " Timestamped, ElevenLabs expression + storyboard draft regenerated."
                let estimateNote = " " + ScriptDurationEstimate.estimate(cleanScript: script)
                    .label(targetSeconds: (try? store.load(from: url))?.composition.effectiveDuration.planningSeconds)
                return textResult(result.needsResync
                    ? "Script saved.\(preserved) WARNING: script changed after audio sync — state is waitingForAudio, re-sync with check_audio/wait_for_audio before rendering.\(estimateNote)"
                    : "Script saved to scripts/.\(preserved) State: waitingForAudio. Drop voiceover audio in \(store.audioDirectory(rootURL: root).path).\(estimateNote)")

            case "get_script":
                guard let url = await resolveProjectURL(args) else {
                    return textResult("No active project", isError: true)
                }
                let root = store.resolveDirectories(from: url).rootURL
                let scripts = store.readScripts(rootURL: root)
                switch (args["version"]?.stringValue ?? "all").lowercased() {
                case "plain", "clean": return textResult(scripts.clean)
                case "timestamped", "timed": return textResult(scripts.timed)
                case "expression", "elevenlabs": return textResult(scripts.expression)
                case "visual", "storyboard": return textResult(scripts.visual)
                default:
                    return textResult("=== PLAIN ===\n\(scripts.clean)\n=== TIMESTAMPED ===\n\(scripts.timed)\n=== EXPRESSION (ElevenLabs, [tags], no timestamps) ===\n\(scripts.expression)\n=== VISUAL STORYBOARD ===\n\(scripts.visual)")
                }

            case "check_audio":
                guard let url = await resolveProjectURL(args) else {
                    return textResult("No active project", isError: true)
                }
                let root = store.resolveDirectories(from: url).rootURL
                guard let voiceover = store.findVoiceoverInAudioFolder(rootURL: root) else {
                    let proj = try store.load(from: url)
                    return textResult("No audio yet in \(store.audioDirectory(rootURL: root).path). Mode: \(proj.composition.effectiveTemplateMode.rawValue)\(proj.composition.templateName.map { " (\($0))" } ?? ""). State: \(proj.composition.effectiveFlowState.rawValue). Drop voiceover.mp3/.wav there.")
                }
                let synced = try store.syncProjectToVoiceover(rootURL: root, voiceoverURL: voiceover)
                let note = await attemptAlignment(root: root, voiceover: voiceover)
                await notifyGUIReload()
                return textResult("Audio found (\(voiceover.lastPathComponent)) and synced: \(synced.scenes.count) scenes, \(synced.audioTracks.filter { $0.kind == .sfx }.count) SFX cues. State: audioSynced. Rendering unlocked. \(note)")

            case "wait_for_audio":
                guard let url = await resolveProjectURL(args) else {
                    return textResult("No active project", isError: true)
                }
                let root = store.resolveDirectories(from: url).rootURL
                let timeout = min(3600, max(1, args["timeoutSeconds"]?.doubleValue ?? 600))
                let deadline = Date().addingTimeInterval(timeout)
                while Date() < deadline {
                    if let voiceover = store.findVoiceoverInAudioFolder(rootURL: root) {
                        // Wait for the copy to settle (size stable) before analyzing.
                        let size1 = (try? FileManager.default.attributesOfItem(atPath: voiceover.path)[.size] as? Int) ?? 0
                        try await Task.sleep(nanoseconds: 1_000_000_000)
                        let size2 = (try? FileManager.default.attributesOfItem(atPath: voiceover.path)[.size] as? Int) ?? 0
                        if size1 == size2, size2 > 0 {
                            let synced = try store.syncProjectToVoiceover(rootURL: root, voiceoverURL: voiceover)
                            let note = await attemptAlignment(root: root, voiceover: voiceover)
                            await notifyGUIReload()
                            return textResult("Audio arrived (\(voiceover.lastPathComponent)) and synced: \(synced.scenes.count) scenes retimed. State: audioSynced. \(note)")
                        }
                    }
                    try await Task.sleep(nanoseconds: 2_000_000_000)
                }
                return textResult("Timed out after \(Int(timeout))s waiting for audio in \(store.audioDirectory(rootURL: root).path). State unchanged.", isError: true)

            case "align_audio":
                guard let url = await resolveProjectURL(args) else {
                    return textResult("No active project", isError: true)
                }
                let root = store.resolveDirectories(from: url).rootURL
                let voiceover: URL
                if let path = args["audioFilePath"]?.stringValue {
                    voiceover = URL(fileURLWithPath: path)
                } else if let found = store.findVoiceoverInAudioFolder(rootURL: root) {
                    voiceover = found
                } else {
                    return textResult("No voiceover in \(store.audioDirectory(rootURL: root).path) — drop audio there first.", isError: true)
                }
                _ = try store.syncProjectToVoiceover(rootURL: root, voiceoverURL: voiceover)
                let note = await attemptAlignment(root: root, voiceover: voiceover)
                await notifyGUIReload()
                return textResult(note)

            case "get_alignment":
                guard let url = await resolveProjectURL(args) else {
                    return textResult("No active project", isError: true)
                }
                let root = store.resolveDirectories(from: url).rootURL
                guard let alignment = store.readAlignment(rootURL: root) else {
                    return textResult("No alignment.json yet — sync audio first, then align_audio. First run downloads the Whisper small model (~460 MB) once.", isError: true)
                }
                // Sentences only by default (v2.2.0); word timings on demand.
                switch (args["level"]?.stringValue ?? "sentences").lowercased() {
                case "words":
                    guard let idx = args["sentenceIndex"]?.doubleValue.map({ Int($0) }),
                          let text = alignment.compactWordsText(sentenceIndex: idx) else {
                        return textResult("level=words needs a valid sentenceIndex (0..<\(alignment.sentences.count)). Fetch words one sentence at a time.", isError: true)
                    }
                    return textResult(text)
                case "full":
                    guard let data = try? Data(contentsOf: store.alignmentURL(rootURL: root)),
                          let text = String(data: data, encoding: .utf8) else {
                        return textResult("alignment.json unreadable.", isError: true)
                    }
                    return textResult(text)
                default:
                    return textResult("sentences=\(alignment.sentences.count) matchQuality=\(alignment.matchQuality.map { String(format: "%.2f", $0) } ?? "unknown") duration=\(String(format: "%.2f", alignment.durationSeconds))s (word times: level=words, sentenceIndex=N)\n" + alignment.summary.compactText)
                }

            case "list_assets", "list_sample":
                guard let url = await resolveProjectURL(args) else {
                    return textResult("No active project", isError: true)
                }
                let root = store.resolveDirectories(from: url).rootURL
                let isAssets = name == "list_assets"
                let files = isAssets ? ProjectAssets.listAssets(rootURL: root) : ProjectAssets.listSample(rootURL: root)
                let folder = isAssets ? store.assetsDirectory(rootURL: root).path : store.sampleDirectory(rootURL: root).path
                if files.isEmpty {
                    return textResult("\(isAssets ? "assets" : "sample")/ is empty. Folder: \(folder)" + (isAssets ? " Drop logo.svg/logo.png, images or clips there; logo replaces the sample logo." : " Drop a reference video there (style only, never ship its branding)."))
                }
                let lines = files.map { "- \($0.name) (\($0.kind.rawValue))" + (isAssets ? " staticFile(\"\($0.staticPath)\")" : "") }.joined(separator: "\n")
                let logoNote = isAssets ? (ProjectAssets.detectLogo(rootURL: root).map { "\nLogo: \($0.staticPath) (composition.logoPath)" } ?? "\nNo logo.* in assets/ yet.") : ""
                let profileNote = isAssets ? "" : (FileManager.default.fileExists(atPath: root.appendingPathComponent("sample/style-profile.md").path)
                    ? "\nStyle profile: sample/style-profile.md EXISTS — read and follow it; reuse it if the sample file name/size recorded in it still matches, do not re-analyse."
                    : "\nStyle profile: sample/style-profile.md MISSING — analyse the sample frame-by-frame and write the detailed profile FIRST (see AGENTS.md Sample Style Profile section).")
                return textResult("\(isAssets ? "assets" : "sample")/ (\(folder)):\n" + lines + logoNote + profileNote)

            case "get_selected_area":
                if let resp = await ipc.send(IPCCommand(action: "get_selection")),
                   resp.ok,
                   let selVal = resp.data?["selection"] {
                    let data = try JSONEncoder().encode(selVal)
                    return textResult(String(data: data, encoding: .utf8) ?? "{}")
                }
                if let url = await resolveProjectURL(args),
                   let sel = store.loadSelection(from: url) {
                    let data = try JSONEncoder().encode(sel)
                    return textResult(String(data: data, encoding: .utf8) ?? "{}")
                }
                return textResult("No area currently selected on canvas. Use Select Area mode (or Shift+Drag) in RemotionEditor.app.", isError: false)

            case "update_scene_params":
                guard let url = await resolveProjectURL(args) else {
                    return textResult("No active project", isError: true)
                }
                var proj = try store.load(from: url)
                let idx: Int?
                if let idStr = args["sceneId"]?.stringValue {
                    idx = proj.scenes.firstIndex(where: { $0.id == idStr })
                } else if let i = args["sceneIndex"]?.doubleValue {
                    let intI = Int(i)
                    idx = (intI >= 0 && intI < proj.scenes.count) ? intI : nil
                } else {
                    idx = nil
                }
                guard let targetIdx = idx, case .object(let newParams) = args["params"] else {
                    return textResult("Missing valid sceneId/sceneIndex or params object", isError: true)
                }
                for (k, v) in newParams {
                    proj.scenes[targetIdx].params[k] = v
                }
                try store.save(proj, to: url)
                await notifyGUIReload()
                return textResult("Updated params on scene #\(targetIdx) ('\(proj.scenes[targetIdx].title)').")

            case "update_element_offset":
                guard let url = await resolveProjectURL(args),
                      let elementId = args["elementId"]?.stringValue,
                      let x = args["x"]?.doubleValue,
                      let y = args["y"]?.doubleValue else {
                    return textResult("Missing elementId, x, or y", isError: true)
                }
                var proj = try store.load(from: url)
                let idx: Int?
                if let idStr = args["sceneId"]?.stringValue {
                    idx = proj.scenes.firstIndex(where: { $0.id == idStr })
                } else if let i = args["sceneIndex"]?.doubleValue {
                    let intI = Int(i)
                    idx = (intI >= 0 && intI < proj.scenes.count) ? intI : nil
                } else {
                    idx = nil
                }
                guard let targetIdx = idx else {
                    return textResult("Scene not found", isError: true)
                }
                var map = proj.scenes[targetIdx].offsets ?? [:]
                map[elementId] = ElementOffset(x: x, y: y)
                proj.scenes[targetIdx].offsets = map
                try store.save(proj, to: url)
                await notifyGUIReload()
                return textResult("Moved '\(elementId)' in scene #\(targetIdx) to (\(Int(x)), \(Int(y))).")

            case "save_as_template":
                guard let url = await resolveProjectURL(args) else {
                    return textResult("No active project", isError: true)
                }
                let proj = try store.load(from: url)
                let templateName = args["templateName"]?.stringValue ?? proj.projectName
                let templatesRoot = AppPaths.templatesRootURL
                let savedURL = try store.saveAsTemplate(from: url, templatesRoot: templatesRoot, templateName: templateName)
                return textResult("Saved project as reusable template '\(savedURL.lastPathComponent)' at \(savedURL.path).")

            case "rebuild_preview":
                guard let url = await resolveProjectURL(args) else {
                    return textResult("No active project", isError: true)
                }
                let result = store.rebuildPlayerBundle(codesURL: url, force: true)
                _ = await ipc.send(IPCCommand(action: "reload_from_disk"))
                if result.rebuilt {
                    return textResult("Rebuilt public/player.js and refreshed Remotion Studio preview.")
                }
                return textResult("Preview rebuild failed: \(result.errorMessage ?? "unknown esbuild error")", isError: true)

            case "seek_preview":
                guard let frame = args["frame"]?.doubleValue else {
                    return textResult("Missing frame", isError: true)
                }
                if let resp = await ipc.send(IPCCommand(action: "seek", payload: ["frame": .number(frame)])) {
                    return textResult(resp.message)
                }
                return textResult("RemotionEditorApp GUI is not running (seek skipped).")

            case "render_video":
                guard let url = await resolveProjectURL(args),
                      let outPath = args["outputPath"]?.stringValue else {
                    return textResult("Missing outputPath", isError: true)
                }
                var proj = try store.load(from: url)
                guard proj.composition.effectiveFlowState.canRender else {
                    let root = store.resolveDirectories(from: url).rootURL
                    return textResult("Render refused: state is \(proj.composition.effectiveFlowState.rawValue). Audio is the master clock — finish the script, drop voiceover audio in \(store.audioDirectory(rootURL: root).path), and sync (check_audio) before rendering.", isError: true)
                }
                // formats param: ["16:9","9:16","1:1","4:5"] renders each
                // sequentially to <outputPath base>-16x9.mp4 etc. Omitted =
                // project export formats; single format keeps outputPath as-is
                // only when it already carries that format suffix.
                var formats: [ExportFormat] = []
                if let rawFormats = args["formats"]?.arrayValue ?? args["exportFormats"]?.arrayValue {
                    for raw in rawFormats.compactMap({ $0.stringValue }) {
                        guard let f = ExportFormat.parse(raw) else {
                            return textResult("Invalid format '\(raw)'. Use 16:9, 9:16, 1:1, 4:5.", isError: true)
                        }
                        formats.append(f)
                    }
                    guard !formats.isEmpty else {
                        return textResult("formats must contain at least one of 16:9, 9:16, 1:1, 4:5.", isError: true)
                    }
                    formats = ExportFormat.normalized(formats)
                } else {
                    formats = proj.composition.effectiveExportFormats
                }
                if let v = args["brandEndCardEnabled"]?.boolValue {
                    proj.composition.brandEndCardEnabled = v
                }
                let quality: ExportQuality
                if let rawQuality = args["quality"]?.stringValue ?? args["exportQuality"]?.stringValue {
                    guard let parsed = ExportQuality.parse(rawQuality) else {
                        return textResult("Invalid quality '\(rawQuality)'. Use 720p, 1080p or 4k.", isError: true)
                    }
                    quality = parsed
                } else {
                    quality = proj.composition.effectiveExportQuality
                }
                proj.composition.exportFormats = formats
                proj.composition.exportQuality = quality
                proj.composition.flowState = .rendering
                try store.save(proj, to: url)
                let codec = args["codec"]?.stringValue ?? "h264"
                let outURL = URL(fileURLWithPath: outPath)
                let baseName = outURL.deletingPathExtension().lastPathComponent
                var renderedPaths: [String] = []
                do {
                    for format in formats {
                        let target = formats.count == 1 && baseName.hasSuffix("-\(format.fileSuffix)")
                            && quality == .p1080
                            ? outURL
                            : outURL.deletingLastPathComponent().appendingPathComponent(
                                RemotionProject.outputFileName(base: baseName, format: format, quality: quality))
                        let rendered = try await renderManager.render(
                            projectDirectory: url,
                            compositionId: proj.composition.id,
                            outputURL: target,
                            codec: codec,
                            propsData: try proj.renderPropsData(format: format, quality: quality),
                            width: format.width(quality: quality),
                            height: format.height(quality: quality),
                            totalFrames: proj.totalDurationFrames,
                            onProgress: { _ in }
                        )
                        renderedPaths.append(rendered.path)
                    }
                } catch {
                    proj.composition.flowState = .audioSynced
                    try? store.save(proj, to: url)
                    throw error
                }
                proj.composition.flowState = .done
                try? store.save(proj, to: url)
                await notifyGUIReload()
                return textResult("Rendered \(renderedPaths.count) format(s) at \(quality.displayName) successfully: \(renderedPaths.joined(separator: ", ")) (\(proj.totalDurationFrames) frames each, brand end card \(proj.composition.effectiveBrandEndCardEnabled ? "on" : "off")). State: done.")

            default:
                return textResult("Unknown tool: \(name)", isError: true)
            }
        } catch {
            return textResult("Error: \(error.localizedDescription)", isError: true)
        }
    }

    /// Whisper word+sentence alignment after a sync. Never throws:
    /// failure keeps pause sync and the note says so (honest fallback).
    private func attemptAlignment(root: URL, voiceover: URL) async -> String {
        let script = store.readScripts(rootURL: root).clean
        do {
            let alignment = try await WhisperEngine().align(
                audioURL: voiceover, cleanScript: script) { _ in }
            let project = try store.applyAlignment(alignment, rootURL: root)
            let plan = SceneCountSuggestion.note(
                audioDurationSec: alignment.durationSeconds,
                targetSceneSec: project.composition.effectiveTargetSceneSeconds,
                existingScenes: project.scenes.count)
            let qualityNote = alignment.matchQualityWarning.map { " WARNING: " + $0 } ?? ""
            return "Whisper aligned \(alignment.sentences.count) sentences (word + sentence times in alignment.json); \(project.scenes.count) scenes bound to sentence boundaries. Storyboard bound to sentence times (get_script version=visual). \(plan) Audio is the truth — never cut/shorten it; build scenes from the FINAL storyboard, sub-visual for any scene over ~10s.\(qualityNote)"
        } catch {
            let message = (error as? LocalizedError)?.errorDescription
                ?? error.localizedDescription
            return "Alignment note: \(message)"
        }
    }

    private func toolDefinitions() -> JSONValue {
        func tool(_ name: String, _ desc: String, _ props: [String: JSONValue], _ required: [String] = []) -> JSONValue {
            .object([
                "name": .string(name),
                "description": .string(desc),
                "inputSchema": .object([
                    "type": .string("object"),
                    "properties": .object(props),
                    "required": .array(required.map { .string($0) })
                ])
            ])
        }

        return .array([
            tool("list_scene_types", "List all available built-in Remotion scene types.", [:]),
            tool("create_project_from_template", "Create structured Remotion workspace (codes/, outputs/, sample/ style, assets/ files to use, scripts/, audio/, AGENTS.md). mode=fromSample: no template, build from sample style. Default blank.", [
                "projectName": .object(["type": .string("string")]),
                "destinationPath": .object(["type": .string("string")]),
                "mode": .object(["type": .string("string"), "description": .string("template (default, use templateKind) or fromSample (NO template: AI analyses sample/ video and builds scenes from scratch in that style)")]),
                "templateMode": .object(["type": .string("string"), "description": .string("Alias of mode")]),
                "templateKind": .object(["type": .string("string"), "description": .string("blank or seo_promo; only in template mode, optional")]),
                "samplePath": .object(["type": .string("string"), "description": .string("Optional path to sample video file, copied into sample/ at creation (fromSample mode)")]),
                "aspectPreset": .object(["type": .string("string"), "description": .string("9:16_720p | 9:16_1080p | 16:9_1080p | 1:1_1080p | 4:5_1080p | 9:16_4k (2160x3840) | 16:9_4k (3840x2160) | 1:1_4k (2160x2160) | 4:5_4k (2160x2700). Default 9:16_720p")]),
                "exportQuality": .object(["type": .string("string"), "description": .string("720p | 1080p | 4k. Omitted = follows aspectPreset (4K preset exports 4K)")]),
                "width": .object(["type": .string("number")]),
                "height": .object(["type": .string("number")]),
                "fps": .object(["type": .string("number")]),
                "targetDurationSeconds": .object(["type": .string("number"), "description": .string("Planning target seconds (flexible, not exact; audio decides final length)")]),
                "targetSceneSeconds": .object(["type": .string("number"), "description": .string("Target seconds per scene for audio-derived scene count (default 6, approximate)")]),
                "durationMode": .object(["type": .string("string"), "description": .string("flexible (default) | range | noFixed; never cut content for seconds")]),
                "durationToleranceSeconds": .object(["type": .string("number"), "description": .string("Plus/minus seconds for flexible mode, e.g. 30 or 40")]),
                "durationMinSeconds": .object(["type": .string("number")]),
                "durationMaxSeconds": .object(["type": .string("number")]),
                "brandName": .object(["type": .string("string")]),
                "websiteUrl": .object(["type": .string("string")]),
                "ctaText": .object(["type": .string("string")]),
                "autoWriteScript": .object(["type": .string("boolean")]),
                "topic": .object(["type": .string("string"), "description": .string("REQUIRED when scriptSource=ai: what the generated script is about")]),
                "scriptTopic": .object(["type": .string("string"), "description": .string("Alias of topic")]),
                "scriptNotes": .object(["type": .string("string"), "description": .string("Optional angle/notes for the generated script")]),
                "scriptSource": .object(["type": .string("string"), "description": .string("user = user provides script, ai = generate with timestamps")]),
                "sfxEnabled": .object(["type": .string("boolean")]),
                "exportFormats": .object(["type": .string("array"), "description": .string("Any of 16:9, 9:16, 1:1, 4:5; scenes responsive. Size comes from exportQuality")]),
                "brandEndCardEnabled": .object(["type": .string("boolean"), "description": .string("Brand/logo/CTA end card at the end (default true). False = no end card, ends on last content scene")]),
                "captionsEnabled": .object(["type": .string("boolean"), "description": .string("Running bottom captions/subtitles (default true). False = no caption overlays")]),
                "userScript": .object(["type": .string("string")]),
                "languages": .object(["type": .string("array")])
            ], ["projectName", "destinationPath"]),
            tool("open_project", "Open an existing Remotion project directory.", [
                "projectPath": .object(["type": .string("string")])
            ], ["projectPath"]),
            tool("get_project_state", "Project summary: flow state, canRender, scene list. full=true appends whole project JSON (token-heavy, avoid).", [
                "projectPath": .object(["type": .string("string")]),
                "full": .object(["type": .string("boolean"), "description": .string("Append full JSON; default false")])
            ]),
            tool("update_brand_props", "Update global brand name, website URL, CTA text, headline, or video dimensions.", [
                "projectPath": .object(["type": .string("string")]),
                "brandName": .object(["type": .string("string")]),
                "websiteUrl": .object(["type": .string("string")]),
                "ctaText": .object(["type": .string("string")]),
                "headlineTag": .object(["type": .string("string")]),
                "width": .object(["type": .string("number")]),
                "height": .object(["type": .string("number")]),
                "fps": .object(["type": .string("number")]),
                "targetDurationSeconds": .object(["type": .string("number")]),
                "durationMode": .object(["type": .string("string"), "description": .string("flexible, range or noFixed")]),
                "durationToleranceSeconds": .object(["type": .string("number")]),
                "durationMinSeconds": .object(["type": .string("number")]),
                "durationMaxSeconds": .object(["type": .string("number")]),
                "exportFormats": .object(["type": .string("array"), "description": .string("Any of 16:9, 9:16, 1:1, 4:5")]),
                "exportQuality": .object(["type": .string("string"), "description": .string("720p | 1080p | 4k")]),
                "targetSceneSeconds": .object(["type": .string("number"), "description": .string("Target seconds per scene (default 6)")]),
                "brandEndCardEnabled": .object(["type": .string("boolean"), "description": .string("Brand end card on/off")]),
                "captionsEnabled": .object(["type": .string("boolean"), "description": .string("Running bottom captions on/off (default on)")])
            ]),
            tool("add_scene", "Append a new scene clip to the timeline.", [
                "projectPath": .object(["type": .string("string")]),
                "sceneType": .object(["type": .string("string")]),
                "title": .object(["type": .string("string")]),
                "durationFrames": .object(["type": .string("number")]),
                "transitionType": .object(["type": .string("string")])
            ], ["sceneType"]),
            tool("update_scene", "Update an existing scene clip's title, duration, theme, or transition.", [
                "projectPath": .object(["type": .string("string")]),
                "sceneId": .object(["type": .string("string")]),
                "sceneIndex": .object(["type": .string("number")]),
                "title": .object(["type": .string("string")]),
                "durationFrames": .object(["type": .string("number")]),
                "theme": .object(["type": .string("string")]),
                "transitionType": .object(["type": .string("string")]),
                "transitionDurationFrames": .object(["type": .string("number")])
            ]),
            tool("reorder_scenes", "Move a scene clip from one index to another.", [
                "projectPath": .object(["type": .string("string")]),
                "fromIndex": .object(["type": .string("number")]),
                "toIndex": .object(["type": .string("number")])
            ], ["fromIndex", "toIndex"]),
            tool("delete_scene", "Delete a scene clip by index.", [
                "projectPath": .object(["type": .string("string")]),
                "sceneIndex": .object(["type": .string("number")])
            ], ["sceneIndex"]),
            tool("import_audio", "Import a .wav or .mp3 voiceover into the project and detect speech pauses.", [
                "projectPath": .object(["type": .string("string")]),
                "audioFilePath": .object(["type": .string("string")])
            ], ["audioFilePath"]),
            tool("sync_scenes_to_audio", "Automatically align scene durations to detected voiceover pauses.", [
                "projectPath": .object(["type": .string("string")])
            ]),
            tool("set_script", "Save plain script; timestamped + expression + storyboard-draft versions regenerate (hand-edited expression/storyboard preserved). version=expression saves [tags] as-is; version=visual saves the storyboard as-is; version=final = exact ElevenLabs text actually spoken (tags stripped, clean regenerated; tag-only edits do not affect alignment). Returns spoken-duration estimate (info only). Edit after sync -> waitingForAudio.", [
                "projectPath": .object(["type": .string("string")]),
                "script": .object(["type": .string("string")]),
                "version": .object(["type": .string("string"), "enum": .array([.string("plain"), .string("expression"), .string("visual"), .string("final")])])
            ], ["script"]),
            tool("get_script", "Read scripts from scripts/: version=plain|timestamped|expression|visual|all (default all). Expression = plain text + ElevenLabs [tags], no timestamps. Visual = storyboard (draft before audio, FINAL bound to sentence times after alignment).", [
                "projectPath": .object(["type": .string("string")]),
                "version": .object(["type": .string("string"), "enum": .array([.string("plain"), .string("timestamped"), .string("expression"), .string("visual"), .string("all")])])
            ]),
            tool("check_audio", "Check audio/ folder for dropped voiceover; if present, sync, Whisper-align word+sentence (alignment.json), retime scenes to sentence boundaries, place SFX, state=audioSynced.", [
                "projectPath": .object(["type": .string("string")])
            ]),
            tool("wait_for_audio", "Block until voiceover audio appears in audio/ (timeoutSeconds, default 600), then sync scenes to it.", [
                "projectPath": .object(["type": .string("string")]),
                "timeoutSeconds": .object(["type": .string("number")])
            ]),
            tool("align_audio", "Whisper-align voiceover to script (sentence + word times, script is truth), retime scenes to sentence boundaries. First run downloads Whisper small (~460 MB) once. Pause-sync fallback with note if unavailable.", [
                "projectPath": .object(["type": .string("string")]),
                "audioFilePath": .object(["type": .string("string"), "description": .string("Optional; defaults to newest file in audio/")])
            ]),
            tool("get_alignment", "Voice alignment. Default sentences only (cheap): [i] start-end text. level=words + sentenceIndex=N for one sentence's word times. level=full = raw alignment.json (avoid).", [
                "projectPath": .object(["type": .string("string")]),
                "level": .object(["type": .string("string"), "enum": .array([.string("sentences"), .string("words"), .string("full")])]),
                "sentenceIndex": .object(["type": .string("number"), "description": .string("Required for level=words")])
            ]),
            tool("list_assets", "List assets/ files to USE in the video (logo/images/clips) with staticFile paths; assets/logo.* replaces the sample logo.", [
                "projectPath": .object(["type": .string("string")])
            ]),
            tool("list_sample", "List sample/ reference files + style-profile status (style comes from the sample video: write/reuse detailed sample/style-profile.md first, follow it for script/visual/scenes; never ship sample branding/logo, use assets/ branding instead).", [
                "projectPath": .object(["type": .string("string")])
            ]),
            tool("get_selected_area", "Get the exact region, frame, source file, and elements currently selected by the user's mouse on the video canvas.", [
                "projectPath": .object(["type": .string("string")])
            ]),
            tool("update_scene_params", "Update text or content parameters inside a scene clip.", [
                "projectPath": .object(["type": .string("string")]),
                "sceneId": .object(["type": .string("string")]),
                "sceneIndex": .object(["type": .string("number")]),
                "params": .object(["type": .string("object")])
            ], ["params"]),
            tool("update_element_offset", "Move a draggable element inside a scene to (x, y) offset coordinates.", [
                "projectPath": .object(["type": .string("string")]),
                "sceneId": .object(["type": .string("string")]),
                "sceneIndex": .object(["type": .string("number")]),
                "elementId": .object(["type": .string("string")]),
                "x": .object(["type": .string("number")]),
                "y": .object(["type": .string("number")])
            ], ["elementId", "x", "y"]),
            tool("save_as_template", "Save the current project as a reusable video template for future projects.", [
                "projectPath": .object(["type": .string("string")]),
                "templateName": .object(["type": .string("string")])
            ]),
            tool("rebuild_preview", "Rebuild codes/public/player.js from codes/src/ and refresh Remotion Studio preview so timeline colors match rendered MP4.", [
                "projectPath": .object(["type": .string("string")])
            ]),
            tool("seek_preview", "Seek the live Mac app preview playhead to a specific frame.", [
                "frame": .object(["type": .string("number")])
            ], ["frame"]),
            tool("render_video", "Render to MP4, multi-format: formats renders each sequentially to <outputPath base>-16x9.mp4 / -9x16.mp4 / -1x1.mp4 / -4x5.mp4 with per-format width/height props. quality 720p/1080p/4k scales every format (4K = double size, files get -4k suffix; omitted = project export quality). Refused unless state is audioSynced/done (audio-first flow).", [
                "projectPath": .object(["type": .string("string")]),
                "outputPath": .object(["type": .string("string"), "description": .string("Base output path; per-format suffix is added")]),
                "codec": .object(["type": .string("string")]),
                "formats": .object(["type": .string("array"), "description": .string("Any of 16:9, 9:16, 1:1, 4:5. Omitted = project export formats")]),
                "quality": .object(["type": .string("string"), "description": .string("720p | 1080p | 4k. Omitted = project export quality")]),
                "brandEndCardEnabled": .object(["type": .string("boolean"), "description": .string("Override brand end card for this render")])
            ], ["outputPath"])
        ])
    }
}

// MARK: - Stdio Entrypoint

@main
struct RemotionEditorMCPMain {
    static func main() async {
        let handler = MCPHandler()
        let stdin = FileHandle.standardInput
        let stdout = FileHandle.standardOutput
        var buffer = Data()

        while true {
            let chunk = stdin.availableData
            if chunk.isEmpty { break }
            buffer.append(chunk)

            while let newlineRange = buffer.range(of: Data([0x0A])) {
                let lineData = buffer.subdata(in: 0..<newlineRange.lowerBound)
                buffer.removeSubrange(0..<newlineRange.upperBound)

                guard !lineData.isEmpty,
                      let req = try? JSONDecoder().decode(RPCRequest.self, from: lineData) else {
                    continue
                }

                if let resp = await handler.handle(req),
                   var outData = try? JSONEncoder().encode(resp) {
                    outData.append(0x0A)
                    stdout.write(outData)
                }
            }
        }
    }
}
