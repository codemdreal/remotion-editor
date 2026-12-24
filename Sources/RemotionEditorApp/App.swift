import SwiftUI
import AppKit

@main
struct RemotionEditorApp: App {
    @StateObject private var viewModel = EditorViewModel()

    init() {
        NSApplication.shared.setActivationPolicy(.regular)
    }

    var body: some Scene {
        WindowGroup("Remotion Studio Mac") {
            WorkspaceView(viewModel: viewModel)
                .preferredColorScheme(.dark)
        }
        .windowStyle(.titleBar)
        .commands {
            CommandGroup(replacing: .undoRedo) {
                Button(viewModel.undoActionLabel.map { "Undo \($0)" } ?? "Undo") {
                    viewModel.undoFromShortcut()
                }
                .keyboardShortcut("z", modifiers: .command)

                Button(viewModel.redoActionLabel.map { "Redo \($0)" } ?? "Redo") {
                    viewModel.redoFromShortcut()
                }
                .keyboardShortcut("z", modifiers: [.command, .shift])
            }
            CommandGroup(replacing: .newItem) {
                Button("New Video Project...") {
                    viewModel.showNewProjectSheet = true
                }
                .keyboardShortcut("n", modifiers: .command)

                Button("Open Remotion Project...") {
                    let panel = NSOpenPanel()
                    panel.canChooseDirectories = true
                    panel.canChooseFiles = false
                    if panel.runModal() == .OK, let url = panel.url {
                        try? viewModel.openProject(at: url)
                    }
                }
                .keyboardShortcut("o", modifiers: .command)

                Button("Save Project") {
                    viewModel.saveProject()
                }
                .keyboardShortcut("s", modifiers: .command)
                .disabled(!viewModel.hasOpenProject)

                Divider()

                Button("Close Project") {
                    viewModel.closeProject()
                }
                .keyboardShortcut("w", modifiers: .command)
                .disabled(!viewModel.hasOpenProject)

                Button("Open in Antigravity IDE") {
                    viewModel.openInAntigravityIDE()
                }
                .keyboardShortcut("a", modifiers: [.command, .shift])
                .disabled(!viewModel.hasOpenProject)

                Button("Save Current Project as Template") {
                    viewModel.saveCurrentProjectAsTemplate(name: "\(viewModel.project.projectName) Template")
                }
                .disabled(!viewModel.hasOpenProject)
            }
        }
    }
}
