import SwiftUI
import AppKit
import SharedCore

public struct WorkspaceView: View {
    @ObservedObject var viewModel: EditorViewModel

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

                HStack(spacing: 8) {
                    Image(systemName: "bolt.circle.fill")
                        .font(.title2)
                        .foregroundStyle(.green)
                    Text(viewModel.project.projectName)
                        .font(.headline)
                    FlowStatePill(state: viewModel.flowState)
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
                    viewModel.autoSyncScenesToAudio()
                } label: {
                    Label("Sync Audio", systemImage: "waveform.path")
                }

                Button {
                    exportVideoPanel()
                } label: {
                    Label("Export MP4", systemImage: "square.and.arrow.up")
                }
                .buttonStyle(.borderedProminent)
                .tint(.green)
                .disabled(!viewModel.flowState.canRender)
                .help(viewModel.flowState.canRender
                      ? "Render MP4"
                      : "Locked until voiceover audio is synced (audio is the master clock)")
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

    private func exportVideoPanel() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.mpeg4Movie]
        panel.nameFieldStringValue = "\(viewModel.project.composition.brandName.lowercased())-promo.mp4"
        if let outDir = viewModel.outputsDirectory {
            try? FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)
            panel.directoryURL = outDir
        }
        if panel.runModal() == .OK, let url = panel.url {
            viewModel.startRender(outputURL: url)
        }
    }
}
