# Remotion Studio Mac — Architecture & AI Developer Guide

This document explains how **Remotion Studio Mac** (`remotion-editor`) works internally so any AI agent or developer can understand the codebase, data flow, and invariants, and continue development from the current stage.

---

## 1. Repository Layout

```
remotion-editor/
├── Package.swift                 # SwiftPM manifest (SharedCore, RemotionEditorApp, RemotionEditorMCP)
├── Sources/
│   ├── SharedCore/               # Shared models, project store, script generator, audio, render, IPC
│   ├── RemotionEditorApp/        # Native macOS SwiftUI NLE app
│   └── RemotionEditorMCP/        # Stdio MCP server for AI agents
├── Templates/
│   ├── BlankVideoTemplate/       # Clean 0-scene starter (holds shared node_modules)
│   ├── SaasPromoTemplate/        # 10-scene SaaS promo starter
│   └── <CustomTemplates>/        # User-saved templates via "Save as Template"
├── Resources/                    # AppIcon.iconset & AppIcon-1024.png
├── RemotionEditor.app/           # macOS .app bundle template
├── README.md                     # Setup & MCP usage guide
└── AGENTS.md                     # This file
```

---

## 2. Targets & Core Modules (`Package.swift`)

### A. `SharedCore` (`Sources/SharedCore/`)
- **`ProjectModel.swift`**:
  - `RemotionProject`: Root manifest (`projectName`, `composition: CompositionSettings`, `scenes: [SceneClip]`, `audioTracks: [AudioClip]`).
  - `CompositionSettings`: `id` (`"MainVideo"`), `width`, `height`, `fps`, `targetDurationSeconds`, `brandName`, `websiteUrl`, `headlineTag`, `ctaText`, `primaryColor`, `darkBgColor`, `lightBgColor`, `autoWriteScript`, `scriptTopic`, `languages: [LanguageAllocation]`.
  - `SceneClip`: `id: String`, `type: SceneType`, `title: String`, `durationFrames: Int`, `transitionIn: TransitionSpec`, `props: [String: JSONValue]`, `elementOffsets: [String: ElementOffset]`.
  - `AudioClip`: `id: String`, `label: String`, `filePath: String` (relative to `codes/public/`), `startFrame: Int`, `durationFrames: Int`, `volume: Double`, `detectedPausesSec: [Double]`.
  - **Critical Invariants**:
    - `SceneClip.id` and `AudioClip.id` are `String` (not `UUID`), and `SceneType` is a `RawRepresentable` struct. Externally generated projects (e.g. with `"scene-01-intro"` or `"BinanceIntroScene"`) decode cleanly.
    - All `init(from:)` decoders use `decodeIfPresent` with safe defaults so partial manifests never fail to open.
- **`ProjectStore.swift`**:
  - `resolveDirectories(from:)`: Accepts either a project root (`<root>/`) or `<root>/codes/` and resolves `(rootURL, codesURL, outputsURL, sampleURL)`.
  - `load(from:)` / `save(_:to:)`: Reads/writes `codes/project.remotion.json` and mirrors it to `codes/src/projectData.json`. If `src/projectData.json` was updated externally more recently than `project.remotion.json` (>1s), `load(from:)` honors `src/projectData.json`.
  - `createStructuredProject(...)`: `templateMode` .template|.fromSample (manifest `composition.templateMode/templateName`); fromSample scaffolds only the minimal blank player host, zero scenes, optional sample file copied into `sample/`, generated AGENTS.md orders sample analysis first. Scaffolds `<root>/` with `codes/`, `outputs/`, `sample/` (style reference only, never ship its branding), `assets/` (logo/images/clips to USE; `assets/logo.*` auto-sets `composition.logoPath` and replaces sample logo), `scripts/`, `audio/`, `.mcp.json`, `AGENTS.md`, and `README.md`. `ProjectAssets.swift` lists/detects/syncs assets to `codes/public/assets/` on rebuild for `staticFile("assets/...")`; templates render logo via `BrandLogo` component.
  - `listTemplates(templatesRoot:)` & `saveAsTemplate(from:templatesRoot:templateName:)`: Lists and saves reusable templates in `Templates/`, symlinking `node_modules` to `Templates/BlankVideoTemplate/node_modules`.
  - `rebuildPlayerBundleIfNeeded(codesURL:force:)`: Runs `codes/node_modules/.bin/esbuild src/PlayerHost.tsx --bundle --outfile=public/player.js --platform=browser --jsx=automatic --minify` whenever any `.ts/.tsx/.json/.css` in `src/` is newer than `public/player.js`.
