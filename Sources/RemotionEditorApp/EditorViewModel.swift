import Foundation
import SwiftUI
import SharedCore
import AppKit

public enum CanvasToolMode: String, CaseIterable {
    case drag = "Move"
    case select = "Select Area"
}

public struct RecentProjectItem: Codable, Equatable, Identifiable {
    public var id: String { path }
    public let name: String
    public let path: String
    public let resolution: String
}

@MainActor
public final class EditorViewModel: ObservableObject {
    @Published public var project: RemotionProject = RemotionProject()
    @Published public var projectRootDirectory: URL?
    @Published public var projectDirectory: URL?
    @Published public var outputsDirectory: URL?
    @Published public var sampleDirectory: URL?
    @Published public var sampleFiles: [URL] = []
    @Published public var assetsDirectory: URL?
    @Published public var assetFiles: [ProjectAssetFile] = []
    @Published public var webReloadTick: Int = 0
    @Published public var currentFrame: Int = 0
    @Published public var isPlaying: Bool = false
    @Published public var selectedSceneId: String?
    @Published public var selectedAudioId: String?
    @Published public var timelineZoom: Double = 1.0 // 1.0 = 40px per second
    @Published public var audioWaveforms: [String: [Float]] = [:]
    @Published public var renderProgress: RenderProgress = RenderProgress()
    @Published public var showRenderSheet: Bool = false
    @Published public var showNewProjectSheet: Bool = false
    @Published public var recentProjects: [RecentProjectItem] = []
    @Published public var availableTemplates: [CustomTemplateInfo] = []
    @Published public var statusMessage: String = "Ready"
    @Published public var projectRevision: Int = 0
    @Published public var canvasToolMode: CanvasToolMode = .drag
    @Published public var activeSelection: CanvasAreaSelection?
    @Published public var clearSelectionTick: Int = 0
    @Published public var cleanScript: String = ""
    @Published public var timedScript: String = ""
    /// ElevenLabs version: plain text + [expression] tags, no timestamps.
    @Published public var expressionScript: String = ""
    /// Visual script / storyboard (v2.5.0): draft before audio, bound to
    /// real sentence times after alignment.
    @Published public var visualScript: String = ""
    @Published public var scriptDirty: Bool = false
    @Published public var showScriptEditor: Bool = false
    @Published public private(set) var canUndo: Bool = false
    @Published public private(set) var canRedo: Bool = false
    @Published public private(set) var undoActionLabel: String?
    @Published public private(set) var redoActionLabel: String?
    @Published public private(set) var saveStatus: ProjectSaveStatus = .unsaved
    /// Whisper word+sentence alignment progress (v2.1.0).
    @Published public private(set) var alignmentProgress: WhisperProgress = .idle
    /// Set when alignment.json no longer matches the clean script
    /// (v2.5.2 — script changed after sync, e.g. by a coding agent).
    /// Drives the orange stale banner with its Re-align Audio button.
    @Published public private(set) var alignmentStaleNote: String?
    /// Auto-sync dropped voiceover audio to the script (v2.3.0).
    /// Default OFF: audio syncs only when the user turns this on
    /// (or presses Sync Now). Persisted across launches.
    @Published public var autoSyncAudio: Bool = UserDefaults.standard.bool(forKey: "autoSyncAudio") {
        didSet {
            UserDefaults.standard.set(autoSyncAudio, forKey: "autoSyncAudio")
            if autoSyncAudio { checkAudioFolderForVoiceover() }
        }
    }
    private let whisperEngine = WhisperEngine()
    private var alignmentTask: Task<Void, Never>?

    /// Unsaved = edited script not yet saved, or a failed manifest write.
    /// Scene/inspector edits autosave immediately (see persistAndNotify).
    public var hasUnsavedChanges: Bool { scriptDirty || saveStatus.isDirty }
    public var saveStatusLabel: String {
        scriptDirty ? "Unsaved changes" : saveStatus.label()
    }
    /// Session-only undo/redo over manifest+script snapshots (cap 50).
    private var undoStack = UndoStack<EditorSnapshot>(capacity: 50)
    private var lastSeenVoiceoverPath: String?
    private var lastSeenVoiceoverSize: Int = -1

    private let store = ProjectStore()
    private let analyzer = AudioAnalyzer()
    private let renderManager = RenderManager()
    private var ipcServer: IPCServer?
    private var diskWatchTimer: Timer?
    private var lastManifestModDate: Date?
    private var lastProjectDataModDate: Date?
    private var lastPlayerJSModDate: Date?
    private var lastCleanScriptModDate: Date?
    private var lastAlignmentModDate: Date?
    private static let recentsKey = "recentRemotionProjects"

    public static var templatesRootURL: URL { AppPaths.templatesRootURL }
    public static var defaultTemplateURL: URL { AppPaths.defaultTemplateURL }
    public static var blankTemplateURL: URL { AppPaths.blankTemplateURL }

    public init() {
        selectedSceneId = project.scenes.first?.id
        startIPC()
        loadRecentProjects()
        refreshTemplates()
        startDiskWatcher()
    }

    public func refreshRecentProjects() {
        loadRecentProjects()
    }

    public func refreshTemplates() {
        availableTemplates = store.listTemplates(templatesRoot: Self.templatesRootURL)
    }

    public func saveCurrentProjectAsTemplate(name: String) {
        guard let dir = projectDirectory else { return }
        do {
            let dest = try store.saveAsTemplate(from: dir, templatesRoot: Self.templatesRootURL, templateName: name)
            refreshTemplates()
            statusMessage = "Saved template: \(dest.lastPathComponent)"
        } catch {
            statusMessage = "Failed to save template: \(error.localizedDescription)"
        }
    }

