import SwiftUI
import SharedCore

public struct PreviewCanvasView: View {
    @ObservedObject var viewModel: EditorViewModel
    @State private var showSafeGuides = false

    public var body: some View {
        VStack(spacing: 0) {
            // Top Canvas Toolbar
            HStack(spacing: 10) {
                Text("\(viewModel.project.composition.width)×\(viewModel.project.composition.height) • \(viewModel.project.composition.fps) fps")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .fixedSize()
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(.quaternary.opacity(0.5), in: Capsule())

                Spacer()

                Picker("Tool", selection: $viewModel.canvasToolMode) {
                    Label("Move", systemImage: "arrow.up.and.down.and.arrow.left.and.right")
                        .tag(CanvasToolMode.drag)
                    Label("Select Area", systemImage: "rectangle.dashed")
                        .tag(CanvasToolMode.select)
                }
                .pickerStyle(.segmented)
                .frame(width: 210)
                .help("Move objects or drag a box to select an area for Antigravity/code editor (Shift+Drag also selects)")

                Toggle(isOn: $showSafeGuides) {
                    Label("Safe Zones", systemImage: "viewfinder")
                        .font(.caption)
                }
                .toggleStyle(.button)
                .controlSize(.small)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(Color(nsColor: .controlBackgroundColor).opacity(0.4))

            Divider()

            // Center Remotion Player Canvas
            ZStack(alignment: .bottom) {
                Color(red: 0.05, green: 0.06, blue: 0.05)

                PlayerBridge(viewModel: viewModel)
                    .id("\(viewModel.projectDirectory?.path ?? "default-template")-\(viewModel.webReloadTick)")
                    .padding(20)

                if showSafeGuides {
                    GeometryReader { geo in
                        let h = geo.size.height - 40
                        let aspect = CGFloat(viewModel.project.composition.width) / CGFloat(max(1, viewModel.project.composition.height))
                        let w = min(geo.size.width - 40, h * aspect)
                        ZStack {
                            RoundedRectangle(cornerRadius: 4)
                                .strokeBorder(style: StrokeStyle(lineWidth: 1, dash: [6, 4]))
                                .foregroundStyle(Color.green.opacity(0.65))
                                .frame(width: w * 0.86, height: h * 0.78)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    .allowsHitTesting(false)
                }

                // Selected Area Context HUD
                if let sel = viewModel.activeSelection {
                    HStack(spacing: 10) {
                        Image(systemName: "rectangle.dashed.badge.record")
                            .foregroundStyle(.green)

                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(sel.sourceFile ?? "Canvas Area")
                                    .font(.caption.bold())
                                Text("• \(Int(sel.region.width))×\(Int(sel.region.height)) @ (\(Int(sel.region.x)), \(Int(sel.region.y)))")
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                            if sel.elements.isEmpty {
                                Text("Region selected at frame \(sel.frame) (no tagged element inside)")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            } else {
                                Text("Elements: \(sel.elements.map { "\($0.elementId) (\"\($0.text.prefix(24))\")" }.joined(separator: ", "))")
                                    .font(.caption2)
                                    .foregroundStyle(.green)
                                    .lineLimit(1)
                            }
                        }

                        Spacer()

                        Button {
                            viewModel.copySelectionContextToClipboard()
                        } label: {
                            Label("Copy Context", systemImage: "doc.on.doc")
                                .font(.caption)
                        }
                        .controlSize(.small)

                        Button {
                            viewModel.clearAreaSelection()
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 10))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10)
                            .stroke(Color.green.opacity(0.45), lineWidth: 1)
                    )
                    .padding(14)
                }
            }
        }
    }
}
