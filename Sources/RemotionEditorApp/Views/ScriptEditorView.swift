import SwiftUI
import AppKit
import SharedCore

/// Editable script, four versions: plain (source of truth, editable),
/// timestamped (regenerates on save), ElevenLabs expression ([tags], no
/// timestamps), and the visual storyboard (draft before audio, bound to
/// real sentence times after alignment). Flat solid colours, SF Symbols.
public struct ScriptEditorView: View {
    enum Version: String, CaseIterable {
        case plain, timestamped, expression, visual
    }
    @ObservedObject var viewModel: EditorViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var version: Version = .plain
    @State private var showResyncWarning = false
    @State private var showFinalScriptPopup = false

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
                Button {
                    showFinalScriptPopup = true
                } label: {
                    Label("Paste final ElevenLabs text", systemImage: "text.badge.checkmark")
                }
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
                Text("Visual Storyboard").tag(Version.visual)
            }
            .pickerStyle(.segmented)

            Label(viewModel.scriptDurationEstimateLabel, systemImage: "clock")
                .font(.caption)
                .foregroundStyle(.secondary)

            if version == .visual {
                ScrollView {
                    Text(viewModel.visualScript.isEmpty ? "No storyboard yet. Save the plain script to generate the draft." : viewModel.visualScript)
                        .font(.body.monospaced())
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                }
                .frame(minHeight: 320)
                HStack {
                    Text("Draft before audio; bound to real sentence times after sync. Scene count is approximate, from the audio — never forced.")
                        .font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button("Copy Storyboard") { viewModel.copyVisualScript() }
                }
            } else if version == .timestamped {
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
                Text("One paragraph per scene beat. Saving regenerates the timestamped, ElevenLabs expression and storyboard-draft versions from your words (hand-edited expression/storyboard versions are kept).")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if viewModel.flowState == .audioSynced || viewModel.flowState == .done {
                HStack(spacing: 12) {
                    Label(viewModel.alignmentStaleNote
                          ?? "Audio is already synced. Editing the script will require new audio and re-sync.",
                          systemImage: "exclamationmark.triangle")
                        .font(.caption)
                        .foregroundStyle(.orange)
                    Spacer(minLength: 8)
                    // Always available after sync (v2.5.2): recovery when
                    // the script changed after sync and alignment is stale.
                    Button {
                        viewModel.realignAudio()
                    } label: {
                        Label("Re-align Audio", systemImage: "waveform")
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.orange)
                    .fixedSize()
                    .disabled(viewModel.alignmentProgress.isActive)
                }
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
        .sheet(isPresented: $showFinalScriptPopup) {
            FinalScriptPopup(viewModel: viewModel)
        }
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
    /// False in the narrowest toolbar mode: icon-only, still one line.
    public var showsText: Bool
    public init(state: ProjectFlowState, showsText: Bool = true) {
        self.state = state
        self.showsText = showsText
    }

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
        // Never wraps (v2.0.1): at small widths the old pill compressed
        // into a tall vertical capsule. Single line, intrinsic width,
        // icon-only when the toolbar asks for it.
        Group {
            if showsText {
                Label(state.displayName, systemImage: icon)
                    .lineLimit(1)
            } else {
                Image(systemName: icon)
            }
        }
        .font(.caption.bold())
        .foregroundStyle(.white)
        .padding(.horizontal, showsText ? 10 : 7)
        .padding(.vertical, 4)
        .background(color)
        .clipShape(Capsule())
        .fixedSize()
        .help(state.displayName)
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
                Text(viewModel.autoSyncAudio ? "Make audio from the script, then drop it here. Auto-sync is ON: scenes retime to the real voice automatically; rendering unlocks after sync." : "Make audio from the script, then drop it here. Auto-sync is OFF: nothing syncs until you turn it on or press Sync Now.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let path = viewModel.audioFolderURL?.path {
                    Text(path)
                        .font(.caption.monospaced())
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
            Spacer(minLength: 8)
            // fixedSize: banner buttons truncate instead of squeezing the
            // text column into a vertical ribbon at small widths.
            Group {
                Button("Edit Script") { viewModel.showScriptEditor = true }
                Button("Copy for ElevenLabs") { viewModel.copyExpressionScript() }
                    .buttonStyle(.borderedProminent)
                Button("Copy Plain Script") { viewModel.copyCleanScript() }
                Button("Copy Folder Path") { viewModel.copyAudioFolderPath() }
                Toggle("Auto-sync audio", isOn: $viewModel.autoSyncAudio)
                    .toggleStyle(.switch)
                Button("Sync Now") { viewModel.checkAudioFolderForVoiceover(force: true) }
            }
            .fixedSize()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Color.orange.opacity(0.12))
    }
}


/// Custom popup for the final-script step (v2.5.0): paste the exact
/// ElevenLabs text actually used for the audio. Own design per standing
/// UI rules — never a browser/system default dialog, no emoji.
public struct FinalScriptPopup: View {
    @ObservedObject var viewModel: EditorViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var finalText: String = ""

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Final ElevenLabs text", systemImage: "text.badge.checkmark")
                .font(.title3.bold())
            Text("Edited the script inside ElevenLabs before generating? Paste the exact final text you used. Expression tags like [excited] and [pause] are stripped to regenerate the clean script, so alignment and the storyboard match what was actually spoken.")
                .font(.callout)
                .foregroundStyle(.secondary)
            Text("If you only changed tags, the words stay identical and alignment is unaffected. If you changed words, the storyboard is marked for re-binding and you re-sync once.")
                .font(.callout)
                .foregroundStyle(.secondary)
            TextEditor(text: $finalText)
                .font(.body)
                .frame(minHeight: 220)
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.secondary.opacity(0.35)))
            HStack {
                Button("Paste from Clipboard") {
                    if let pasted = NSPasteboard.general.string(forType: .string) {
                        finalText = pasted
                    }
                }
                Spacer()
                Button("Cancel") { dismiss() }
                Button("Apply Final Script") {
                    viewModel.applyFinalScript(finalText)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .tint(.green)
                .disabled(finalText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 620, height: 480)
    }
}