- **`Workflow.swift`**: Audio-first flow — `ScriptSource` (user/ai), `ProjectFlowState` (`scriptReady → waitingForAudio → audioSynced → rendering → done`, render gated on `canRender`), `SceneRetiming` (scene durations derived from real audio pauses), `SfxPlanner` (Whoosh 1/3 volume on cuts, Tick on counters, Sting on end card; Pop is not representable), `ScriptBeats` (user/edited script → timed beats). `ProjectStore.saveEditedScript` regenerates timestamps and forces re-sync after post-sync edits; `syncProjectToVoiceover` is the one place scene timing becomes final.
- **`ScriptGenerator.swift`** + **`ScriptExpression.swift`** (v2.0.0):
  - Generates FOUR files in `<root>/scripts/` (storyboard added v2.5.0, see below):
    - `voiceover-script-with-timestamps.txt`: `[MM:SS - MM:SS]` beats proportioned to `targetDurationSeconds` and `languages` ratios.
    - `voiceover-script-clean.txt`: Plain spoken text, no timestamps (editable source of truth).
    - `voiceover-script-expression-elevenlabs.txt`: Same plain text + ElevenLabs v3 `[expression]` audio tags before the sentence/phrase they colour, NO timestamps. `ScriptExpression.expressionScript(fromCleanScript:)` derives it; `saveEditedScriptDetailed` regenerates it on plain edits UNLESS hand-edited (`isAutoGenerated` word check) — then preserved + reported. Script view: 3 tabs + Copy for ElevenLabs; MCP `get_script`/`set_script` `version` param.
  - Supports 21+ major languages (`VideoLanguage.allMajor`), including Bangla (`bn` / `বাংলা`).
