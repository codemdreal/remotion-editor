import SwiftUI
import AppKit
import SharedCore

public struct WorkspaceView: View {
    @ObservedObject var viewModel: EditorViewModel
    @State private var showAudioImporter = false

    public var body: some View {
        Group {
            if viewModel.hasOpenProject {
                editorWorkspace
                    // Sensible floor: below this the 3 panes + timeline
                    // stop being usable. The toolbar itself adapts well
                    // before this (see ToolbarMode).
                    .frame(minWidth: 1024, minHeight: 680)
            } else {
                WelcomeView(viewModel: viewModel)
            }
        }
        .sheet(isPresented: $viewModel.showRenderSheet) {
            RenderQueueSheet(viewModel: viewModel)
        }
        .sheet(isPresented: $viewModel.showNewProjectSheet) {
            NewProjectSheet(viewModel: viewModel)
        }
        .sheet(isPresented: $viewModel.showScriptEditor) {
            ScriptEditorView(viewModel: viewModel)
        }
        .fileImporter(
            isPresented: $showAudioImporter,
            allowedContentTypes: [.audio, .wav, .mp3, .mpeg4Audio],
            allowsMultipleSelection: false
        ) { result in
            if case .success(let urls) = result, let url = urls.first {
                viewModel.importAudio(from: url)
            }
        }
    }

