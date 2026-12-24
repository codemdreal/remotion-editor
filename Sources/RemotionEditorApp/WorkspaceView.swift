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
                    .frame(minWidth: 1160, minHeight: 740)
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
            // Top Toolbar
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

                Button {
                    viewModel.saveProject()
                } label: {
                    Label("Save", systemImage: "square.and.arrow.down")
                }
                .help("Save project (Cmd+S) — manifest, scenes and script")

                HStack(spacing: 8) {
                    Image(systemName: "bolt.circle.fill")
                        .font(.title2)
                        .foregroundStyle(.green)
                    Text(viewModel.project.projectName)
                        .font(.headline)
                    FlowStatePill(state: viewModel.flowState)
                    HStack(spacing: 4) {
                        Circle()
                            .fill(viewModel.hasUnsavedChanges ? Color.orange : Color.green)
                            .frame(width: 7, height: 7)
                        Text(viewModel.saveStatusLabel)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .help(viewModel.hasUnsavedChanges
                          ? "Unsaved changes — press Cmd+S to save"
                          : "All changes saved (edits autosave; Cmd+S saves script too)")
                    if let topic = viewModel.project.composition.effectiveScriptTopic {
                        Label(topic, systemImage: "text.quote")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .help("Script topic")
                    }
                }

                Spacer()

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
                .help("Open project workspace in Antigravity IDE")

                Button {
                    viewModel.rebuildAndReloadPreview()
                } label: {
                    Label("Refresh Preview", systemImage: "arrow.clockwise")
                }
                .help("Re-bundle codes/src into preview so timeline colors & animations match rendered MP4")

                Button {
                    viewModel.showScriptEditor = true
                } label: {
                    Label("Script", systemImage: "doc.text")
                }
                .help("View and edit the voiceover script")

                Button {
                    showAudioImporter = true
                } label: {
                    Label("Add Audio", systemImage: "waveform.badge.plus")
                }
                .help("Add generated voiceover/audio (mp3/wav/m4a) — copied into the project audio/ folder")

                Button {
                    // Fresh export: clear any previous run's result, then
                    // pick formats (16:9 / 9:16 / 1:1 / 4:5) in the sheet.
                    viewModel.renderProgress = RenderProgress()
                    viewModel.showRenderSheet = true
                } label: {
                    Label("Export MP4", systemImage: "square.and.arrow.up")
                }
                .buttonStyle(.borderedProminent)
                .tint(.green)
                .disabled(!viewModel.flowState.canRender)
                .help(viewModel.flowState.canRender
                      ? "Multi-format export: 16:9, 9:16, 1:1, 4:5"
                      : "Locked until voiceover audio is added (audio is the master clock)")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(Color(nsColor: .windowBackgroundColor))

            if viewModel.flowState == .waitingForAudio || viewModel.flowState == .scriptReady {
                WaitingForAudioBanner(viewModel: viewModel)
            }

            Divider()

            // Main 3-Pane NLE Area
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
