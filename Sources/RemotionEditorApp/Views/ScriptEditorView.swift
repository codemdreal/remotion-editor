import SwiftUI
import SharedCore

/// Editable script, three versions: plain (source of truth, editable),
/// timestamped (regenerates on save), and ElevenLabs expression ([tags],
/// no timestamps). Flat solid colours, SF Symbols only.
public struct ScriptEditorView: View {
    enum Version: String, CaseIterable {
        case plain, timestamped, expression
    }
    @ObservedObject var viewModel: EditorViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var version: Version = .plain
    @State private var showResyncWarning = false

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Voiceover Script", systemImage: "doc.text")
                    .font(.title3.bold())
                FlowStatePill(state: viewModel.flowState)
                Spacer()
                Button {
                    viewModel.copyExpressionScript()
                } label: {
                    Label("Copy for ElevenLabs", systemImage: "waveform")
                }
                .buttonStyle(.borderedProminent)
                Button("Close") { dismiss() }
            }

            if let topic = viewModel.project.composition.effectiveScriptTopic {
                Label("Topic: \(topic)", systemImage: "text.quote")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            Picker("Version", selection: $version) {
                Text("Plain (editable)").tag(Version.plain)
                Text("With Timestamps").tag(Version.timestamped)
                Text("Expression (ElevenLabs)").tag(Version.expression)
            }
            .pickerStyle(.segmented)

            if version == .timestamped {
                ScrollView {
                    Text(viewModel.timedScript.isEmpty ? "No timestamped script yet. Save the plain script to generate it." : viewModel.timedScript)
                        .font(.body.monospaced())
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                }
                .frame(minHeight: 320)
                HStack {
                    Text("Planning guide for scene cuts. Never paste this into a voice tool.")
                        .font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button("Copy Timestamped Script") { viewModel.copyTimedScript() }
                }
            } else if version == .expression {
                ScrollView {
                    Text(viewModel.expressionScript.isEmpty ? "No expression script yet. Save the plain script to generate it." : viewModel.expressionScript)
                        .font(.body)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                }
                .frame(minHeight: 320)
                HStack {
                    Text("Plain text + [expression] tags, no timestamps. Paste into ElevenLabs.")
                        .font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button("Copy Plain Script") { viewModel.copyCleanScript() }
                    Button {
                        viewModel.copyExpressionScript()
                    } label: {
                        Label("Copy for ElevenLabs", systemImage: "waveform")
                    }
                    .buttonStyle(.borderedProminent)
                }
            } else {
                TextEditor(text: Binding(
                    get: { viewModel.cleanScript },
                    set: { viewModel.cleanScript = $0; viewModel.scriptDirty = true }
                ))
                .font(.body)
                .frame(minHeight: 320)
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.secondary.opacity(0.35)))
                Text("One paragraph per scene beat. Saving regenerates the timestamped and ElevenLabs expression versions from your words (a hand-edited expression version is kept).")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if viewModel.flowState == .audioSynced || viewModel.flowState == .done {
                Label("Audio is already synced. Editing the script will require new audio and re-sync.",
                      systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }

            HStack {
                if viewModel.scriptDirty {
                    Text("Unsaved changes")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
                Spacer()
                Button("Save Script") {
                    if viewModel.flowState == .audioSynced || viewModel.flowState == .done {
                        showResyncWarning = true
                    } else {
                        viewModel.saveScript()
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(.green)
                .disabled(!viewModel.scriptDirty)
            }
        }
        .padding(20)
        .frame(width: 680, height: 560)
        .alert("Script changed after audio sync", isPresented: $showResyncWarning) {
            Button("Save and Require Re-sync", role: .destructive) { viewModel.saveScript() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Scene timing was built from the current audio. After saving, drop new audio in the audio/ folder to re-sync before rendering.")
        }
    }
}

public struct FlowStatePill: View {
    public var state: ProjectFlowState
    public init(state: ProjectFlowState) { self.state = state }

    private var color: Color {
        switch state {
        case .scriptReady: return .gray
        case .waitingForAudio: return .orange
        case .audioSynced: return .green
        case .rendering: return .blue
        case .done: return .green
        }
    }
    private var icon: String {
        switch state {
        case .scriptReady: return "doc.text"
        case .waitingForAudio: return "waveform"
        case .audioSynced: return "checkmark.circle.fill"
        case .rendering: return "gearshape.fill"
        case .done: return "checkmark.seal.fill"
        }
    }

    public var body: some View {
        Label(state.displayName, systemImage: icon)
            .font(.caption.bold())
            .foregroundStyle(.white)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(color)
            .clipShape(Capsule())
    }
}

/// Shown while the project waits for the user to drop voiceover audio.
public struct WaitingForAudioBanner: View {
    @ObservedObject var viewModel: EditorViewModel

    public var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "waveform.badge.plus")
                .font(.title2)
                .foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 2) {
                Text("Waiting for voiceover audio — audio is the master clock")
                    .font(.callout.bold())
                Text("Make audio from the script, then drop it here. Scenes retime to the real voice automatically; rendering unlocks after sync.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let path = viewModel.audioFolderURL?.path {
                    Text(path)
                        .font(.caption.monospaced())
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
            Spacer()
            Button("Edit Script") { viewModel.showScriptEditor = true }
            Button("Copy for ElevenLabs") { viewModel.copyExpressionScript() }
                .buttonStyle(.borderedProminent)
            Button("Copy Plain Script") { viewModel.copyCleanScript() }
            Button("Copy Folder Path") { viewModel.copyAudioFolderPath() }
            Button("Check Now") { viewModel.checkAudioFolderForVoiceover() }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Color.orange.opacity(0.12))
    }
}
