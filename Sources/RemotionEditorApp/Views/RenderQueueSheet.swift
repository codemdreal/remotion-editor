import SwiftUI
import AppKit
import SharedCore

public struct RenderQueueSheet: View {
    @ObservedObject var viewModel: EditorViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var templateName: String = ""
    @State private var savedTemplateDone: Bool = false
    @State private var selectedFormats: Set<ExportFormat> = []
    @State private var selectedQuality: ExportQuality = .p1080
    @State private var baseName: String = ""

    private var isRendering: Bool { viewModel.renderProgress.isRendering }
    private var hasResult: Bool {
        !viewModel.renderProgress.completedOutputs.isEmpty
            || viewModel.renderProgress.outputPath != nil
            || viewModel.renderProgress.errorMessage != nil
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Label("Export MP4 — Multi-Format", systemImage: "film")
                    .font(.title3.bold())
                Spacer()
                if !isRendering {
                    Button("Close") { dismiss() }
                }
            }

            Divider()

            if !isRendering && !hasResult {
                // Format selection (defaults = project export formats)
                VStack(alignment: .leading, spacing: 10) {
                    Text("EXPORT QUALITY")
                        .font(.caption2.bold())
                        .foregroundStyle(.secondary)
                    Picker("Quality", selection: $selectedQuality) {
                        ForEach(ExportQuality.allCases) { quality in
                            Text(quality.displayName).tag(quality)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    if selectedQuality == .p4k {
                        Text("4K renders at double size (e.g. 3840x2160) — roughly 4x the render time and memory of 1080p.")
                            .font(.caption).foregroundStyle(.secondary)
                    }

                    Text("EXPORT FORMATS")
                        .font(.caption2.bold())
                        .foregroundStyle(.secondary)
                    ForEach(ExportFormat.allCases) { format in
                        Toggle(isOn: Binding(
                            get: { selectedFormats.contains(format) },
                            set: { on in
                                if on { selectedFormats.insert(format) }
                                else { selectedFormats.remove(format) }
                            }
                        )) {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(format.displayName(quality: selectedQuality))
                                Text(RemotionProject.outputFileName(base: baseName, format: format, quality: selectedQuality))
                                    .font(.caption.monospaced())
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .toggleStyle(.checkbox)
                    }
                    if selectedFormats.isEmpty {
                        Label("Select at least one format.", systemImage: "exclamationmark.circle")
                            .font(.caption).foregroundStyle(.orange)
                    }

                    HStack(spacing: 8) {
                        Text("File name")
                        TextField("base name", text: $baseName)
                            .textFieldStyle(.roundedBorder)
                    }
                    Text("Formats render one after another into outputs/. Layout adapts per format (width/height props).")
                        .font(.caption).foregroundStyle(.secondary)

                    Toggle("Brand end card (logo / CTA at the end)", isOn: Binding(
                        get: { viewModel.project.composition.effectiveBrandEndCardEnabled },
                        set: {
                            viewModel.project.composition.brandEndCardEnabled = $0
                            viewModel.persistAndNotify(action: "Brand End Card")
                        }
                    ))
                    Text(viewModel.project.composition.effectiveBrandEndCardEnabled
                         ? "Video finishes with the brand end card."
                         : "No brand end card — video ends on the last content scene.")
                        .font(.caption).foregroundStyle(.secondary)

                    HStack {
                        Spacer()
                        Button {
                            viewModel.startRenderQueue(
                                formats: Array(selectedFormats),
                                baseName: baseName,
                                quality: selectedQuality)
                        } label: {
                            Label("Export \(selectedFormats.count) Format(s)",
                                  systemImage: "square.and.arrow.up")
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.green)
                        .disabled(selectedFormats.isEmpty
                                  || baseName.trimmingCharacters(in: .whitespaces).isEmpty
                                  || !viewModel.flowState.canRender)
                    }
                    if !viewModel.flowState.canRender {
                        Text("Locked until voiceover audio is synced (audio is the master clock).")
                            .font(.caption).foregroundStyle(.orange)
                    }
                }
            } else {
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
                        if let qi = viewModel.renderProgress.queueIndex,
                           let qt = viewModel.renderProgress.queueTotal, qt > 0 {
                            Text("Format \(min(qi, qt)) of \(qt)")
                                .font(.caption.bold())
                        }
                        Text("\(Int(viewModel.renderProgress.fractionCompleted * 100))%")
                            .font(.caption.bold().monospacedDigit())
                    }
                }

                if !viewModel.renderProgress.completedOutputs.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("EXPORTED")
                            .font(.caption2.bold())
                            .foregroundStyle(.secondary)
                        ForEach(viewModel.renderProgress.completedOutputs, id: \.self) { path in
                            HStack {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(.green)
                                Text(URL(fileURLWithPath: path).lastPathComponent)
                                    .font(.caption.monospaced())
                                Spacer()
                                Button("Reveal") {
                                    NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
                                }
                                .controlSize(.small)
                            }
                        }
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

                if !isRendering && viewModel.renderProgress.errorMessage == nil
                    && !viewModel.renderProgress.completedOutputs.isEmpty {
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
        .frame(width: 520)
        .onAppear {
            if templateName.isEmpty {
                templateName = "\(viewModel.project.projectName) Template"
            }
            if selectedFormats.isEmpty {
                selectedFormats = Set(viewModel.project.composition.effectiveExportFormats)
                selectedQuality = viewModel.project.composition.effectiveExportQuality
            }
            if baseName.isEmpty {
                baseName = viewModel.project.projectName
                    .lowercased()
                    .replacingOccurrences(of: " ", with: "-")
            }
        }
    }
}
