import SwiftUI
import AppKit

public struct RenderQueueSheet: View {
    @ObservedObject var viewModel: EditorViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var templateName: String = ""
    @State private var savedTemplateDone: Bool = false

    public var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Label("Render Video", systemImage: "film")
                    .font(.title3.bold())
                Spacer()
                if !viewModel.renderProgress.isRendering {
                    Button("Close") { dismiss() }
                }
            }

            Divider()

            VStack(alignment: .leading, spacing: 8) {
                Text(viewModel.renderProgress.phase)
                    .font(.headline)

                ProgressView(value: viewModel.renderProgress.fractionCompleted)
                    .progressViewStyle(.linear)
                    .tint(.green)

                HStack {
                    Text("\(viewModel.renderProgress.renderedFrames) / \(viewModel.renderProgress.totalFrames) frames")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("\(Int(viewModel.renderProgress.fractionCompleted * 100))%")
                        .font(.caption.bold().monospacedDigit())
                }
            }

            if let err = viewModel.renderProgress.errorMessage {
                ScrollView {
                    Text(err)
                        .font(.caption.monospaced())
                        .foregroundStyle(.red)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 160)
            }

            if let logPath = viewModel.renderProgress.logPath {
                Button("Open render.log") {
                    NSWorkspace.shared.open(URL(fileURLWithPath: logPath))
                }
                .buttonStyle(.bordered)
            }

            if let outputPath = viewModel.renderProgress.outputPath {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                        Text(outputPath)
                            .font(.caption)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer()
                        Button("Reveal in Finder") {
                            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: outputPath)])
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.green)
                    }

                    Divider()

                    VStack(alignment: .leading, spacing: 8) {
                        Text("SAVE AS REUSABLE TEMPLATE")
                            .font(.caption2.bold())
                            .foregroundStyle(.secondary)
                        HStack(spacing: 8) {
                            TextField("Template Name", text: $templateName)
                                .textFieldStyle(.roundedBorder)
                            Button {
                                let name = templateName.trimmingCharacters(in: .whitespacesAndNewlines)
                                viewModel.saveCurrentProjectAsTemplate(name: name.isEmpty ? viewModel.project.projectName : name)
                                savedTemplateDone = true
                            } label: {
                                Label(savedTemplateDone ? "Saved!" : "Save as Template", systemImage: savedTemplateDone ? "checkmark.circle.fill" : "square.stack.3d.up")
                            }
                            .buttonStyle(.bordered)
                            .tint(.green)
                        }
                    }
                }
            }
        }
        .padding(22)
        .frame(width: 480)
        .onAppear {
            if templateName.isEmpty {
                templateName = "\(viewModel.project.projectName) Template"
            }
        }
    }
}