- **`AudioAnalyzer.swift`**: Uses `AVFoundation` to compute waveform peaks, duration, and speech pause timestamps (`detectedPausesSec`).
- **Token economy (v2.2.0)**: generated AGENTS.md carries `ProjectStore.tokenEconomySection` (batch edits, /compact between phases, sample once -> style.md, never read node_modules/player.js/package-lock/outputs, diff edits, capped logs); scaffold writes root `.gitignore` (`ProjectStore.projectGitignore`); generated README deduped to settings + AGENTS pointer. alignment.json compact JSON + sentences-only `alignment-summary.json` (`AlignmentSummary`); MCP `get_alignment` sentences default / level=words+sentenceIndex / level=full, `get_project_state` summary default / full=true. Existing projects migrated once in `ensureAlignmentInstruction`.
- **Whisper alignment (v2.1.0)**: `WhisperAlignment.swift` — BOTH levels always: `alignment.json` (project root + `audio/` copy) holds sentences {text,start,end} each with words[{word,start,end}]. Script is truth: `ForcedAlignment` (token edit-distance) maps Whisper timings onto script sentences, misheard words keep script spelling/sentence; unmatched words interpolate. `SentenceSceneRetiming` cuts ONLY on sentence starts (group whole sentences; extra scenes split a sentence at a word start). `WhisperEngine`: ggml-small (~460 MB) auto-downloads once to `~/Library/Application Support/RemotionStudio/whisper/` (progress+cancel banner), CLI from support folder/Homebrew or auto `brew install whisper-cpp`; official whisper.cpp releases ship no reliable mac CLI binary, hence brew route; any failure = pause-sync fallback + clear status, never silent. Audio converted to 16kHz mono WAV via AVFoundation; `-ojf` JSON token offsets parsed, sub-words merged. App: folder-watch sync auto-starts alignment (undo step "Align Scenes to Voice"); generated AGENTS.md + `ensureAlignmentInstruction` (existing projects) order code editor to read alignment.json when told "video create করো". MCP `align_audio`/`get_alignment`; check/wait align after sync.
- **Audio is the truth: storyboard + scene count from audio (v2.5.0)**: `AudioFirstPlanning.swift` — `ScriptDurationEstimate` (~145 wpm, info only, never blocks/trims), `SceneCountSuggestion` (round(audio/targetSceneSec), default 6s, Inspector 4/6/8s, `composition.targetSceneSeconds` nil = 6 legacy; approximate, whole-sentence groups via `sentenceGroups`), `Storyboard` (fourth script file `scripts/visual-script-storyboard.txt`: DRAFT before audio with TODO visuals, bound FINAL to real sentence times in `applyAlignment` preserving agent text verbatim; unparseable = regenerated bound; >10s scene gets sub-visual warning). NEVER cut/shorten voiceover to hit a target (90s asked, ~3min delivered is normal) and NEVER force an exact scene count or delete agent-built scenes to hit the suggestion — surface the mismatch (status/Inspector/MCP note) instead. No-scene projects get ~suggested scenes on pause-sync and alignment. `readScripts` returns visual (draft derived on the fly for old projects); script save regenerates storyboard only while untouched auto-draft, else preserved + reported (like expression). MCP 1.6.0: `get_script`/`set_script` version=visual, `targetSceneSeconds` create/update, state carries estimate/audioSec/suggestedScenes. Generated AGENTS.md + `ensureAlignmentInstruction` migration carry the rules. **Final script (v2.5.0)**: user edits inside ElevenLabs -> paste final text back (Script editor custom popup / MCP set_script version=final) -> `ProjectStore.applyFinalScript` strips tags (`FinalScript.cleanText`), regenerates clean+timed, storyboard marked re-bind + waitingForAudio ONLY when words changed (tag-only = alignment unaffected). `VoiceAlignment.matchQuality` (nil legacy) from `ForcedAlignment.alignWithQuality`; <0.75 warns final script may differ (app status + MCP note + get_alignment header).
- **4K presets + export quality (v2.4.0)**: `VideoAspectPreset` has a 4K case per ratio (9:16 2160x3840, 16:9 3840x2160, 1:1 2160x2160, 4:5 2160x2700; raw values `9:16_4k` etc., old raw values unchanged). `ExportQuality` (720p/1080p/4k) scales every `ExportFormat` base size (720p = 2/3, 4K = 2x, even numbers); persisted as `composition.exportQuality` (nil = 1080p legacy default). Export sheet + Inspector segmented picker; Inspector format-preset buttons list every ratio at 1080p and 4K and set the matching quality. `renderPropsData(format:quality:)` + `--width/--height` carry scaled dims; non-1080p outputs get a `-4k`/`-720p` suffix (`outputFileName(base:format:quality:)`), 1080p keeps legacy names. `ExportFormat.matching` matches by ratio so 4K/720p sizes resolve. MCP 1.5.0: `exportQuality` on create/update_brand_props, `quality` on render_video; a 4K aspectPreset defaults export quality to 4K.
- **Balanced sync cuts (v2.4.0 bugfix)**: `BalancedCuts` (Workflow.swift) is the one cut selector for pause-sync (`SceneRetiming`) and the sentence-sync sanity guard (`SentenceSceneRetiming`). NEVER go back to greedy first-pause cuts: TTS audio with a late first detected pause made scene 1 huge and squeezed the rest (Md Real, 2026-12-31). Each boundary starts from its ideal (proportional to original durations; equal split for the sentence guard), snaps to the nearest candidate within max(0.6x average, 2s), and every scene is capped at 2.5x the average length; no sane candidate = the ideal itself. Regression tests: late-first-pause, even-pauses, clustered-late sentence starts.
- **Multi-format export + brand end card (v1.7.0)**: `ExportFormat` (16:9 1920x1080, 9:16 1080x1920, 1:1, 4:5 1080x1350) in ProjectModel; `composition.exportFormats` (nil = derive from size) + `composition.brandEndCardEnabled` (nil = on). Export sheet checkboxes render sequentially via `EditorViewModel.startRenderQueue`, outputs `<base>-16x9.mp4` etc., per-format progress in `RenderProgress` (queueIndex/queueTotal/formatLabel/completedOutputs). `RenderManager.render` accepts `propsData` (written to outputs/.render-props.json, `--props`) + `--width/--height`; `RemotionProject.renderPropsData(format:)` overrides composition width/height so calculateMetadata/responsive layout adapt. End card off: `renderableScenes` + both templates' DynamicComposition/Root filter `pricing_cta` scenes. MCP: `exportFormats`/`brandEndCardEnabled` on create/update, `formats` on render_video. Generated AGENTS.md carries responsive + per-format safe-zone guidance and the end-card rule.
- **Undo/redo (v1.8.0)**: `UndoStack.swift` (SharedCore, tested) — session-only snapshot stack (cap 50) over `EditorSnapshot` (manifest + clean script). Every edit funnels through `EditorViewModel.persistAndNotify(action:coalesce:recordUndo:)`; drag/typing bursts coalesce within 1s by label. Render flow-state writes and audio-analysis backfill use silent baseline updates, never undo steps. External disk reload / project open resets history. Toolbar buttons + Edit menu Cmd+Z/Cmd+Shift+Z with action labels; text fields keep their own undo while typing.
- **Save / Add Audio / no Sync button (v1.9.0)**: `ProjectSaveStatus` (SharedCore, tested) drives the toolbar dot + "Saved/Autosaved HH:mm:ss" label; `persistAndNotify` autosaves and records status (failure = unsaved + message), `EditorViewModel.saveProject()` (toolbar + Cmd+S) flushes manifest+script. The manual **Sync Audio button/action is removed** (toolbar, inspector, IPC `sync_audio` returns an error) — it could scramble a hand-tuned timeline; only the folder-watch first sync while `waitingForAudio` retimes, and it is an undo step. **Add Audio** (`importAudio(from:replacingTrackId:)`, `AudioImport` extension check) copies mp3/wav/m4a into project `audio/` + `codes/public/`, waveform track, drag-drop on sidebar audio section, per-track Replace/Remove; adding audio to an already-synced project never retimes.
- **`RenderManager.swift`** (v1.6.0): resolves node via Homebrew//usr/local/nvm/volta/fnm/login-shell (GUI apps do not inherit Terminal PATH), runs the LOCAL `node_modules/@remotion/cli/remotion-cli.js` directly with node — never `npx` (interactive install prompt hangs at 0 frames when node_modules is missing; auto `npm install` instead). Termination handler installed before launch (fast-failing process must never hang the UI), stdin=/dev/null, CI=true, 180s no-output watchdog, full log at `outputs/render.log`, real error surfaced in UI. App bundle MUST include `Resources/Info.plist` (bundle id com.digi5.remotionstudio + folder usage descriptions) or TCC privacy prompts repeat every rebuild.
- **`IPCBridge.swift`**: Local TCP/socket IPC server/client (`IPCServer`, `IPCClient`) allowing `RemotionEditorMCP` to command the running `RemotionEditorApp` GUI.

