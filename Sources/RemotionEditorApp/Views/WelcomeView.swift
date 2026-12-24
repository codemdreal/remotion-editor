import SwiftUI
import AppKit
import SharedCore

public struct WelcomeView: View {
    @ObservedObject var viewModel: EditorViewModel
    @State private var openErrorMessage: String?

    public var body: some View {
        HStack(spacing: 0) {
            // Left Hero & Actions
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 12) {
                        Image(systemName: "bolt.circle.fill")
                            .font(.system(size: 40))
                            .foregroundStyle(.green)
                        Text("Remotion Studio Mac")
                            .font(.system(size: 28, weight: .bold))
                    }
                    Text("Visual timeline editor, voiceover pause sync, and Antigravity MCP studio for programmatic videos.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                VStack(spacing: 12) {
                    Button {
                        viewModel.showNewProjectSheet = true
                    } label: {
                        HStack(spacing: 14) {
                            Image(systemName: "plus.rectangle.on.folder.fill")
                                .font(.title2)
                                .foregroundStyle(.black)
                                .frame(width: 40, height: 40)
                                .background(Color.green, in: RoundedRectangle(cornerRadius: 10))
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Create New Video Project")
                                    .font(.headline)
                                    .foregroundStyle(.primary)
                                Text("Scaffolds codes/, outputs/, sample/, assets/, scripts/, audio/, .mcp.json & AGENTS.md")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .foregroundStyle(.secondary)
                        }
                        .padding(14)
                        .background(Color.green.opacity(0.14), in: RoundedRectangle(cornerRadius: 12))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12)
                                .stroke(Color.green.opacity(0.45), lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)

                    Button {
                        openExistingPanel()
                    } label: {
                        HStack(spacing: 14) {
                            Image(systemName: "folder.fill")
                                .font(.title2)
                                .foregroundStyle(.green)
                                .frame(width: 40, height: 40)
                                .background(Color.secondary.opacity(0.18), in: RoundedRectangle(cornerRadius: 10))
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Open Existing Project...")
                                    .font(.headline)
                                    .foregroundStyle(.primary)
                                Text("Choose a video workspace folder or codes/ directory")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .foregroundStyle(.secondary)
                        }
                        .padding(14)
                        .background(Color.secondary.opacity(0.10), in: RoundedRectangle(cornerRadius: 12))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12)
                                .stroke(Color.secondary.opacity(0.25), lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                }

                if let err = openErrorMessage {
                    Text(err)
                        .font(.caption)
                        .foregroundStyle(.red)
                        .padding(8)
                        .background(Color.red.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
                }

                Spacer()

                Button {
                    openProjectSafely(at: EditorViewModel.defaultTemplateURL)
                } label: {
                    Label("Open Built-in Starter Template", systemImage: "sparkles")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
            .padding(36)
            .frame(width: 460)
            .background(Color(nsColor: .windowBackgroundColor))

            Divider()

            // Right Recent / Discovered Projects
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("RECENT & WORKSPACE PROJECTS")
                        .font(.caption.bold())
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button {
                        viewModel.refreshRecentProjects()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help("Refresh project list")
                }

                if viewModel.recentProjects.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "film.stack")
                            .font(.largeTitle)
                            .foregroundStyle(.tertiary)
                        Text("No projects yet")
                            .font(.headline)
                            .foregroundStyle(.secondary)
                        Text("Create a new video project or open an existing folder to get started.")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        VStack(spacing: 8) {
                            ForEach(viewModel.recentProjects) { item in
                                Button {
                                    openProjectSafely(at: URL(fileURLWithPath: item.path))
                                } label: {
                                    HStack(spacing: 12) {
                                        Image(systemName: "film")
                                            .font(.title3)
                                            .foregroundStyle(.green)
                                            .frame(width: 34, height: 34)
                                            .background(Color.green.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
                                        VStack(alignment: .leading, spacing: 2) {
                                            HStack {
                                                Text(item.name)
                                                    .font(.subheadline.bold())
                                                    .foregroundStyle(.primary)
                                                Spacer()
                                                Text(item.resolution)
                                                    .font(.caption2.monospacedDigit())
                                                    .foregroundStyle(.secondary)
                                                    .padding(.horizontal, 6)
                                                    .padding(.vertical, 2)
                                                    .background(Color.secondary.opacity(0.15), in: Capsule())
                                            }
                                            Text(item.path)
                                                .font(.caption2)
                                                .foregroundStyle(.secondary)
                                                .lineLimit(1)
                                                .truncationMode(.middle)
                                        }
                                    }
                                    .padding(10)
                                    .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
            .padding(28)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Color(red: 0.08, green: 0.09, blue: 0.085))
        }
        .frame(width: 860, height: 520)
        .onAppear {
            viewModel.refreshRecentProjects()
        }
    }

    private func openProjectSafely(at url: URL) {
        openErrorMessage = nil
        do {
            try viewModel.openProject(at: url)
        } catch {
            openErrorMessage = "Failed to open \(url.lastPathComponent): \(error.localizedDescription)"
        }
    }

    private func openExistingPanel() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.directoryURL = AppPaths.defaultProjectsURL
        panel.prompt = "Open Video Project"
        if panel.runModal() == .OK, let url = panel.url {
            openProjectSafely(at: url)
        }
    }
}
