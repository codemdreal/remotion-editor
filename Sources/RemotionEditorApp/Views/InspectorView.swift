import SwiftUI
import SharedCore
import UniformTypeIdentifiers

public struct InspectorView: View {
    @ObservedObject var viewModel: EditorViewModel
    @State private var activeTab: InspectorTab = .scene

    enum InspectorTab: String, CaseIterable {
        case scene = "Scene"
        case brand = "Brand"
        case audio = "Audio"
    }

    public var body: some View {
        VStack(spacing: 0) {
            Picker("", selection: $activeTab) {
                ForEach(InspectorTab.allCases, id: \.self) { tab in
                    Text(tab.rawValue).tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .padding(12)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    switch activeTab {
                    case .scene:
                        sceneInspector
                    case .brand:
                        brandInspector
                    case .audio:
                        audioInspector
                    }
                }
                .padding(14)
            }
        }
        .frame(minWidth: 230, idealWidth: 290, maxWidth: 330)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    @ViewBuilder
    private var sceneInspector: some View {
        if let idx = viewModel.selectedSceneIndex {
            let scene = viewModel.project.scenes[idx]
            VStack(alignment: .leading, spacing: 14) {
                Text("SELECTED SCENE (#\(idx + 1))")
                    .font(.caption2.bold())
                    .foregroundStyle(.secondary)

                LabeledContent("Type") {
                    Text(scene.type.displayName)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("Title")
                        .font(.caption.bold())
                    TextField("Scene Title", text: Binding(
                        get: { viewModel.project.scenes[idx].title },
                        set: { viewModel.project.scenes[idx].title = $0; viewModel.persistAndNotify(action: "Rename Scene", coalesce: true) }
                    ))
                    .textFieldStyle(.roundedBorder)
                }

                VStack(alignment: .leading, spacing: 4) {
                    let secs = Double(scene.durationFrames) / Double(max(1, viewModel.project.composition.fps))
                    HStack {
                        Text("Duration")
                            .font(.caption.bold())
                        Spacer()
                        Text(String(format: "%.2fs (%df)", secs, scene.durationFrames))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    Slider(
                        value: Binding(
                            get: { Double(viewModel.project.scenes[idx].durationFrames) },
                            set: { viewModel.project.scenes[idx].durationFrames = Int($0); viewModel.persistAndNotify(action: "Trim Scene", coalesce: true) }
                        ),
                        in: 60...900,
                        step: 6
                    )
                }

                if idx > 0 {
                    Divider()
                    Text("TRANSITION IN")
                        .font(.caption2.bold())
                        .foregroundStyle(.secondary)

                    Picker("Style", selection: Binding(
                        get: { viewModel.project.scenes[idx].transitionIn.type },
                        set: { viewModel.project.scenes[idx].transitionIn.type = $0; viewModel.persistAndNotify(action: "Scene Transition") }
                    )) {
                        ForEach(TransitionType.allCases, id: \.self) { t in
                            Text(t.displayName).tag(t)
                        }
                    }

                    if scene.transitionIn.type != .none {
                        HStack {
                            Text("Overlap")
                                .font(.caption)
                            Spacer()
                            Stepper(
                                "\(scene.transitionIn.durationFrames)f",
                                value: Binding(
                                    get: { viewModel.project.scenes[idx].transitionIn.durationFrames },
                                    set: { viewModel.project.scenes[idx].transitionIn.durationFrames = $0; viewModel.persistAndNotify(action: "Transition Overlap", coalesce: true) }
                                ),
                                in: 6...45,
                                step: 3
                            )
                        }
                    }
                }

                Divider()

                HStack {
                    Button {
                        viewModel.moveScene(from: idx, direction: -1)
                    } label: {
                        Label("Earlier", systemImage: "arrow.left")
                    }
                    .disabled(idx == 0)

                    Button {
                        viewModel.moveScene(from: idx, direction: 1)
                    } label: {
                        Label("Later", systemImage: "arrow.right")
                    }
                    .disabled(idx >= viewModel.project.scenes.count - 1)

                    Spacer()

                    Button(role: .destructive) {
                        viewModel.deleteSelectedScene()
                    } label: {
                        Image(systemName: "trash")
                    }
                }
                .controlSize(.small)

                Divider()

                Text("SCENE TEXTS & CONTENT")
                    .font(.caption2.bold())
                    .foregroundStyle(.secondary)

                let paramKeys = scene.params.keys.sorted()
                ForEach(paramKeys, id: \.self) { key in
                    if case .string(let currentVal) = scene.params[key] {
                        labeledField(formatParamLabel(key), text: Binding(
                            get: { viewModel.project.scenes[idx].params[key]?.stringValue ?? currentVal },
                            set: {
                                viewModel.project.scenes[idx].params[key] = .string($0)
                                viewModel.persistAndNotify(action: "Edit Scene Text", coalesce: true)
                            }
                        ))
                    } else if case .array(let arr) = scene.params[key] {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(formatParamLabel(key))
                                .font(.caption.bold())
                            ForEach(Array(arr.enumerated()), id: \.offset) { itemIdx, itemVal in
                                if case .string(let strVal) = itemVal {
                                    TextField("Item \(itemIdx + 1)", text: Binding(
                                        get: {
                                            if case .array(let latest)? = viewModel.project.scenes[idx].params[key],
                                               itemIdx < latest.count,
                                               let s = latest[itemIdx].stringValue {
                                                return s
                                            }
                                            return strVal
                                        },
                                        set: { newStr in
                                            var updated = viewModel.project.scenes[idx].params[key]?.arrayValue ?? arr
                                            if itemIdx < updated.count {
                                                updated[itemIdx] = .string(newStr)
                                                viewModel.project.scenes[idx].params[key] = .array(updated)
                                                viewModel.persistAndNotify(action: "Edit Scene Text", coalesce: true)
                                            }
                                        }
                                    ))
                                    .textFieldStyle(.roundedBorder)
                                }
                            }
                        }
                    }
                }

                Divider()

                VStack(alignment: .leading, spacing: 8) {
                    Text("CANVAS DRAG & DROP")
                        .font(.caption2.bold())
                        .foregroundStyle(.secondary)
                    Text("Drag any text or card directly on the video preview to reposition it.")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    if let offsets = scene.offsets, !offsets.isEmpty {
                        Button {
                            viewModel.resetSceneOffsets(at: idx)
                        } label: {
                            Label("Reset Moved Positions (\(offsets.count))", systemImage: "arrow.counterclockwise")
                                .frame(maxWidth: .infinity)
                        }
                        .controlSize(.small)
                    }
                }
            }
        } else {
            Text("Select a scene block on the timeline to inspect.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private var brandInspector: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("BRAND & CTA PROPS")
                .font(.caption2.bold())
                .foregroundStyle(.secondary)

            labeledField("Brand Name", text: Binding(
                get: { viewModel.project.composition.brandName },
                set: { viewModel.project.composition.brandName = $0; viewModel.persistAndNotify(action: "Brand Name", coalesce: true) }
            ))

            labeledField("Website URL", text: Binding(
                get: { viewModel.project.composition.websiteUrl },
                set: { viewModel.project.composition.websiteUrl = $0; viewModel.persistAndNotify(action: "Website URL", coalesce: true) }
            ))

            labeledField("Headline Tag", text: Binding(
                get: { viewModel.project.composition.headlineTag },
                set: { viewModel.project.composition.headlineTag = $0; viewModel.persistAndNotify(action: "Headline Tag", coalesce: true) }
            ))

            labeledField("CTA Button", text: Binding(
                get: { viewModel.project.composition.ctaText },
                set: { viewModel.project.composition.ctaText = $0; viewModel.persistAndNotify(action: "CTA Text", coalesce: true) }
            ))

            Toggle("Brand end card (logo / CTA at the end)", isOn: Binding(
                get: { viewModel.project.composition.effectiveBrandEndCardEnabled },
                set: {
                    viewModel.project.composition.brandEndCardEnabled = $0
                    viewModel.persistAndNotify(action: "Brand End Card")
                }
            ))
            .font(.caption)
            Text(viewModel.project.composition.effectiveBrandEndCardEnabled
                 ? "Video finishes with the brand end card."
                 : "No brand end card — ends on the last content scene.")
                .font(.caption).foregroundStyle(.secondary)

            Toggle("Captions (running subtitles at the bottom)", isOn: Binding(
                get: { viewModel.project.composition.effectiveCaptionsEnabled },
                set: {
                    viewModel.project.composition.captionsEnabled = $0
                    viewModel.persistAndNotify(action: "Captions")
                }
            ))
            .font(.caption)
            Text(viewModel.project.composition.effectiveCaptionsEnabled
                 ? "Captions run at the bottom, timed from the voice alignment."
                 : "No caption overlays in this video.")
                .font(.caption).foregroundStyle(.secondary)

            Divider()
            Text("EXPORT FORMATS")
                .font(.caption2.bold())
                .foregroundStyle(.secondary)
            ForEach(ExportFormat.allCases) { format in
                Toggle(isOn: Binding(
                    get: { viewModel.project.composition.effectiveExportFormats.contains(format) },
                    set: { on in
                        var current = Set(viewModel.project.composition.effectiveExportFormats)
                        if on { current.insert(format) } else { current.remove(format) }
                        if !current.isEmpty {
                            viewModel.project.composition.exportFormats = ExportFormat.normalized(Array(current))
                            viewModel.persistAndNotify(action: "Export Formats")
                        }
                    }
                )) {
                    Text(format.displayName).font(.caption)
                }
                .toggleStyle(.checkbox)
            }

            Text("EXPORT QUALITY")
                .font(.caption2.bold())
                .foregroundStyle(.secondary)
            Picker("Export Quality", selection: Binding(
                get: { viewModel.project.composition.effectiveExportQuality },
                set: {
                    viewModel.project.composition.exportQuality = $0
                    viewModel.persistAndNotify(action: "Export Quality")
                }
            )) {
                ForEach(ExportQuality.allCases) { quality in
                    Text(quality.displayName).tag(quality)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            Divider()
            Text("SCENE PLAN (AUDIO-FIRST)")
                .font(.caption2.bold())
                .foregroundStyle(.secondary)
            Text("Target scene length")
                .font(.caption.bold())
            Picker("Target Scene Length", selection: Binding(
                get: { viewModel.project.composition.effectiveTargetSceneSeconds },
                set: {
                    viewModel.project.composition.targetSceneSeconds = $0
                    viewModel.persistAndNotify(action: "Target Scene Length")
                }
            )) {
                Text("4s").tag(4.0)
                Text("6s").tag(6.0)
                Text("8s").tag(8.0)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            if let note = viewModel.scenePlanNote {
                Label(note, systemImage: "film.stack")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Text("Scene count is suggested from the real audio duration after sync (approximate, never forced). Audio is never cut or shortened.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Divider()
            Text("FORMAT PRESET")
                .font(.caption2.bold())
                .foregroundStyle(.secondary)
            Text("Canvas \(viewModel.project.composition.width)x\(viewModel.project.composition.height)")
                .font(.caption).foregroundStyle(.secondary)

            // Every ratio at 1080p and 4K; picking one also sets the
            // matching export quality default.
            ForEach(VideoAspectPreset.allCases.filter { $0 != .vertical720 }) { preset in
                Button(preset.displayName) {
                    viewModel.project.composition.width = preset.width
                    viewModel.project.composition.height = preset.height
                    viewModel.project.composition.exportQuality = preset.exportQuality
                    if let match = ExportFormat.matching(width: preset.width, height: preset.height) {
                        viewModel.project.composition.exportFormats = [match]
                    }
                    viewModel.persistAndNotify(action: "Change Resolution")
                }
                .controlSize(.small)
            }
            Button(VideoAspectPreset.vertical720.displayName) {
                viewModel.project.composition.width = VideoAspectPreset.vertical720.width
                viewModel.project.composition.height = VideoAspectPreset.vertical720.height
                viewModel.project.composition.exportQuality = .p720
                viewModel.project.composition.exportFormats = [.vertical9x16]
                viewModel.persistAndNotify(action: "Change Resolution")
            }
            .controlSize(.small)
        }
    }

    @State private var showAudioImporter = false
    @State private var replaceAudioTrackId: String?

    @ViewBuilder
    private var audioInspector: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("VOICE & AUDIO LAYERS")
                    .font(.caption2.bold())
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    showAudioImporter = true
                } label: {
                    Label("Add Audio", systemImage: "plus")
                }
                .controlSize(.small)
            }

            if viewModel.project.audioTracks.isEmpty {
                Text("Add your generated voiceover or other audio (.mp3 / .wav / .m4a). Files are copied into the project audio/ folder; adding audio never retimes your timeline.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(Array(viewModel.project.audioTracks.enumerated()), id: \.element.id) { idx, track in
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("A\(idx + 1): \(track.name)")
                                .font(.subheadline.bold())
                                .lineLimit(1)
                            Spacer()
                            Button {
                                replaceAudioTrackId = track.id
                                showAudioImporter = true
                            } label: {
                                Image(systemName: "arrow.triangle.2.circlepath")
                                    .font(.caption)
                            }
                            .buttonStyle(.plain)
                            .help("Replace this audio file")
                            Button(role: .destructive) {
                                viewModel.removeAudioTrack(id: track.id)
                            } label: {
                                Image(systemName: "trash")
                                    .font(.caption)
                            }
                            .buttonStyle(.plain)
                        }

                        HStack {
                            Text("Volume")
                                .font(.caption)
                            Slider(
                                value: Binding(
                                    get: { track.volume },
                                    set: { viewModel.updateAudioVolume(id: track.id, volume: $0) }
                                ),
                                in: 0...1
                            )
                            Text("\(Int(track.volume * 100))%")
                                .font(.caption.monospacedDigit())
                                .frame(width: 36, alignment: .trailing)
                        }

                        HStack {
                            let startSec = Double(track.startFrame) / Double(max(1, viewModel.project.composition.fps))
                            Text("Start Offset")
                                .font(.caption)
                            Spacer()
                            Stepper(
                                String(format: "%.2fs", startSec),
                                value: Binding(
                                    get: { track.startFrame },
                                    set: { viewModel.updateAudioStartFrame(id: track.id, startFrame: $0) }
                                ),
                                in: 0...36000,
                                step: 15
                            )
                        }

                        Text("\(track.detectedPausesSec.count) pauses detected")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    .padding(10)
                    .background(
                        RoundedRectangle(cornerRadius: 8)
                            .fill(viewModel.selectedAudioId == track.id ? Color.green.opacity(0.12) : Color.secondary.opacity(0.08))
                    )
                    .onTapGesture {
                        viewModel.selectedAudioId = track.id
                    }
                }

            }
        }
        .fileImporter(
            isPresented: $showAudioImporter,
            allowedContentTypes: [.audio, .wav, .mp3, .mpeg4Audio],
            allowsMultipleSelection: false
        ) { result in
            if case .success(let urls) = result, let url = urls.first {
                viewModel.importAudio(from: url, replacingTrackId: replaceAudioTrackId)
            }
            replaceAudioTrackId = nil
        }
    }

    private func labeledField(_ title: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption.bold())
            TextField(title, text: text)
                .textFieldStyle(.roundedBorder)
        }
    }

    private func formatParamLabel(_ key: String) -> String {
        var result = ""
        for ch in key {
            if ch.isUppercase && !result.isEmpty {
                result.append(" ")
            }
            result.append(ch)
        }
        return result.prefix(1).uppercased() + result.dropFirst()
    }
}