### B. `RemotionEditorApp` (`Sources/RemotionEditorApp/`)
- **`App.swift` & `WorkspaceView.swift`**: 3-pane NLE layout (`AssetSidebarView`, `PreviewCanvasView`, `InspectorView`, `TimelineView`) + `WelcomeView` when no project is open. **Responsive toolbar (v2.0.1)**: `ToolbarMode` (SharedCore, tested) picks full/compact/iconOnly from window width (full >=1580, compact >=1150); fixed 52pt height, every toolbar text single-line tail-truncated + buttons `fixedSize` — NEVER let the project name/state pill wrap vertically at small widths (Md Real screenshot 2026-12-24). Compact/iconOnly: New/Open/Antigravity/Refresh in More menu, Script/Add Audio icon-only, topic+save-status text hidden (dot+tooltip), iconOnly also Save+pill icon-only, Export always labelled. Window min 1024x680, sidebar min 200, inspector min 230. No autosave-every-edit setting — he explicitly declined it 2026-12-24, do not add.
- **`EditorViewModel.swift`**:
  - Central `@MainActor` observable state.
  - `diskWatchTimer` (1.5s interval) calls `checkExternalDiskChanges()` to detect external edits to `project.remotion.json`, `src/projectData.json`, or `src/*.{ts,tsx,json,css}`, re-bundling `public/player.js` and incrementing `projectRevision` + `webReloadTick`.
  - Handles IPC commands: `ping`, `get_state`, `get_selection`, `open_project`, `reload_from_disk`, `rebuild_preview`, `seek`, `render` (`sync_audio` removed v1.9.0, returns error).
