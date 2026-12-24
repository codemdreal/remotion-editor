# Remotion Studio Mac — Architecture & AI Developer Guide

This document explains how **Remotion Studio Mac** (`remotion-editor`) works so any AI agent or developer can understand the codebase and continue development from the current stage.

---

## 1. Overview & Targets (`Package.swift`)

The project is a Swift Package Manager (`Package.swift`) workspace with three targets:

1. **`SharedCore`** (`Sources/SharedCore/`)
   - **`ProjectModel.swift`**: Core `Codable` data models (`RemotionProject`, `CompositionSettings`, `SceneClip`, `AudioClip`, `TransitionSpec`, `SceneType`, `VideoLanguage`, `LanguageAllocation`, `CustomTemplateInfo`, `CanvasAreaSelection`).
     - *Important invariant*: `SceneClip.id` and `AudioClip.id` are `String` (not `UUID`), and `SceneType` is a `RawRepresentable` struct so externally generated projects (with custom scene names like `"BinanceIntroScene"` or human-readable IDs like `"scene-01-intro"`) decode without failing.
   - **`ProjectStore.swift`**: Reads/writes `project.remotion.json` and syncs `src/projectData.json`. Scaffolds new workspaces (`codes/`, `outputs/`, `sample/`, `scripts/`, `.mcp.json`, `AGENTS.md`, `README.md`), manages reusable templates (`listTemplates`, `saveAsTemplate`), and runs `esbuild` (`rebuildPlayerBundleIfNeeded`) to bundle `src/PlayerHost.tsx` → `public/player.js`.
   - **`ScriptGenerator.swift`**: Generates paired voiceover scripts in `scripts/`:
     - `voiceover-script-with-timestamps.txt` (`[MM:SS - MM:SS]` aligned to `targetDurationSeconds`)
     - `voiceover-script-clean.txt` (pure spoken text without timestamps or labels for external TTS)
     - Supports 21+ major languages (including Bangla `bn`) with proportional `LanguageAllocation` ratios.
   - **`AudioAnalyzer.swift`**: Analyzes imported audio tracks for waveform peaks, duration, and speech pause timestamps.
   - **`RenderManager.swift`**: Invokes `npx remotion render` using `/Applications/Google Chrome.app/Contents/MacOS/Google Chrome` and streams frame progress.
   - **`IPCBridge.swift`**: Local TCP/socket IPC bridge between `RemotionEditorMCP` and the running `RemotionEditorApp` GUI.

2. **`RemotionEditorApp`** (`Sources/RemotionEditorApp/`)
   - **`App.swift` & `WorkspaceView.swift`**: Main macOS SwiftUI app window, menu commands, and 3-pane NLE layout (`AssetSidebarView`, `PreviewCanvasView`, `InspectorView`, `TimelineView`).
   - **`EditorViewModel.swift`**: Central `@MainActor` state manager.
     - Tracks `projectDirectory` (`codes/`), `projectRootDirectory`, `outputsDirectory`, `sampleDirectory`, `recentProjects`, and `availableTemplates`.
     - Runs a 1.5s `diskWatchTimer` (`checkExternalDiskChanges()`) that detects external edits to `project.remotion.json`, `src/projectData.json`, and `src/*.{ts,tsx,json,css}`, automatically re-bundling `public/player.js` and reloading the timeline/canvas.
   - **`Bridge/PlayerBridge.swift`**: `WKWebView` wrapper loading `public/player.html` + `public/player.js` (`@remotion/player`). Sends `window.updateProject`, `window.seekToFrame`, `window.setPlaying`, `window.setInteractionMode`, and receives `playerReady`, `elementMoved`, and `areaSelected` events.
   - **`Views/WelcomeView.swift`**: Launch screen with **Create New Video Project**, **Open Existing Project...**, and **Recent & Workspace Projects** list.
   - **`Views/NewProjectSheet.swift`**: Project creation modal with template picker, aspect ratio/resolution/fps, target duration, brand quick-start, and multi-language + ratio auto-script options.
   - **`Views/RenderQueueSheet.swift`**: Render progress modal with **Save as Reusable Template** upon completion.

3. **`RemotionEditorMCP`** (`Sources/RemotionEditorMCP/main.swift`)
   - Stdio MCP server (`.build/release/remotion-editor-mcp`) exposing tools to AI agents:
     - `create_project_from_template`, `open_project`, `get_project_state`, `list_scene_types`, `add_scene`, `update_scene`, `delete_scene`, `update_brand_props`, `import_audio`, `sync_scenes_to_audio`, `get_selected_area`, `rebuild_preview`, `seek_preview`, `save_as_template`, `render_video`.

---

## 2. Templates (`Templates/`)

- **`Templates/BlankVideoTemplate/`**: Clean starter (0 scenes) used for blank projects.
- **`Templates/SaasPromoTemplate/`**: 10-scene SaaS promo starter.
- Custom templates saved via **Save as Template** are stored in `Templates/<TemplateName>/` (symlinking `node_modules` to `BlankVideoTemplate/node_modules`).

---

## 3. Build, Install & Verify

```bash
# 1. Build release binaries (RemotionEditorApp + remotion-editor-mcp)
swift build -c release

# 2. Package & install /Applications/Remotion Studio.app
cp -f .build/release/RemotionEditorApp RemotionEditor.app/Contents/MacOS/RemotionEditorApp
codesign --force --deep --sign - RemotionEditor.app
rm -rf "/Applications/Remotion Studio.app"
cp -R RemotionEditor.app "/Applications/Remotion Studio.app"
codesign --force --deep --sign - "/Applications/Remotion Studio.app"
```

---

## 4. Current Stage

- Release build (`swift build -c release`) compiles cleanly.
- `Remotion Studio.app` is installed in `/Applications/Remotion Studio.app` and `remotion-editor-mcp` is at `.build/release/remotion-editor-mcp`.
- External project decoding (`String` IDs, custom `SceneType`s), live disk-watcher sync, **Save as Template**, and **Multi-Language Auto-Script Generation** are all implemented and verified.