    private var editorWorkspace: some View {
        VStack(spacing: 0) {
            topToolbar

            if viewModel.flowState == .waitingForAudio || viewModel.flowState == .scriptReady {
                WaitingForAudioBanner(viewModel: viewModel)
            }

            if let staleNote = viewModel.alignmentStaleNote {
                StaleAlignmentBanner(viewModel: viewModel, note: staleNote)
            }

            if viewModel.alignmentProgress != .idle {
                AlignmentBanner(viewModel: viewModel)
            }

            Divider()

            // Main 3-Pane NLE Area. HSplitView dividers stay draggable;
            // sidebar/inspector minimums are small enough that the
            // preview keeps usable room at the window floor.
            HSplitView {
                AssetSidebarView(viewModel: viewModel)
                PreviewCanvasView(viewModel: viewModel)
                InspectorView(viewModel: viewModel)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Divider()

            // Bottom Multi-Track Timeline
            TimelineView(viewModel: viewModel)
        }
    }

    // MARK: - Responsive top toolbar (v2.0.1)
    //
    // Fixed height, nothing ever wraps: texts are single-line with tail
    // truncation, buttons keep their intrinsic size, and as the window
    // narrows we shed labels / move secondary actions into a More menu
    // (ToolbarMode) instead of letting SwiftUI compress the project name
    // and state pill into vertical ribbons.

    private var topToolbar: some View {
        GeometryReader { geo in
            toolbarContent(mode: ToolbarMode.mode(forWidth: geo.size.width))
                .frame(width: geo.size.width, height: 52)
        }
        .frame(height: 52)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    @ViewBuilder
    private func toolbarContent(mode: ToolbarMode) -> some View {
        HStack(spacing: 10) {
            Button {
                viewModel.closeProject()
            } label: {
                Image(systemName: "house")
            }
            .help("Back to Welcome / Switch Project")

            HStack(spacing: 4) {
                Button {
                    viewModel.undo()
                } label: {
                    Image(systemName: "arrow.uturn.backward")
                }
                .disabled(!viewModel.canUndo)
                .help(viewModel.undoActionLabel.map { "Undo \($0) (Cmd+Z)" } ?? "Nothing to undo")

                Button {
                    viewModel.redo()
                } label: {
                    Image(systemName: "arrow.uturn.forward")
                }
                .disabled(!viewModel.canRedo)
                .help(viewModel.redoActionLabel.map { "Redo \($0) (Cmd+Shift+Z)" } ?? "Nothing to redo")
            }
            .fixedSize()

            Button {
                viewModel.saveProject()
            } label: {
                if mode.saveShowsLabel {
                    Label("Save", systemImage: "square.and.arrow.down")
                } else {
                    Image(systemName: "square.and.arrow.down")
                }
            }
            .fixedSize()
            .help("Save project (Cmd+S) — manifest, scenes and script")

            HStack(spacing: 8) {
                Image(systemName: "bolt.circle.fill")
                    .font(.title2)
                    .foregroundStyle(.green)
                Text(viewModel.project.projectName)
                    .font(.headline)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: mode.projectNameMaxWidth, alignment: .leading)
                    .help(viewModel.project.projectName)
                FlowStatePill(state: viewModel.flowState, showsText: mode.pillShowsText)
                HStack(spacing: 4) {
                    Circle()
                        .fill(viewModel.hasUnsavedChanges ? Color.orange : Color.green)
                        .frame(width: 7, height: 7)
                    if mode.showsTopicAndSaveText {
                        Text(viewModel.saveStatusLabel)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .fixedSize()
                    }
                }
                .help(viewModel.hasUnsavedChanges
                      ? "Unsaved changes — press Cmd+S to save"
                      : "All changes saved (edits autosave; Cmd+S saves script too)")
                if mode.showsTopicAndSaveText,
                   let topic = viewModel.project.composition.effectiveScriptTopic {
                    Label(topic, systemImage: "text.quote")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(maxWidth: 180, alignment: .leading)
                        .help("Script topic: \(topic)")
                }
            }
            .layoutPriority(1)

            Spacer(minLength: 8)

            if mode == .full {
                newVideoButton
                openProjectButton
                antigravityButton
                refreshButton
            } else {
                overflowMenu
            }

            Button {
                viewModel.showScriptEditor = true
            } label: {
                if mode.secondaryShowsLabel {
                    Label("Script", systemImage: "doc.text")
                } else {
                    Image(systemName: "doc.text")
                }
            }
            .fixedSize()
            .help("View and edit the voiceover script")

            Button {
                showAudioImporter = true
            } label: {
                if mode.secondaryShowsLabel {
                    Label("Add Audio", systemImage: "waveform.badge.plus")
                } else {
                    Image(systemName: "waveform.badge.plus")
                }
            }
            .fixedSize()
            .help("Add generated voiceover/audio (mp3/wav/m4a) — copied into the project audio/ folder")

            Button {
                // Fresh export: clear any previous run's result, then
                // pick formats (16:9 / 9:16 / 1:1 / 4:5) in the sheet.
                viewModel.renderProgress = RenderProgress()
                viewModel.showRenderSheet = true
            } label: {
                Label("Export MP4", systemImage: "square.and.arrow.up")
                    .lineLimit(1)
            }
            .buttonStyle(.borderedProminent)
            .tint(.green)
            .fixedSize()
            .disabled(!viewModel.flowState.canRender)
            .help(viewModel.flowState.canRender
                  ? "Multi-format export: 16:9, 9:16, 1:1, 4:5"
                  : "Locked until voiceover audio is added (audio is the master clock)")
        }
        .padding(.horizontal, 16)
    }

    /// Secondary actions when the window is too narrow for their labels.
    private var overflowMenu: some View {
        Menu {
            Button {
                viewModel.showNewProjectSheet = true
            } label: {
                Label("New Video", systemImage: "plus.rectangle.on.folder")
            }
            Button {
                openProjectPanel()
            } label: {
                Label("Open Project", systemImage: "folder")
            }
            Button {
                viewModel.openInAntigravityIDE()
            } label: {
                Label("Open in Antigravity", systemImage: "chevron.left.forwardslash.chevron.right")
            }
            Button {
                viewModel.rebuildAndReloadPreview()
            } label: {
                Label("Refresh Preview", systemImage: "arrow.clockwise")
            }
        } label: {
            Image(systemName: "ellipsis.circle")
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help("More: New Video, Open Project, Open in Antigravity, Refresh Preview")
    }

    private var newVideoButton: some View {
        Button {
            viewModel.showNewProjectSheet = true
        } label: {
            Label("New Video", systemImage: "plus.rectangle.on.folder")
                .lineLimit(1)
        }
        .fixedSize()
        .help("Create a new video project")
    }

    private var openProjectButton: some View {
        Button {
            openProjectPanel()
        } label: {
            Label("Open Project", systemImage: "folder")
                .lineLimit(1)
        }
        .fixedSize()
        .help("Open an existing Remotion project")
    }

    private var antigravityButton: some View {
        Button {
            viewModel.openInAntigravityIDE()
        } label: {
            Label("Open in Antigravity", systemImage: "chevron.left.forwardslash.chevron.right")
                .lineLimit(1)
        }
        .fixedSize()
        .help("Open project workspace in Antigravity IDE")
    }

    private var refreshButton: some View {
        Button {
            viewModel.rebuildAndReloadPreview()
        } label: {
            Label("Refresh Preview", systemImage: "arrow.clockwise")
                .lineLimit(1)
        }
        .fixedSize()
        .help("Re-bundle codes/src into preview so timeline colors & animations match rendered MP4")
    }

    private func openProjectPanel() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.directoryURL = AppPaths.defaultProjectsURL
        panel.prompt = "Open Remotion Project"
        if panel.runModal() == .OK, let url = panel.url {
            try? viewModel.openProject(at: url)
        }
    }

}

// MARK: - Stale alignment banner (v2.5.2)

/// Flat solid orange banner shown when the script changed after audio
/// sync (alignment.json bound to old sentences). One prominent button
/// re-syncs + re-aligns; without it the user had no recovery in the app
/// once the waiting-for-audio banner (old Sync Now home) disappeared.
private struct StaleAlignmentBanner: View {
    @ObservedObject var viewModel: EditorViewModel
    let note: String

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.title3)
                .foregroundStyle(.orange)
            Text(note)
                .font(.callout.bold())
                .lineLimit(2)
            Spacer(minLength: 8)
            Button {
                viewModel.realignAudio()
            } label: {
                Label("Re-align Audio", systemImage: "waveform")
            }
            .buttonStyle(.borderedProminent)
            .tint(.orange)
            .fixedSize()
            .disabled(viewModel.alignmentProgress.isActive
                      || viewModel.flowState == .rendering)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Color.orange.opacity(0.12))
    }
}