- **`Bridge/PlayerBridge.swift`**:
  - `WKWebView` loading `codes/public/player.html` (which loads `public/player.js` with `@remotion/player`).
  - Swift → JS: `window.updateProject(json)`, `window.seekToFrame(frame)`, `window.setPlaying(bool)`, `window.setInteractionMode('drag'|'select')`, `window.clearSelection()`.
  - JS → Swift (`window.webkit.messageHandlers.remotionBridge.postMessage`): `playerReady`, `frameUpdate`, `playbackState`, `playerError`, `elementMoved`, `areaSelected` (writes `codes/selection.remotion.json`).
  - **Playback invariants (v1.7.1 playhead freeze)**: `mediaTypesRequiringUserActionForPlayback = []` (Swift-commanded play is not a page user gesture; default policy blocks the player's audio and Remotion's clock never advances). Every JS command is stored as pending in PlayerHost (`__PENDING_PLAYING__` etc.) so nothing is dropped before React mounts; PlayerHost keeps a desired-playing state and reconciles against `player.isPlaying()` every 300ms; listeners attach via callback ref, never once-in-effect. Swift side: `PlaybackWatchdog` (SharedCore) retries play if the frame does not advance for 1s, then resyncs UI to paused with a status message — never a silent frozen playhead. `src/PlayerHost.tsx` is app-owned: rebuild refreshes it from `Templates/shared/` (`PlayerHostSync`, opt out with a `custom-player-host` comment) so bridge fixes reach existing projects.

### C. `RemotionEditorMCP` (`Sources/RemotionEditorMCP/main.swift`)
- Stdio JSON-RPC MCP server exposing:
  - `create_project_from_template` (mode=template|fromSample — fromSample = NO template, AI analyses sample/ and builds from scratch; samplePath; scriptSource/sfxEnabled/userScript), `open_project`, `get_project_state` (flow state + canRender), `set_script`, `get_script`, `check_audio`, `wait_for_audio`, `align_audio`, `get_alignment`, `list_assets`, `list_sample`, `list_scene_types`, `add_scene`, `update_scene`, `delete_scene`, `update_brand_props`, `import_audio`, `sync_scenes_to_audio`, `get_selected_area`, `rebuild_preview`, `seek_preview`, `save_as_template`, `render_video` (refused before audioSynced).

---

## 3. Build, Install & Verify

```bash
# 1. Install template dependencies (once)
cd Templates/BlankVideoTemplate && npm install && cd ../..

# 2. Build release binaries
swift build -c release

# 3. Package, sign & install /Applications/Remotion Studio.app
cp -f .build/release/RemotionEditorApp RemotionEditor.app/Contents/MacOS/RemotionEditorApp
codesign --force --deep --sign - RemotionEditor.app
rm -rf "/Applications/Remotion Studio.app"
cp -R RemotionEditor.app "/Applications/Remotion Studio.app"
codesign --force --deep --sign - "/Applications/Remotion Studio.app"
```

---

## 4. Key Gotchas for Future Development
- **Preview vs Render Color/Code Parity**: `Remotion Studio.app` renders the timeline preview via `codes/public/player.js`, whereas `npx remotion render` compiles `codes/src/` directly. Always ensure `rebuildPlayerBundleIfNeeded` runs after `src/` edits.
- **Chrome Requirement**: Remotion rendering requires Google Chrome at `/Applications/Google Chrome.app/Contents/MacOS/Google Chrome`.
- **Sandboxed / Release Binary**: `RemotionEditorMCP` is invoked at `.build/release/remotion-editor-mcp` by `.mcp.json` in generated projects. Rebuild `swift build -c release` after any `SharedCore` or `RemotionEditorMCP` changes.
