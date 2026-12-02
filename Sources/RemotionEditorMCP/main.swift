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
    private let defaultTemplate = URL(fileURLWithPath: "/Users/mdreal/DND/Video/remotion-editor/Templates/SaasPromoTemplate")
    private let blankTemplate = URL(fileURLWithPath: "/Users/mdreal/DND/Video/remotion-editor/Templates/BlankVideoTemplate")

    private var activeProjectPath: String?

    func handle(_ req: RPCRequest) async -> RPCResponse? {
        switch req.method {
        case "initialize":
            let res: JSONValue = .object([
                "protocolVersion": .string("2024-11-05"),
                "capabilities": .object(["tools": .object([:])]),
                "serverInfo": .object([
                    "name": .string("remotion-editor-mcp"),
                    "version": .string("1.0.0")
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
                let templateKind = ProjectTemplateKind(rawValue: args["templateKind"]?.stringValue ?? "blank") ?? .blank
                let preset = VideoAspectPreset(rawValue: args["aspectPreset"]?.stringValue ?? "") ?? .vertical720
                let width = args["width"]?.doubleValue.map { Int($0) } ?? preset.width
                let height = args["height"]?.doubleValue.map { Int($0) } ?? preset.height
                let fps = args["fps"]?.doubleValue.map { Int($0) } ?? 60
                let targetDuration = args["targetDurationSeconds"]?.doubleValue.map { max(5, Int($0)) } ?? 45
                let brandName = args["brandName"]?.stringValue ?? "My Brand"
                let websiteUrl = args["websiteUrl"]?.stringValue ?? "www.example.com"
                let ctaText = args["ctaText"]?.stringValue ?? "Get Started"
                let autoWriteScript = args["autoWriteScript"]?.boolValue ?? false
                let scriptTopic = args["scriptTopic"]?.stringValue ?? ""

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
                    targetDurationSeconds: targetDuration,
                    brandName: brandName,
                    websiteUrl: websiteUrl,
                    ctaText: ctaText,
                    ratioLabel: preset.ratioLabel,
                    autoWriteScript: autoWriteScript,
                    scriptTopic: scriptTopic,
                    languages: langAllocs
                )
                let codesURL = rootURL.appendingPathComponent("codes")
                activeProjectPath = codesURL.path
                _ = await ipc.send(IPCCommand(action: "open_project", payload: ["path": .string(rootURL.path)]))
                return textResult("Created structured project '\(proj.projectName)' at \(dest) with codes/, outputs/, sample/, .mcp.json, AGENTS.md, and README.md (\(width)x\(height), \(targetDuration)s @ \(fps)fps).")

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
                let data = try JSONEncoder().encode(proj)
                let jsonStr = String(data: data, encoding: .utf8) ?? "{}"
                return textResult(jsonStr)

            case "update_brand_props":
                guard let url = await resolveProjectURL(args) else {
                    return textResult("No active project", isError: true)
                }
                var proj = try store.load(from: url)
                if let v = args["brandName"]?.stringValue { proj.composition.brandName = v }
                if let v = args["websiteUrl"]?.stringValue { proj.composition.websiteUrl = v }
                if let v = args["ctaText"]?.stringValue { proj.composition.ctaText = v }
                if let v = args["headlineTag"]?.stringValue { proj.composition.headlineTag = v }
                if let v = args["width"]?.doubleValue { proj.composition.width = Int(v) }
                if let v = args["height"]?.doubleValue { proj.composition.height = Int(v) }
                if let v = args["fps"]?.doubleValue { proj.composition.fps = Int(v) }
                if let v = args["targetDurationSeconds"]?.doubleValue { proj.composition.targetDurationSeconds = max(5, Int(v)) }
                try store.save(proj, to: url)
                await notifyGUIReload()
                return textResult("Updated brand props for '\(proj.composition.brandName)' (\(proj.composition.width)x\(proj.composition.height)).")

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
                let pauses = audio.detectedPausesSec.sorted()
                let fps = Double(proj.composition.fps)
                let totalAudioSec = Double(audio.durationFrames) / fps
                var boundaries: [Double] = [0.0]
                for p in pauses where boundaries.count < proj.scenes.count {
                    if p - (boundaries.last ?? 0) >= 2.0 { boundaries.append(p) }
                }
                while boundaries.count < proj.scenes.count {
                    boundaries.append(min(totalAudioSec, (boundaries.last ?? 0) + 3.5))
                }
                boundaries.append(max(totalAudioSec + 0.5, (boundaries.last ?? 0) + 3.0))

                for i in 0..<proj.scenes.count {
                    let startSec = boundaries[i]
                    let endSec = boundaries[i + 1]
                    let overlapSec = (i < proj.scenes.count - 1 && proj.scenes[i + 1].transitionIn.type != .none)
                        ? Double(proj.scenes[i + 1].transitionIn.durationFrames) / fps
                        : 0.0
                    proj.scenes[i].durationFrames = max(60, Int(round((endSec - startSec + overlapSec) * fps)))
                }
                try store.save(proj, to: url)
                await notifyGUIReload()
                return textResult("Synced \(proj.scenes.count) scenes to audio pauses. Total frames: \(proj.totalDurationFrames).")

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
                let templatesRoot = URL(fileURLWithPath: "/Users/mdreal/DND/Video/remotion-editor/Templates")
                let savedURL = try store.saveAsTemplate(from: url, templatesRoot: templatesRoot, templateName: templateName)
                return textResult("Saved project as reusable template '\(savedURL.lastPathComponent)' at \(savedURL.path).")

            case "rebuild_preview":
                guard let url = await resolveProjectURL(args) else {
                    return textResult("No active project", isError: true)
                }
                let ok = store.rebuildPlayerBundleIfNeeded(codesURL: url, force: true)
                _ = await ipc.send(IPCCommand(action: "reload_from_disk"))
                return textResult(ok ? "Rebuilt public/player.js and refreshed Remotion Studio preview." : "Preview reload requested (esbuild skipped or failed).", isError: !ok)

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
                let proj = try store.load(from: url)
                let codec = args["codec"]?.stringValue ?? "h264"
                let outURL = URL(fileURLWithPath: outPath)
                let rendered = try await renderManager.render(
                    projectDirectory: url,
                    compositionId: proj.composition.id,
                    outputURL: outURL,
                    codec: codec,
                    totalFrames: proj.totalDurationFrames,
                    onProgress: { _ in }
                )
                return textResult("Rendered MP4 successfully to \(rendered.path) (\(proj.totalDurationFrames) frames).")

            default:
                return textResult("Unknown tool: \(name)", isError: true)
            }
        } catch {
            return textResult("Error: \(error.localizedDescription)", isError: true)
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
            tool("create_project_from_template", "Create a new structured Remotion video workspace (codes/, outputs/, sample/, .mcp.json, AGENTS.md, README.md). Defaults to a clean blank project.", [
                "projectName": .object(["type": .string("string")]),
                "destinationPath": .object(["type": .string("string")]),
                "templateKind": .object(["type": .string("string")]),
                "aspectPreset": .object(["type": .string("string")]),
                "width": .object(["type": .string("number")]),
                "height": .object(["type": .string("number")]),
                "fps": .object(["type": .string("number")]),
                "targetDurationSeconds": .object(["type": .string("number")]),
                "brandName": .object(["type": .string("string")]),
                "websiteUrl": .object(["type": .string("string")]),
                "ctaText": .object(["type": .string("string")]),
                "autoWriteScript": .object(["type": .string("boolean")]),
                "scriptTopic": .object(["type": .string("string")]),
                "languages": .object(["type": .string("array")])
            ], ["projectName", "destinationPath"]),
            tool("open_project", "Open an existing Remotion project directory.", [
                "projectPath": .object(["type": .string("string")])
            ], ["projectPath"]),
            tool("get_project_state", "Get the current RemotionProject JSON state (scenes, audio, composition settings).", [
                "projectPath": .object(["type": .string("string")])
            ]),
            tool("update_brand_props", "Update global brand name, website URL, CTA text, headline, or video dimensions.", [
                "projectPath": .object(["type": .string("string")]),
                "brandName": .object(["type": .string("string")]),
                "websiteUrl": .object(["type": .string("string")]),
                "ctaText": .object(["type": .string("string")]),
                "headlineTag": .object(["type": .string("string")]),
                "width": .object(["type": .string("number")]),
                "height": .object(["type": .string("number")]),
                "fps": .object(["type": .string("number")])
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
            tool("render_video", "Render the Remotion project to an MP4 file using local Chrome.", [
                "projectPath": .object(["type": .string("string")]),
                "outputPath": .object(["type": .string("string")]),
                "codec": .object(["type": .string("string")])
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