// MARK: - Whisper alignment banner (v2.1.0)

/// Flat solid banner: model download progress + Cancel on first audio,
/// then transcribing, then done/failed with a dismiss button. Single-line
/// text so small windows never wrap it into a ribbon.
private struct AlignmentBanner: View {
    @ObservedObject var viewModel: EditorViewModel

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: iconName)
                .foregroundStyle(Color.accentColor)
            Text(viewModel.alignmentProgress.label)
                .font(.system(size: 12, weight: .medium))
                .lineLimit(1)
                .truncationMode(.tail)
            if case .downloadingModel(let fraction) = viewModel.alignmentProgress {
                ProgressView(value: fraction)
                    .frame(width: 160)
            } else if viewModel.alignmentProgress.isActive {
                ProgressView()
                    .controlSize(.small)
            }
            Spacer()
            if viewModel.alignmentProgress.isActive {
                Button("Cancel") { viewModel.cancelAlignment() }
                    .controlSize(.small)
            } else {
                Button("Dismiss") { viewModel.dismissAlignmentBanner() }
                    .controlSize(.small)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .background(Color(nsColor: .controlBackgroundColor))
    }

    private var iconName: String {
        switch viewModel.alignmentProgress {
        case .done: return "checkmark.circle.fill"
        case .failed: return "exclamationmark.triangle.fill"
        default: return "waveform"
        }
    }
}