    private func startDiskWatcher() {
        diskWatchTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.checkExternalDiskChanges()
            }
        }
    }

    private func updateTrackedDiskTimestamps(codesURL: URL) {
        let fm = FileManager.default
        let manifest = codesURL.appendingPathComponent(ProjectStore.manifestFilename)
        let projectData = codesURL.appendingPathComponent("src/projectData.json")
        let playerJS = codesURL.appendingPathComponent("public/player.js")
        lastManifestModDate = (try? fm.attributesOfItem(atPath: manifest.path)[.modificationDate]) as? Date
        lastProjectDataModDate = (try? fm.attributesOfItem(atPath: projectData.path)[.modificationDate]) as? Date
        lastPlayerJSModDate = (try? fm.attributesOfItem(atPath: playerJS.path)[.modificationDate]) as? Date
    }

    private func checkExternalDiskChanges() {
        guard let codesURL = projectDirectory else { return }
        let fm = FileManager.default
        let manifest = codesURL.appendingPathComponent(ProjectStore.manifestFilename)
        let projectData = codesURL.appendingPathComponent("src/projectData.json")
        let playerJS = codesURL.appendingPathComponent("public/player.js")

        let currentManifestDate = (try? fm.attributesOfItem(atPath: manifest.path)[.modificationDate]) as? Date
        let currentProjectDataDate = (try? fm.attributesOfItem(atPath: projectData.path)[.modificationDate]) as? Date
        let currentPlayerDate = (try? fm.attributesOfItem(atPath: playerJS.path)[.modificationDate]) as? Date

        var shouldReloadProject = false
        if let cur = currentManifestDate, cur != lastManifestModDate {
            shouldReloadProject = true
        } else if let curPD = currentProjectDataDate, curPD != lastProjectDataModDate,
                  let mDate = currentManifestDate, curPD > mDate.addingTimeInterval(1.0) {
            shouldReloadProject = true
        }

        let rebuilt = store.rebuildPlayerBundleIfNeeded(codesURL: codesURL, force: false)
        let playerChanged = rebuilt || (currentPlayerDate != nil && currentPlayerDate != lastPlayerJSModDate)

        if shouldReloadProject, let reloaded = try? store.load(from: codesURL) {
            self.project = reloaded
            if selectedSceneId == nil || !reloaded.scenes.contains(where: { $0.id == selectedSceneId }) {
                self.selectedSceneId = reloaded.scenes.first?.id
            }
            self.projectRevision += 1
            self.resetUndoHistory()
            self.statusMessage = "Reloaded \(reloaded.scenes.count) scenes from disk"
            analyzeAllAudioTracks()
        }

        if playerChanged {
            self.webReloadTick += 1
            self.projectRevision += 1
            self.statusMessage = "Preview synced with updated code"
        }

        if shouldReloadProject || playerChanged {
            updateTrackedDiskTimestamps(codesURL: codesURL)
        }
        checkExternalScriptChanges()
        checkAudioFolderForVoiceover()
        refreshSampleFiles()
    }

    /// A coding agent can rewrite the clean script (or re-align via MCP)
    /// while the app is open. Pick that up so the stale banner appears
    /// without reopening the project. Unsaved in-app edits always win.
    private func checkExternalScriptChanges() {
        guard let root = projectRootDirectory else { return }
        let fm = FileManager.default
        let scriptURL = store.cleanScriptURL(rootURL: root)
        let scriptDate = (try? fm.attributesOfItem(atPath: scriptURL.path)[.modificationDate]) as? Date
        if let scriptDate, scriptDate != lastCleanScriptModDate {
            lastCleanScriptModDate = scriptDate
            if !scriptDirty { loadScriptsFromDisk() }
        }
        let alignmentURL = store.alignmentURL(rootURL: root)
        let alignmentDate = (try? fm.attributesOfItem(atPath: alignmentURL.path)[.modificationDate]) as? Date
        if let alignmentDate, alignmentDate != lastAlignmentModDate {
            lastAlignmentModDate = alignmentDate
            refreshAlignmentStaleness()
        }
    }

    public var hasOpenProject: Bool {
        projectDirectory != nil
    }

    /// Single entry point for play/pause (button, spacebar). Starting
    /// playback from the last frame rewinds first, so Play never looks
    /// dead at the end of the timeline.
    public func togglePlayback() {
        if isPlaying {
            isPlaying = false
            return
        }
        if currentFrame >= max(0, project.totalDurationFrames - 1) {
            currentFrame = 0
        }
        isPlaying = true
    }

    /// Spacebar path: never steal the space key while the user is
    /// typing in a text field/editor.
    public func togglePlaybackFromShortcut() {
        if let responder = NSApp.keyWindow?.firstResponder,
           responder is NSTextView || responder is NSTextField {
            return
        }
        togglePlayback()
    }

    /// Player reported it reached the end (non-looping paths).
    public func playbackEnded() {
        isPlaying = false
        currentFrame = max(0, project.totalDurationFrames - 1)
    }

    /// Watchdog gave up: the player never advanced. Resync the UI to
    /// paused instead of showing a frozen playhead with a pause icon.
    public func playbackStalled() {
        isPlaying = false
        statusMessage = "Preview did not start playing. Press Play again; if it stays frozen, reopen the project."
    }

    public func closeProject() {
        isPlaying = false
        undoStack.reset(to: nil)
        syncUndoState()
        projectRootDirectory = nil
        projectDirectory = nil
        outputsDirectory = nil
        activeSelection = nil
        currentFrame = 0
        statusMessage = "Ready"
    }

    private func recordRecentProject(name: String, rootURL: URL, width: Int, height: Int) {
        let item = RecentProjectItem(name: name, path: rootURL.path, resolution: "\(width)×\(height)")
        var list = recentProjects.filter { $0.path != item.path }
        list.insert(item, at: 0)
        recentProjects = Array(list.prefix(8))
        if let data = try? JSONEncoder().encode(recentProjects) {
            UserDefaults.standard.set(data, forKey: Self.recentsKey)
        }
    }

    private func loadRecentProjects() {
        var items: [RecentProjectItem] = []
        if let data = UserDefaults.standard.data(forKey: Self.recentsKey),
           let saved = try? JSONDecoder().decode([RecentProjectItem].self, from: data) {
            items = saved.filter { FileManager.default.fileExists(atPath: $0.path) }
        }

        // Also scan the default projects folder (up to depth 2) for existing projects
        let base = AppPaths.defaultProjectsURL
        if let children = try? FileManager.default.contentsOfDirectory(at: base, includingPropertiesForKeys: nil) {
            for child in children where child.lastPathComponent != "remotion-editor" {
                addDiscoveredIfProject(at: child, into: &items)
                if let nested = try? FileManager.default.contentsOfDirectory(at: child, includingPropertiesForKeys: nil) {
                    for sub in nested {
                        addDiscoveredIfProject(at: sub, into: &items)
                    }
                }
            }
        }
        recentProjects = Array(items.prefix(8))
    }

    private func addDiscoveredIfProject(at url: URL, into items: inout [RecentProjectItem]) {
        let fm = FileManager.default
        let codesDir = url.appendingPathComponent("codes")
        let manifest = codesDir.appendingPathComponent(ProjectStore.manifestFilename)
        let pkg = codesDir.appendingPathComponent("package.json")
        guard fm.fileExists(atPath: manifest.path) || fm.fileExists(atPath: pkg.path) else { return }
        guard !items.contains(where: { $0.path == url.path }) else { return }

        if let loaded = try? store.load(from: codesDir) {
            items.append(RecentProjectItem(
                name: loaded.projectName,
                path: url.path,
                resolution: "\(loaded.composition.width)×\(loaded.composition.height)"
            ))
        }
    }

    public var selectedSceneIndex: Int? {
        guard let id = selectedSceneId else { return nil }
        return project.scenes.firstIndex(where: { $0.id == id })
    }

    public var selectedScene: SceneClip? {
        get {
            guard let idx = selectedSceneIndex else { return nil }
            return project.scenes[idx]
        }
        set {
            guard let idx = selectedSceneIndex, let val = newValue else { return }
            project.scenes[idx] = val
            persistAndNotify(action: "Edit Scene", coalesce: true)
        }
    }

    public func openProject(at url: URL) throws {
        let resolved = store.resolveDirectories(from: url)
        _ = store.rebuildPlayerBundleIfNeeded(codesURL: resolved.codesURL, force: false)
        let loaded = try store.load(from: resolved.codesURL)
        self.projectRootDirectory = resolved.rootURL
        self.projectDirectory = resolved.codesURL
        self.outputsDirectory = resolved.outputsURL
        self.sampleDirectory = resolved.sampleURL
        self.assetsDirectory = resolved.assetsURL
        self.project = loaded
        self.selectedSceneId = loaded.scenes.first?.id
        self.currentFrame = loaded.scenes.isEmpty ? 0 : min(25, max(0, loaded.totalDurationFrames - 1))
        self.isPlaying = false
        self.activeSelection = nil
        self.webReloadTick += 1
        self.projectRevision += 1
        self.saveStatus = .saved(at: Date(), autosave: false)
        self.statusMessage = "Opened \(loaded.projectName)"
        if resolved.rootURL.path != Self.defaultTemplateURL.path && resolved.rootURL.path != Self.blankTemplateURL.path {
            recordRecentProject(name: loaded.projectName, rootURL: resolved.rootURL, width: loaded.composition.width, height: loaded.composition.height)
        }
        updateTrackedDiskTimestamps(codesURL: resolved.codesURL)
        // Backfill bundled skill + instruction sections into older
        // projects on open (marker-guarded, never overwrites edits).
        store.ensureProjectInstructions(rootURL: resolved.rootURL)
        refreshSampleFiles()
        loadScriptsFromDisk()
        analyzeAllAudioTracks()
        resetUndoHistory()
    }

    public var flowState: ProjectFlowState { project.composition.effectiveFlowState }
    public var audioFolderURL: URL? { projectRootDirectory.map { store.audioDirectory(rootURL: $0) } }

    public func loadScriptsFromDisk() {
        guard let root = projectRootDirectory else { return }
        let scripts = store.readScripts(rootURL: root)
        cleanScript = scripts.clean
        timedScript = scripts.timed
        expressionScript = scripts.expression
        visualScript = scripts.visual
        scriptDirty = false
        let fm = FileManager.default
        lastCleanScriptModDate = (try? fm.attributesOfItem(
            atPath: store.cleanScriptURL(rootURL: root).path)[.modificationDate]) as? Date
        lastAlignmentModDate = (try? fm.attributesOfItem(
            atPath: store.alignmentURL(rootURL: root).path)[.modificationDate]) as? Date
        refreshAlignmentStaleness()
    }

    /// Recompute the stale-alignment note from disk (v2.5.2). Called on
    /// project open, script reload, external script/alignment change,
    /// and after alignment finishes.
    public func refreshAlignmentStaleness() {
        guard let root = projectRootDirectory else {
            alignmentStaleNote = nil
            return
        }
        alignmentStaleNote = AlignmentStaleness.note(
            cleanScript: cleanScript,
            alignment: store.readAlignment(rootURL: root))
    }

    /// Saves the edited script; timestamps regenerate. Editing after audio
    /// sync warns and returns the project to waiting-for-audio.
    public func saveScript() {
        guard let root = projectRootDirectory else { return }
        do {
            let result = try store.saveEditedScriptDetailed(cleanScript: cleanScript, rootURL: root)
            let needsResync = result.needsResync
            if let dir = projectDirectory, let reloaded = try? store.load(from: dir) {
                project = reloaded
            }
            loadScriptsFromDisk()
            projectRevision += 1
            saveStatus = .saved(at: Date(), autosave: false)
            recordUndoChange(label: "Edit Script")
            let estimate = ScriptDurationEstimate.estimate(cleanScript: cleanScript)
                .label(targetSeconds: project.composition.effectiveDuration.planningSeconds)
            statusMessage = needsResync
                ? "Script saved. Audio no longer matches — drop new audio in audio/ to re-sync. \(estimate)"
                : result.expressionPreserved || result.storyboardPreserved
                    ? "Script saved. Hand-edited expression/storyboard kept as-is. \(estimate)"
                    : "Script saved (timestamps, expression + storyboard draft regenerated). \(estimate)"
        } catch {
            statusMessage = "Script save failed: \(error.localizedDescription)"
        }
    }

    /// Final-script step (v2.5.0): paste the exact ElevenLabs text used
    /// for the audio. Tags are stripped to regenerate the clean script;
    /// tag-only edits leave words (and alignment) unchanged.
    public func applyFinalScript(_ finalText: String) {
        guard let root = projectRootDirectory else { return }
        do {
            let result = try store.applyFinalScript(finalText: finalText, rootURL: root)
            if let dir = projectDirectory, let reloaded = try? store.load(from: dir) {
                project = reloaded
            }
            loadScriptsFromDisk()
            projectRevision += 1
            saveStatus = .saved(at: Date(), autosave: false)
            recordUndoChange(label: "Apply Final Script")
            let estimate = result.estimate.label(
                targetSeconds: project.composition.effectiveDuration.planningSeconds)
            statusMessage = !result.wordsChanged
                ? "Final script applied — only expression tags changed, words are identical, so alignment is unaffected. \(estimate)"
                : result.needsResync
                    ? "Final script applied — spoken words changed, clean script regenerated and storyboard marked for re-binding. Press Sync Now to re-align to the audio. \(estimate)"
                    : "Final script applied — spoken words changed, clean script regenerated; storyboard will bind to the new sentences after audio sync. \(estimate)"
        } catch {
            statusMessage = "Final script failed: \(error.localizedDescription)"
        }
    }

    public func copyCleanScript() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(cleanScript, forType: .string)
        statusMessage = "Plain script copied — make audio from it, then drop it in audio/"
    }

    public func copyTimedScript() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(timedScript, forType: .string)
        statusMessage = "Timestamped script copied"
    }

    public func copyExpressionScript() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(expressionScript, forType: .string)
        statusMessage = "ElevenLabs expression script copied — paste it into ElevenLabs, then drop the audio in audio/"
    }

    public func copyVisualScript() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(visualScript, forType: .string)
        statusMessage = "Visual storyboard copied"
    }

    /// Script-stage spoken-duration estimate vs target (information only;
    /// never blocks or trims — audio decides the final length).
    public var scriptDurationEstimateLabel: String {
        ScriptDurationEstimate.estimate(cleanScript: cleanScript)
            .label(targetSeconds: project.composition.effectiveDuration.planningSeconds)
    }

    /// Voiceover duration in seconds from the synced track, if any.
    public var voiceoverDurationSec: Double? {
        guard let track = project.audioTracks.first(where: { $0.kind == .voiceover }),
              track.durationFrames > 0 else { return nil }
        return Double(track.durationFrames) / Double(max(1, project.composition.fps))
    }

    /// Approximate scene count from the real audio + mismatch note.
    /// Existing scenes are never deleted to hit the suggestion.
    public var scenePlanNote: String? {
        guard let duration = voiceoverDurationSec else { return nil }
        return SceneCountSuggestion.note(
            audioDurationSec: duration,
            targetSceneSec: project.composition.effectiveTargetSceneSeconds,
            existingScenes: project.scenes.count)
    }

    public func copyAudioFolderPath() {
        guard let url = audioFolderURL else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(url.path, forType: .string)
        statusMessage = "Audio folder path copied"
    }

    /// Folder watch: when a voiceover lands in audio/ and its size settles,
    /// sync scenes to it — only if auto-sync is ON, or when forced by the
    /// user's Sync Now button (v2.3.0; default is OFF).
    public func checkAudioFolderForVoiceover(force: Bool = false) {
        guard force || autoSyncAudio,
              let root = projectRootDirectory,
              flowState == .waitingForAudio || flowState == .scriptReady,
              let voiceover = store.findVoiceoverInAudioFolder(rootURL: root) else { return }
        let size = (try? FileManager.default.attributesOfItem(atPath: voiceover.path)[.size] as? Int) ?? 0
        if lastSeenVoiceoverPath != voiceover.path || lastSeenVoiceoverSize != size {
            lastSeenVoiceoverPath = voiceover.path
            lastSeenVoiceoverSize = size
            return // wait one tick for the copy to finish
        }
        syncAndAlign(root: root, voiceover: voiceover,
                     undoLabel: "Sync Scenes to Audio")
    }

    /// Re-sync + Whisper re-align on demand (v2.5.2), from ANY flow
    /// state except rendering / alignment already running. Recovery for
    /// a stale alignment: script changed after the first sync (often by
    /// a coding agent in the project folder), when the waiting-for-audio
    /// banner — the old home of Sync Now — no longer exists. Acts
    /// immediately: no size-settle wait, the audio file is already here.
    public func realignAudio() {
        guard let root = projectRootDirectory else { return }
        guard flowState != .rendering else {
            statusMessage = "Rendering in progress — re-align after it finishes."
            return
        }
        guard alignmentTask == nil, !alignmentProgress.isActive else {
            statusMessage = "Alignment is already running."
            return
        }
        guard !scriptDirty else {
            statusMessage = "Save the script first, then press Re-align Audio."
            return
        }
        guard let voiceover = store.findVoiceoverInAudioFolder(rootURL: root) else {
            statusMessage = "No voiceover audio found in audio/ — drop the audio file there first, then press Re-align Audio."
            return
        }
        // The script on disk is the truth (an agent may have rewritten
        // it after sync); reload before aligning, and forget the
        // folder-watch settle state so nothing swallows this call.
        loadScriptsFromDisk()
        lastSeenVoiceoverPath = nil
        lastSeenVoiceoverSize = -1
        syncAndAlign(root: root, voiceover: voiceover,
                     undoLabel: "Re-align Scenes to Audio")
    }

    /// Shared tail of first sync and re-align: retime scenes to the
    /// voiceover (undoable), then Whisper-align script to voice.
    private func syncAndAlign(root: URL, voiceover: URL, undoLabel: String) {
        do {
            project = try store.syncProjectToVoiceover(rootURL: root, voiceoverURL: voiceover)
            selectedSceneId = project.scenes.first?.id
            projectRevision += 1
            recordUndoChange(label: undoLabel)
            saveStatus = .saved(at: Date(), autosave: true)
            webReloadTick += 1
            analyzeAllAudioTracks()
            statusMessage = "Audio synced — now aligning voice to script (word + sentence)…"
            startAlignment(voiceoverURL: voiceover)
        } catch {
            statusMessage = "Audio sync failed: \(error.localizedDescription)"
        }
    }

    /// Whisper alignment (v2.1.0): runs automatically after the first
    /// audio sync. Model downloads itself once (~460 MB, progress +
    /// cancel in the banner), then offline. Success retimes scenes to
    /// sentence boundaries (undoable) and writes alignment.json; failure
    /// keeps the pause-based sync and says so plainly.
    public func startAlignment(voiceoverURL: URL) {
        guard let root = projectRootDirectory, alignmentTask == nil else { return }
        let script = cleanScript
        alignmentProgress = .transcribing
        alignmentTask = Task { [weak self] in
            guard let self else { return }
            do {
                let alignment = try await self.whisperEngine.align(
                    audioURL: voiceoverURL, cleanScript: script
                ) { progress in
                    Task { @MainActor in self.alignmentProgress = progress }
                }
                guard self.projectRootDirectory == root else {
                    self.alignmentTask = nil
                    self.alignmentProgress = .idle
                    return
                }
                self.project = try self.store.applyAlignment(alignment, rootURL: root)
                self.selectedSceneId = self.project.scenes.first?.id
                self.projectRevision += 1
                self.recordUndoChange(label: "Align Scenes to Voice")
                self.saveStatus = .saved(at: Date(), autosave: true)
                self.webReloadTick += 1
                self.alignmentProgress = .done(sentences: alignment.sentences.count)
                self.loadScriptsFromDisk()
                let plan = SceneCountSuggestion.note(
                    audioDurationSec: alignment.durationSeconds,
                    targetSceneSec: self.project.composition.effectiveTargetSceneSeconds,
                    existingScenes: self.project.scenes.count)
                self.statusMessage = self.alignmentProgress.label
                    + " Storyboard bound to sentence times. " + plan
                    + (alignment.matchQualityWarning.map { " " + $0 } ?? "")
            } catch {
                let message = (error as? LocalizedError)?.errorDescription
                    ?? error.localizedDescription
                self.alignmentProgress = .failed(message)
                self.statusMessage = message
                self.refreshAlignmentStaleness()
            }
            self.alignmentTask = nil
        }
    }

    public func cancelAlignment() {
        whisperEngine.cancel()
    }

    public func dismissAlignmentBanner() {
        if !alignmentProgress.isActive { alignmentProgress = .idle }
    }

    public func refreshAssetFiles() {
        guard let root = projectRootDirectory else { assetFiles = []; return }
        assetFiles = ProjectAssets.listAssets(rootURL: root)
    }

    public func importAssetFile(from sourceURL: URL) {
        guard let assetsDir = assetsDirectory, let root = projectRootDirectory else { return }
        try? FileManager.default.createDirectory(at: assetsDir, withIntermediateDirectories: true)
        let dest = assetsDir.appendingPathComponent(sourceURL.lastPathComponent)
        if sourceURL != dest {
            try? FileManager.default.removeItem(at: dest)
            try? FileManager.default.copyItem(at: sourceURL, to: dest)
        }
        if let codes = projectDirectory {
            ProjectAssets.syncAssetsToPublic(rootURL: root, codesURL: codes)
            var proj = project
            if ProjectAssets.applyLogo(rootURL: root, project: &proj) {
                project = proj
                persistAndNotify(action: "Apply Asset Logo")
            }
        }
        refreshAssetFiles()
        webReloadTick += 1
        statusMessage = "Added asset: \(sourceURL.lastPathComponent)"
    }

    public func copyAssetsFolderPath() {
        guard let url = assetsDirectory else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(url.path, forType: .string)
        statusMessage = "Assets folder path copied"
    }

    public func openAssetsFolder() {
        guard let url = assetsDirectory else { return }
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        NSWorkspace.shared.open(url)
    }

    public func openSampleFolder() {
        guard let url = sampleDirectory else { return }
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        NSWorkspace.shared.open(url)
    }

    public func refreshSampleFiles() {
        guard let sampleDir = sampleDirectory,
              let files = try? FileManager.default.contentsOfDirectory(at: sampleDir, includingPropertiesForKeys: nil) else {
            sampleFiles = []
            return
        }
        sampleFiles = files.filter { !$0.lastPathComponent.hasPrefix(".") }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        refreshAssetFiles()
    }

    public func importSampleFile(from sourceURL: URL) {
        guard let sampleDir = sampleDirectory else { return }
        try? FileManager.default.createDirectory(at: sampleDir, withIntermediateDirectories: true)
        let dest = sampleDir.appendingPathComponent(sourceURL.lastPathComponent)
        if sourceURL != dest {
            try? FileManager.default.removeItem(at: dest)
            try? FileManager.default.copyItem(at: sourceURL, to: dest)
        }
        refreshSampleFiles()
        statusMessage = "Added sample: \(sourceURL.lastPathComponent)"
    }

    public func rebuildAndReloadPreview() {
        guard let codesURL = projectDirectory else { return }
        statusMessage = "Rebuilding preview bundle..."
        Task.detached { [weak self] in
            let rebuildResult = ProjectStore().rebuildPlayerBundle(codesURL: codesURL, force: true)
            await MainActor.run {
                guard let self else { return }
                if let reloaded = try? self.store.load(from: codesURL) {
                    self.project = reloaded
                }
                self.webReloadTick += 1
                self.projectRevision += 1
                self.statusMessage = rebuildResult.rebuilt ? "Preview synced with source code" : "Preview rebuild failed: \(rebuildResult.errorMessage ?? "unknown error")"
            }
        }
    }

    public func createNewProject(name: String, at destinationURL: URL) throws {
        let created = try store.createFromTemplate(
            templateURL: Self.defaultTemplateURL,
            destinationURL: destinationURL,
            projectName: name
        )
        self.projectRootDirectory = destinationURL
        self.projectDirectory = destinationURL
        self.outputsDirectory = destinationURL.appendingPathComponent("outputs")
        self.project = created
        self.selectedSceneId = created.scenes.first?.id
        self.currentFrame = min(25, max(0, created.totalDurationFrames - 1))
        self.activeSelection = nil
        self.projectRevision += 1
        self.saveStatus = .saved(at: Date(), autosave: false)
        self.statusMessage = "Created \(name)"
        analyzeAllAudioTracks()
        resetUndoHistory()
    }

    public func createStructuredVideoProject(
        name: String,
        rootURL: URL,
        templateKind: ProjectTemplateKind = .blank,
        customTemplateURL: URL? = nil,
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
        exportQuality: ExportQuality = .p1080,
        captionsEnabled: Bool = true
    ) throws {
        let created = try store.createStructuredProject(
            templateURL: Self.defaultTemplateURL,
            blankTemplateURL: Self.blankTemplateURL,
            customTemplateURL: customTemplateURL,
            rootURL: rootURL,
            projectName: name,
            templateKind: templateKind,
            width: width,
            height: height,
            fps: fps,
            targetDurationSeconds: targetDurationSeconds,
            brandName: brandName,
            websiteUrl: websiteUrl,
            ctaText: ctaText,
            ratioLabel: ratioLabel,
            autoWriteScript: autoWriteScript,
            scriptTopic: scriptTopic,
            scriptNotes: scriptNotes,
            languages: languages,
            scriptSource: scriptSource,
            sfxEnabled: sfxEnabled,
            userScript: userScript,
            templateMode: templateMode,
            sampleFileURL: sampleFileURL,
            duration: duration,
            exportFormats: exportFormats,
            brandEndCardEnabled: brandEndCardEnabled,
            exportQuality: exportQuality,
            captionsEnabled: captionsEnabled
        )
        self.projectRootDirectory = rootURL
        self.projectDirectory = rootURL.appendingPathComponent("codes")
        self.outputsDirectory = rootURL.appendingPathComponent("outputs")
        self.sampleDirectory = rootURL.appendingPathComponent("sample")
        self.assetsDirectory = rootURL.appendingPathComponent("assets")
        self.project = created
        self.selectedSceneId = created.scenes.first?.id
        self.currentFrame = 0
        self.isPlaying = false
        self.activeSelection = nil
        self.webReloadTick += 1
        self.projectRevision += 1
        self.statusMessage = "Created \(name) (\(width)×\(height) • \(created.composition.effectiveDuration.displayLabel) @ \(fps)fps)"
        self.saveStatus = .saved(at: Date(), autosave: false)
        recordRecentProject(name: name, rootURL: rootURL, width: width, height: height)
        updateTrackedDiskTimestamps(codesURL: rootURL.appendingPathComponent("codes"))
        refreshSampleFiles()
        loadScriptsFromDisk()
        analyzeAllAudioTracks()
        resetUndoHistory()
    }

    public func openInAntigravityIDE() {
        let targetURL = projectRootDirectory ?? projectDirectory ?? Self.defaultTemplateURL
        let agentsURL = targetURL.appendingPathComponent("AGENTS.md")

        let ideCLI = "/Applications/Antigravity IDE.app/Contents/Resources/app/bin/antigravity-ide"
        if FileManager.default.isExecutableFile(atPath: ideCLI) {
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/usr/bin/env")
            var args = ["bash", ideCLI, "-n", targetURL.path]
            if FileManager.default.fileExists(atPath: agentsURL.path) {
                args.append(agentsURL.path)
            }
            proc.arguments = args
            var env = ProcessInfo.processInfo.environment
            env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"
            proc.environment = env
            do {
                try proc.run()
                statusMessage = "Opened \(targetURL.lastPathComponent) in Antigravity IDE"
                return
            } catch {
                statusMessage = "Failed CLI launch: \(error.localizedDescription)"
            }
        }

        for appPath in ["/Applications/Antigravity IDE.app", "/Applications/Antigravity.app"] {
            let appURL = URL(fileURLWithPath: appPath)
            if FileManager.default.fileExists(atPath: appURL.path) {
                let cfg = NSWorkspace.OpenConfiguration()
                cfg.activates = true
                NSWorkspace.shared.open([targetURL], withApplicationAt: appURL, configuration: cfg) { _, err in
                    Task { @MainActor in
                        if let err {
                            self.statusMessage = "Failed to open Antigravity IDE: \(err.localizedDescription)"
                        } else {
                            self.statusMessage = "Opened \(targetURL.lastPathComponent) in Antigravity IDE"
                        }
                    }
                }
                return
            }
        }
        statusMessage = "Antigravity IDE not found at /Applications/Antigravity IDE.app"
    }

    /// Central mutation hook: every edit funnels through here, so this
    /// is where undo history is recorded. `action` names the step for
    /// the Undo button tooltip; `coalesce` collapses drag/typing bursts
    /// into one step. Render flow-state writes pass recordUndo: false.
    public func persistAndNotify(action: String = "Edit", coalesce: Bool = false,
                                 recordUndo: Bool = true) {
        projectRevision += 1
        if recordUndo {
            recordUndoChange(label: action, coalesce: coalesce)
        } else {
            undoStack.silentlyUpdate(to: currentSnapshot)
        }
        guard let dir = projectDirectory else { return }
        do {
            try store.save(project, to: dir)
            if !scriptDirty { saveStatus = .saved(at: Date(), autosave: true) }
        } catch {
            saveStatus = .unsaved
            statusMessage = "Autosave failed: \(error.localizedDescription) — press Cmd+S to retry"
        }
        updateTrackedDiskTimestamps(codesURL: dir)
    }

    /// Explicit Save (toolbar button / Cmd+S): persists manifest +
    /// scenes and, if edited, the script. Edits already autosave, so
    /// this mainly flushes the script and confirms with a timestamp.
    public func saveProject() {
        guard let dir = projectDirectory else {
            statusMessage = "No project open to save"
            return
        }
        if scriptDirty { saveScript() }
        do {
            try store.save(project, to: dir)
            updateTrackedDiskTimestamps(codesURL: dir)
            saveStatus = .saved(at: Date(), autosave: false)
            statusMessage = "Project saved — \(saveStatus.label())"
        } catch {
            saveStatus = .unsaved
            statusMessage = "Save failed: \(error.localizedDescription)"
        }
    }

    private var currentSnapshot: EditorSnapshot {
        EditorSnapshot(project: project, cleanScript: cleanScript)
    }

    private func recordUndoChange(label: String, coalesce: Bool = false) {
        undoStack.record(newState: currentSnapshot, label: label, coalesce: coalesce)
        syncUndoState()
    }

    private func resetUndoHistory() {
        undoStack.reset(to: hasOpenProject ? currentSnapshot : nil)
        syncUndoState()
    }

    private func syncUndoState() {
        canUndo = undoStack.canUndo
        canRedo = undoStack.canRedo
        undoActionLabel = undoStack.undoLabel
        redoActionLabel = undoStack.redoLabel
    }

    public func undo() {
        guard let step = undoStack.undo() else { return }
        applySnapshot(step.snapshot)
        syncUndoState()
        statusMessage = "Undid \(step.label)"
    }

    public func redo() {
        guard let step = undoStack.redo() else { return }
        applySnapshot(step.snapshot)
        syncUndoState()
        statusMessage = "Redid \(step.label)"
    }

    /// Cmd+Z / Cmd+Shift+Z: while typing, the text field's own undo
    /// wins; everywhere else it is the project undo.
    public func undoFromShortcut() {
        if let responder = NSApp.keyWindow?.firstResponder,
           responder is NSTextView || responder is NSTextField {
            responder.undoManager?.undo()
            return
        }
        undo()
    }

    public func redoFromShortcut() {
        if let responder = NSApp.keyWindow?.firstResponder,
           responder is NSTextView || responder is NSTextField {
            responder.undoManager?.redo()
            return
        }
        redo()
    }

    private func applySnapshot(_ snapshot: EditorSnapshot) {
        isPlaying = false
        project = snapshot.project
        if snapshot.cleanScript != cleanScript {
            cleanScript = snapshot.cleanScript
            if let root = projectRootDirectory {
                // Rewrite script files (timestamps regenerate); the
                // manifest save below then restores flow state exactly.
                _ = try? store.saveEditedScript(cleanScript: snapshot.cleanScript, rootURL: root)
                let scripts = store.readScripts(rootURL: root)
                timedScript = scripts.timed
                expressionScript = scripts.expression
                visualScript = scripts.visual
            }
            scriptDirty = false
        }
        if selectedSceneId == nil || !project.scenes.contains(where: { $0.id == selectedSceneId }) {
            selectedSceneId = project.scenes.first?.id
        }
        if selectedAudioId != nil, !project.audioTracks.contains(where: { $0.id == selectedAudioId }) {
            selectedAudioId = project.audioTracks.first?.id
        }
        currentFrame = min(currentFrame, max(0, project.totalDurationFrames - 1))
        projectRevision += 1
        if let dir = projectDirectory {
            try? store.save(project, to: dir)
            saveStatus = .saved(at: Date(), autosave: true)
            updateTrackedDiskTimestamps(codesURL: dir)
        }
    }

    public func addScene(_ type: SceneType) {
        let trans = project.scenes.isEmpty ? TransitionSpec(type: .none, durationFrames: 0) : TransitionSpec(type: .fade, durationFrames: 18)
        let clip = SceneClip(type: type, transitionIn: trans)
        project.scenes.append(clip)
        selectedSceneId = clip.id
        persistAndNotify(action: "Add Scene")
    }

    public func deleteSelectedScene() {
        guard let idx = selectedSceneIndex else { return }
        project.scenes.remove(at: idx)
        if project.scenes.isEmpty {
            selectedSceneId = nil
            currentFrame = 0
        } else {
            selectedSceneId = project.scenes[min(idx, project.scenes.count - 1)].id
            if project.scenes.indices.contains(0) {
                project.scenes[0].transitionIn = TransitionSpec(type: .none, durationFrames: 0)
            }
        }
        persistAndNotify(action: "Delete Scene")
    }

    public func updateElementOffset(sceneId: String, elementId: String, x: Double, y: Double) {
        guard let idx = project.scenes.firstIndex(where: { $0.id == sceneId }) else { return }
        var map = project.scenes[idx].offsets ?? [:]
        map[elementId] = ElementOffset(x: x, y: y)
        project.scenes[idx].offsets = map
        statusMessage = "Moved '\(elementId)' to (\(Int(x)), \(Int(y)))"
        persistAndNotify(action: "Move Element", coalesce: true)
    }

    public func resetSceneOffsets(at index: Int) {
        guard index >= 0 && index < project.scenes.count else { return }
        project.scenes[index].offsets = nil
        statusMessage = "Reset positions for \(project.scenes[index].title)"
        persistAndNotify(action: "Reset Element Positions")
    }

    public func setAreaSelection(frame: Int, sceneId: String, region: CanvasRect, elements: [SelectedCanvasElement]) {
        let idx = project.scenes.firstIndex(where: { $0.id == sceneId }) ?? sceneIndexForFrame(frame)
        let matchedScene = idx.flatMap { i in (i >= 0 && i < project.scenes.count) ? project.scenes[i] : nil }
        if let matchedScene {
            selectedSceneId = matchedScene.id
        }

        let fps = Double(max(1, project.composition.fps))
        let sel = CanvasAreaSelection(
            frame: frame,
            timeSeconds: Double(frame) / fps,
            sceneId: matchedScene?.id ?? sceneId,
            sceneIndex: idx,
            sceneType: matchedScene?.type.rawValue,
            sceneTitle: matchedScene?.title,
            sourceFile: matchedScene?.type.sourceFileName,
            region: region,
            elements: elements
        )
        activeSelection = sel
        if let dir = projectDirectory {
            try? store.saveSelection(sel, to: dir)
        }
        let elNames = elements.map(\.elementId).joined(separator: ", ")
        statusMessage = elements.isEmpty
            ? "Selected region (\(Int(region.width))×\(Int(region.height)))"
            : "Selected [\(elNames)] in \(matchedScene?.type.sourceFileName ?? "scene")"
    }

    public func clearAreaSelection() {
        activeSelection = nil
        clearSelectionTick += 1
        if let dir = projectDirectory {
            try? store.saveSelection(nil, to: dir)
        }
        statusMessage = "Cleared area selection"
    }

    public func copySelectionContextToClipboard() {
        guard let sel = activeSelection else { return }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(sel), let jsonStr = String(data: data, encoding: .utf8) {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(jsonStr, forType: .string)
            statusMessage = "Copied selected area context to clipboard"
        }
    }

    private func sceneIndexForFrame(_ frame: Int) -> Int? {
        for i in 0..<project.scenes.count {
            let start = project.sceneStartFrame(at: i)
            let end = start + project.scenes[i].durationFrames
            if frame >= start && frame <= end {
                return i
            }
        }
        return project.scenes.isEmpty ? nil : 0
    }

    public func moveScene(from sourceIndex: Int, direction: Int) {
        let target = sourceIndex + direction
        guard target >= 0 && target < project.scenes.count else { return }
        let item = project.scenes.remove(at: sourceIndex)
        project.scenes.insert(item, at: target)
        if target == 0 {
            project.scenes[0].transitionIn = TransitionSpec(type: .none, durationFrames: 0)
        }
        persistAndNotify(action: "Move Scene")
    }

    /// Add Audio (picker or drag-drop): copies the file into the
    /// project `audio/` folder (master-clock home) and `codes/public/`
    /// (render/preview), adds a waveform track. Adding audio never
    /// retimes scenes by itself; while the project is waiting for
    /// audio, the folder watch performs the one first sync (undoable).
    /// `replacingTrackId` swaps an existing track's file in place,
    /// keeping its start offset and volume.
    public func importAudio(from sourceURL: URL, replacingTrackId: String? = nil) {
        guard let dir = projectDirectory else { return }
        guard AudioImport.isSupported(sourceURL) else {
            statusMessage = "Unsupported audio file: \(sourceURL.lastPathComponent) — use mp3, wav or m4a"
            return
        }
        let fm = FileManager.default
        let publicDir = dir.appendingPathComponent("public")
        try? fm.createDirectory(at: publicDir, withIntermediateDirectories: true)
        let destURL = publicDir.appendingPathComponent(sourceURL.lastPathComponent)
        if let root = projectRootDirectory {
            let audioDir = store.audioDirectory(rootURL: root)
            try? fm.createDirectory(at: audioDir, withIntermediateDirectories: true)
            let audioDest = audioDir.appendingPathComponent(sourceURL.lastPathComponent)
            if sourceURL.standardizedFileURL != audioDest.standardizedFileURL {
                try? fm.removeItem(at: audioDest)
                try? fm.copyItem(at: sourceURL, to: audioDest)
            }
        }
        if sourceURL.standardizedFileURL != destURL.standardizedFileURL {
            try? fm.removeItem(at: destURL)
            try? fm.copyItem(at: sourceURL, to: destURL)
        }

        guard let analysis = try? analyzer.analyze(url: destURL) else {
            statusMessage = "Could not read audio file: \(sourceURL.lastPathComponent)"
            return
        }
        let frames = Int(round(analysis.durationSeconds * Double(project.composition.fps)))
        if let replaceId = replacingTrackId,
           let idx = project.audioTracks.firstIndex(where: { $0.id == replaceId }) {
            var track = project.audioTracks[idx]
            track.name = sourceURL.lastPathComponent
            track.filePath = sourceURL.lastPathComponent
            track.durationFrames = frames
            track.detectedPausesSec = analysis.pauseTimestampsSec
            project.audioTracks[idx] = track
            audioWaveforms[track.id] = analysis.waveformPeaks
            selectedAudioId = track.id
            persistAndNotify(action: "Replace Audio Track")
            statusMessage = "Replaced audio with \(track.name) (saved in audio/)"
            return
        }
        let clip = AudioClip(
            name: sourceURL.lastPathComponent,
            filePath: sourceURL.lastPathComponent,
            startFrame: 0,
            durationFrames: frames,
            volume: 1.0,
            detectedPausesSec: analysis.pauseTimestampsSec
        )
        project.audioTracks.append(clip)
        audioWaveforms[clip.id] = analysis.waveformPeaks
        selectedAudioId = clip.id
        persistAndNotify(action: "Add Audio Track")
        statusMessage = flowState == .waitingForAudio || flowState == .scriptReady
            ? "Added \(clip.name) to audio/ — aligning voice to script, scenes retime once (Undo can revert)"
            : "Added audio \(clip.name) to audio/ (timeline unchanged)"
    }

    /// Remove an audio track AND its file (v2.3.1). Deleting only the
    /// layer left the file in audio/, so the folder watch synced it
    /// straight back. Removing the last voiceover returns the project
    /// to waiting-for-audio. Undo restores the layer (not the file).
    public func removeAudioTrack(id: String) {
        guard let track = project.audioTracks.first(where: { $0.id == id }) else { return }
        project.audioTracks.removeAll(where: { $0.id == id })
        audioWaveforms.removeValue(forKey: id)
        if selectedAudioId == id {
            selectedAudioId = project.audioTracks.first?.id
        }
        if let root = projectRootDirectory {
            let fm = FileManager.default
            let fileName = (track.filePath as NSString).lastPathComponent
            if !fileName.isEmpty {
                try? fm.removeItem(at: store.audioDirectory(rootURL: root).appendingPathComponent(fileName))
                if let codes = projectDirectory {
                    try? fm.removeItem(at: codes.appendingPathComponent("public").appendingPathComponent(fileName))
                }
            }
            if track.kind == .voiceover {
                lastSeenVoiceoverPath = nil
                lastSeenVoiceoverSize = -1
                if !project.audioTracks.contains(where: { $0.kind == .voiceover }) {
                    project.composition.flowState = .waitingForAudio
                }
            }
        }
        persistAndNotify(action: "Remove Audio Track")
        statusMessage = "Removed \(track.name) — file deleted from audio/"
    }

    public func updateAudioStartFrame(id: String, startFrame: Int) {
        guard let idx = project.audioTracks.firstIndex(where: { $0.id == id }) else { return }
        project.audioTracks[idx].startFrame = max(0, startFrame)
        persistAndNotify(action: "Move Audio Track", coalesce: true)
    }

    public func updateAudioVolume(id: String, volume: Double) {
        guard let idx = project.audioTracks.firstIndex(where: { $0.id == id }) else { return }
        project.audioTracks[idx].volume = min(1.0, max(0.0, volume))
        persistAndNotify(action: "Audio Volume", coalesce: true)
    }

    public func startRender(outputURL: URL, codec: String = "h264") {
        // Single-file render (IPC): format + quality from the file name
        // suffix if any ("-16x9-4k.mp4"), else the project defaults.
        let name = outputURL.lastPathComponent
        let format = ExportFormat.allCases.first {
            name.contains("-\($0.fileSuffix).") || name.contains("-\($0.fileSuffix)-")
        } ?? project.composition.effectiveExportFormats.first ?? .vertical9x16
        let quality = ExportQuality.allCases.first {
            $0 != .p1080 && name.contains("-\(format.fileSuffix)-\($0.fileSuffix).")
        } ?? project.composition.effectiveExportQuality
        var base = outputURL.deletingPathExtension().lastPathComponent
        if quality != .p1080 {
            base = base.replacingOccurrences(of: "-\(quality.fileSuffix)", with: "")
        }
        base = base.replacingOccurrences(of: "-\(format.fileSuffix)", with: "")
        startRenderQueue(formats: [format], baseName: base, quality: quality,
            outputDirectory: outputURL.deletingLastPathComponent(), codec: codec)
    }

    /// Multi-format export: renders each selected format sequentially
    /// through the same pipeline, outputs named "<base>-16x9.mp4" etc.,
    /// with per-format progress. One failure stops the queue and surfaces
    /// the real error; finished outputs stay listed.
    public func startRenderQueue(formats: [ExportFormat], baseName: String,
                                 quality: ExportQuality? = nil,
                                 outputDirectory: URL? = nil, codec: String = "h264") {
        guard let dir = projectDirectory else { return }
        guard flowState.canRender else {
            statusMessage = "Render locked: finish script, then Add Audio (voiceover) first"
            return
        }
        let queue = ExportFormat.normalized(formats)
        guard !queue.isEmpty else {
            statusMessage = "Select at least one export format"
            return
        }
        let quality = quality ?? project.composition.effectiveExportQuality
        // Remember the selection as the project default for next time.
        project.composition.exportFormats = queue
        project.composition.exportQuality = quality
        project.composition.flowState = .rendering
        persistAndNotify(recordUndo: false)
        showRenderSheet = true
        let total = project.totalDurationFrames
        let compId = project.composition.id
        let snapshot = project
        let outDir = outputDirectory ?? outputsDirectory
            ?? dir.deletingLastPathComponent().appendingPathComponent("outputs")
        renderProgress = RenderProgress(isRendering: true, totalFrames: total,
            phase: "Queued \(queue.count) format(s) at \(quality.displayName): \(queue.map { $0.rawValue }.joined(separator: ", "))",
            queueIndex: 0, queueTotal: queue.count)

        Task {
            var completed: [String] = []
            do {
                for (idx, format) in queue.enumerated() {
                    let outURL = outDir.appendingPathComponent(
                        RemotionProject.outputFileName(base: baseName, format: format, quality: quality))
                    let props = try snapshot.renderPropsData(format: format, quality: quality)
                    _ = try await renderManager.render(
                        projectDirectory: dir,
                        compositionId: compId,
                        outputURL: outURL,
                        codec: codec,
                        propsData: props,
                        width: format.width(quality: quality),
                        height: format.height(quality: quality),
                        totalFrames: total
                    ) { [weak self] prog in
                        Task { @MainActor in
                            guard let self else { return }
                            var p = prog
                            p.queueIndex = idx + 1
                            p.queueTotal = queue.count
                            p.formatLabel = "\(format.rawValue) \(quality.displayName)"
                            p.completedOutputs = completed
                            if p.phase != "Complete" {
                                p.phase = "[\(idx + 1)/\(queue.count) \(format.rawValue) \(quality.displayName)] " + p.phase
                            }
                            self.renderProgress = p
                        }
                    }
                    completed.append(outURL.path)
                }
                self.project.composition.flowState = .done
                self.persistAndNotify(recordUndo: false)
                self.renderProgress = RenderProgress(isRendering: false,
                    renderedFrames: total, totalFrames: total,
                    phase: "Complete — \(completed.count) format(s) exported",
                    outputPath: completed.last,
                    logPath: self.renderProgress.logPath,
                    queueIndex: queue.count, queueTotal: queue.count,
                    completedOutputs: completed)
                self.statusMessage = "Exported \(completed.count) format(s) to \(outDir.path)"
            } catch {
                self.project.composition.flowState = .audioSynced
                self.persistAndNotify(recordUndo: false)
                self.renderProgress.errorMessage = error.localizedDescription
                self.renderProgress.isRendering = false
                self.renderProgress.completedOutputs = completed
            }
        }
    }

    private func analyzeAllAudioTracks() {
        guard let dir = projectDirectory else { return }
        for idx in project.audioTracks.indices {
            let track = project.audioTracks[idx]
            let fileURL = dir.appendingPathComponent("public").appendingPathComponent(track.filePath)
            if FileManager.default.fileExists(atPath: fileURL.path),
               let result = try? analyzer.analyze(url: fileURL) {
                audioWaveforms[track.id] = result.waveformPeaks
                if project.audioTracks[idx].detectedPausesSec.isEmpty {
                    project.audioTracks[idx].detectedPausesSec = result.pauseTimestampsSec
                }
                if project.audioTracks[idx].durationFrames == 0 {
                    project.audioTracks[idx].durationFrames = Int(round(result.durationSeconds * Double(project.composition.fps)))
                }
            }
        }
        undoStack.silentlyUpdate(to: currentSnapshot)
    }

    private func startIPC() {
        let server = IPCServer { [weak self] cmd in
            await MainActor.run {
                guard let self else { return IPCResponse(ok: false, message: "App deallocated") }
                return self.handleIPCCommand(cmd)
            }
        }
        try? server.start()
        self.ipcServer = server
    }

    private func handleIPCCommand(_ cmd: IPCCommand) -> IPCResponse {
        switch cmd.action {
        case "ping":
            return IPCResponse(ok: true, message: "RemotionEditorApp alive")
        case "get_state":
            let encoder = JSONEncoder()
            if let data = try? encoder.encode(project),
               let jsonVal = try? JSONDecoder().decode(JSONValue.self, from: data) {
                return IPCResponse(ok: true, message: "OK", data: [
                    "project": jsonVal,
                    "projectDirectory": .string(projectDirectory?.path ?? ""),
                    "currentFrame": .number(Double(currentFrame))
                ])
            }
            return IPCResponse(ok: false, message: "Encode error")
        case "get_selection":
            if let sel = activeSelection,
               let data = try? JSONEncoder().encode(sel),
               let jsonVal = try? JSONDecoder().decode(JSONValue.self, from: data) {
                return IPCResponse(ok: true, message: "OK", data: ["selection": jsonVal])
            }
            return IPCResponse(ok: false, message: "No area currently selected on canvas")
        case "open_project":
            if let path = cmd.payload?["path"]?.stringValue {
                do {
                    try openProject(at: URL(fileURLWithPath: path))
                    return IPCResponse(ok: true, message: "Opened \(path)")
                } catch {
                    return IPCResponse(ok: false, message: error.localizedDescription)
                }
            }
            return IPCResponse(ok: false, message: "Missing path")
        case "reload_from_disk":
            if let dir = projectDirectory {
                _ = store.rebuildPlayerBundleIfNeeded(codesURL: dir, force: false)
                try? openProject(at: dir)
                return IPCResponse(ok: true, message: "Reloaded project & preview from disk")
            }
            return IPCResponse(ok: false, message: "No open project")
        case "rebuild_preview":
            rebuildAndReloadPreview()
            return IPCResponse(ok: true, message: "Rebuilding preview bundle")
        case "seek":
            if let frame = cmd.payload?["frame"]?.doubleValue {
                currentFrame = max(0, min(project.totalDurationFrames - 1, Int(frame)))
                isPlaying = false
                return IPCResponse(ok: true, message: "Seeked to frame \(currentFrame)")
            }
            return IPCResponse(ok: false, message: "Missing frame")
        case "sync_audio":
            // Removed in v1.9.0: a manual sync click could scramble a
            // hand-tuned timeline. Audio is added via Add Audio; the
            // first sync happens automatically while waiting for audio.
            return IPCResponse(ok: false, message: "sync_audio removed — add audio in the app (Add Audio); first sync is automatic while waiting for audio")
        case "render":
            if let outPath = cmd.payload?["outputPath"]?.stringValue {
                startRender(outputURL: URL(fileURLWithPath: outPath))
                return IPCResponse(ok: true, message: "Render started to \(outPath)")
            }
            return IPCResponse(ok: false, message: "Missing outputPath")
        default:
            return IPCResponse(ok: false, message: "Unknown action: \(cmd.action)")
        }
    }
}
