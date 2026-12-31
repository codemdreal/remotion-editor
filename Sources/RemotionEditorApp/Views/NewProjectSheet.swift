import SwiftUI
import SharedCore
import AppKit
import UniformTypeIdentifiers

public struct NewProjectSheet: View {
    @ObservedObject var viewModel: EditorViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var projectName: String = "video-2"
    @State private var parentFolder: URL = AppPaths.defaultProjectsURL
    /// "__from_sample__" = no template, build from my sample video.
    @State private var selectedTemplatePath: String = "__from_sample__"
    @State private var sampleFileURL: URL?
    private var fromSample: Bool { selectedTemplatePath == "__from_sample__" }
    @State private var aspectPreset: VideoAspectPreset = .vertical720
    @State private var customWidth: Int = 720
    @State private var customHeight: Int = 1280
    @State private var useCustomResolution: Bool = false
    @State private var fps: Int = 60
    @State private var targetDurationSeconds: Int = 60
    @State private var durationMode: DurationMode = .flexible
    @State private var durationToleranceSeconds: Int = 30
    @State private var durationMinSeconds: Int = 30
    @State private var durationMaxSeconds: Int = 120
    private var durationSpec: DurationSpec {
        DurationSpec(mode: durationMode, targetSeconds: targetDurationSeconds,
                     toleranceSeconds: durationToleranceSeconds,
                     minSeconds: durationMinSeconds, maxSeconds: durationMaxSeconds)
    }
    @State private var exportFormats: Set<ExportFormat> = [.vertical9x16]
    @State private var exportQuality: ExportQuality = .p720
    @State private var brandEndCardEnabled: Bool = true
    @State private var captionsEnabled: Bool = true
    @State private var brandName: String = "My Brand"
    @State private var websiteUrl: String = "www.example.com"
    @State private var ctaText: String = "Get Started"

    // Auto-Script & Multi-Language Options
    @State private var scriptSource: ScriptSource = .aiGenerated
    @State private var sfxEnabled: Bool = true
    @State private var userScript: String = ""
    @State private var scriptTopic: String = ""
    @State private var scriptNotes: String = ""
    private var autoWriteScript: Bool { scriptSource == .aiGenerated }
    @State private var selectedLanguages: [LanguageAllocation] = [
        LanguageAllocation(code: "en", name: "English", nativeName: "English", ratioPercent: 100)
    ]

    @State private var openInAntigravityAfterCreate: Bool = false
    @State private var errorMsg: String?

    public var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("New Video Project", systemImage: "film.fill")
                    .font(.title3.bold())
                Spacer()
                Button("Cancel") { dismiss() }
            }

            Divider()

            Form {
                Section("Project & Location") {
                    TextField("Project Name", text: $projectName)

                    Picker("Start From", selection: $selectedTemplatePath) {
                        Text("From my sample video (no template)").tag("__from_sample__")
                        ForEach(viewModel.availableTemplates) { tpl in
                            Text(tpl.name).tag(tpl.path)
                        }
                    }
                    if fromSample {
                        Text("No template scenes. AI first analyses your sample video (style, motion, layout, pacing), then builds the video from scratch in that style. Your logo/assets from assets/ replace the sample branding.")
                            .font(.caption).foregroundStyle(.secondary)
                        HStack {
                            Text(sampleFileURL?.lastPathComponent ?? "Sample video: add now or later in sample/")
                                .font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                            Spacer()
                            Button(sampleFileURL == nil ? "Choose Sample..." : "Change...") { chooseSampleFile() }
                                .controlSize(.small)
                            if sampleFileURL != nil {
                                Button("Clear") { sampleFileURL = nil }.controlSize(.small)
                            }
                        }
                    }

                    HStack {
                        Text("Save In")
                        Spacer()
                        Text(parentFolder.path)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.head)
                        Button("Choose...") {
                            chooseParentFolder()
                        }
                        .controlSize(.small)
                    }
                }

                Section("Video Ratio, Resolution & Length") {
                    Picker("Aspect Preset", selection: $aspectPreset) {
                        ForEach(VideoAspectPreset.allCases) { preset in
                            Text(preset.displayName).tag(preset)
                        }
                    }
                    .onChange(of: aspectPreset) { _, newVal in
                        customWidth = newVal.width
                        customHeight = newVal.height
                        // Default export format + quality follow the preset
                        // (a 4K preset defaults to 4K export).
                        if let match = ExportFormat.matching(width: newVal.width, height: newVal.height) {
                            exportFormats = [match]
                        }
                        exportQuality = newVal.exportQuality
                    }

                    Picker("Export Quality", selection: $exportQuality) {
                        ForEach(ExportQuality.allCases) { quality in
                            Text(quality.displayName).tag(quality)
                        }
                    }
                    .pickerStyle(.segmented)

                    VStack(alignment: .leading, spacing: 6) {
                        Text("Export formats (multi-format, render any combination)")
                            .font(.caption.bold())
                        ForEach(ExportFormat.allCases) { format in
                            Toggle(isOn: Binding(
                                get: { exportFormats.contains(format) },
                                set: { on in
                                    if on { exportFormats.insert(format) }
                                    else { exportFormats.remove(format) }
                                }
                            )) {
                                Text(format.displayName(quality: exportQuality)).font(.caption)
                            }
                            .toggleStyle(.checkbox)
                        }
                        if exportFormats.isEmpty {
                            Label("Select at least one export format.", systemImage: "exclamationmark.circle")
                                .font(.caption).foregroundStyle(.orange)
                        }
                        Text("One project exports to every ticked format (outputs named -16x9.mp4, -9x16.mp4, ...). Scenes are designed responsive with per-format text safe zones.")
                            .font(.caption).foregroundStyle(.secondary)
                    }

                    Toggle("Custom Resolution", isOn: $useCustomResolution)
                    if useCustomResolution {
                        HStack {
                            TextField("Width", value: $customWidth, format: .number)
                                .textFieldStyle(.roundedBorder)
                            Text("×")
                            TextField("Height", value: $customHeight, format: .number)
                                .textFieldStyle(.roundedBorder)
                        }
                    }

                    Picker("Frame Rate", selection: $fps) {
                        Text("60 fps (Ultra Smooth)").tag(60)
                        Text("30 fps (Standard)").tag(30)
                    }

                    Picker("Video Length", selection: $durationMode) {
                        ForEach(DurationMode.allCases) { mode in
                            Text(mode.displayName).tag(mode)
                        }
                    }
                    if durationMode == .flexible {
                        HStack {
                            Text("Target")
                            Spacer()
                            ForEach([30, 45, 60, 90, 120], id: \.self) { sec in
                                Button("\(sec)s") { targetDurationSeconds = sec }
                                    .buttonStyle(.bordered)
                                    .tint(targetDurationSeconds == sec ? .green : .secondary)
                                    .controlSize(.small)
                            }
                            Stepper("", value: $targetDurationSeconds, in: 5...1800, step: 5).labelsHidden()
                            Text("\(targetDurationSeconds)s").font(.caption.monospacedDigit()).frame(width: 44, alignment: .trailing)
                        }
                        HStack {
                            Text("Plus/minus")
                            Spacer()
                            ForEach([10, 20, 30, 40, 60], id: \.self) { sec in
                                Button("±\(sec)") { durationToleranceSeconds = sec }
                                    .buttonStyle(.bordered)
                                    .tint(durationToleranceSeconds == sec ? .green : .secondary)
                                    .controlSize(.small)
                            }
                            Stepper("", value: $durationToleranceSeconds, in: 0...1800, step: 5).labelsHidden()
                            Text("±\(durationToleranceSeconds)s").font(.caption.monospacedDigit()).frame(width: 44, alignment: .trailing)
                        }
                    } else if durationMode == .range {
                        HStack {
                            Text("Min")
                            Stepper("\(durationMinSeconds)s", value: $durationMinSeconds, in: 5...3600, step: 5)
                            Text("Max")
                            Stepper("\(durationMaxSeconds)s", value: $durationMaxSeconds, in: 5...3600, step: 5)
                        }
                        if durationMinSeconds > durationMaxSeconds {
                            Label("Min must be less than or equal to Max.", systemImage: "exclamationmark.circle")
                                .font(.caption).foregroundStyle(.orange)
                        }
                    }
                    Text("Length is flexible: \(durationSpec.displayLabel). All topics and animations must be covered — content is never cut to hit exact seconds. The finished audio decides the final length.")
                        .font(.caption).foregroundStyle(.secondary)
                }

                Section("Step 1 — Script (before any video)") {
                    Picker("Script source", selection: $scriptSource) {
                        ForEach(ScriptSource.allCases) { source in
                            Text(source.displayName).tag(source)
                        }
                    }
                    .pickerStyle(.radioGroup)

                    if scriptSource == .aiGenerated {
                        labeledTextArea(
                            title: "Topic — what is this video about? (required)",
                            placeholder: "Write the topic here. Example: How our CRM saves a small business 10 hours a week",
                            text: $scriptTopic,
                            minHeight: 90
                        )
                        labeledTextArea(
                            title: "Angle / notes (optional)",
                            placeholder: "Audience, offer, must-say points...",
                            text: $scriptNotes,
                            minHeight: 56
                        )
                        if let topicError = CompositionSettings.topicValidationError(source: scriptSource, topic: scriptTopic) {
                            Label(topicError, systemImage: "exclamationmark.circle")
                                .font(.caption)
                                .foregroundStyle(.orange)
                        }
                        Text("A timestamped, plain + ElevenLabs expression script is generated on this topic. You can edit it in the app before making audio.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        labeledTextArea(
                            title: "Your script",
                            placeholder: "Paste your script here. The app follows it exactly and adds timestamps.",
                            text: $userScript,
                            minHeight: 140
                        )
                    }

                    Toggle("Add SFX over my audio (Whoosh / Tick / Sting)", isOn: $sfxEnabled)
                    Text("Whoosh at one-third volume on scene changes. Pop sounds are never used.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text("Step 2: make audio from the script anywhere, drop it in the project audio/ folder. Scenes then retime to the real voice. Rendering stays locked until audio is synced.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Section("Languages") {

                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Video & Script Languages (Multi-Select)")
                                .font(.caption.bold())
                            Spacer()
                            if selectedLanguages.count > 1 {
                                Button("Equal Split") {
                                    equalizeRatios()
                                }
                                .controlSize(.mini)
                            }
                        }

                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 145), spacing: 6)], alignment: .leading, spacing: 6) {
                            ForEach(VideoLanguage.allMajor) { lang in
                                let isSelected = selectedLanguages.contains(where: { $0.code == lang.code })
                                Toggle(isOn: Binding(
                                    get: { isSelected },
                                    set: { checked in toggleLanguage(lang, checked: checked) }
                                )) {
                                    Text(lang.displayLabel)
                                        .font(.caption)
                                        .lineLimit(1)
                                }
                                .toggleStyle(.checkbox)
                            }
                        }
                    }

                    if !selectedLanguages.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text("LANGUAGE RATIO")
                                    .font(.caption2.bold())
                                    .foregroundStyle(.secondary)
                                Spacer()
                                let sum = selectedLanguages.reduce(0) { $0 + $1.ratioPercent }
                                Text("Total: \(sum)%")
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(sum == 100 ? .green : .orange)
                            }

                            ForEach(Array(selectedLanguages.enumerated()), id: \.element.code) { idx, alloc in
                                HStack(spacing: 8) {
                                    Text(alloc.displayLabel)
                                        .font(.caption)
                                        .frame(width: 140, alignment: .leading)
                                        .lineLimit(1)
                                    Slider(
                                        value: Binding(
                                            get: { Double(selectedLanguages[idx].ratioPercent) },
                                            set: { updateRatio(at: idx, newValue: Int($0)) }
                                        ),
                                        in: 5...100,
                                        step: 5
                                    )
                                    Text("\(alloc.ratioPercent)%")
                                        .font(.caption.monospacedDigit())
                                        .frame(width: 40, alignment: .trailing)
                                }
                            }
                        }
                        .padding(.top, 4)
                    }
                }

                Section("Brand Quick-Start") {
                    TextField("Brand Name", text: $brandName)
                    TextField("Website URL", text: $websiteUrl)
                    TextField("CTA Button", text: $ctaText)
                    Toggle("Brand end card (logo / CTA at the end)", isOn: $brandEndCardEnabled)
                    Text(brandEndCardEnabled
                         ? "Video finishes with the brand end card."
                         : "No brand end card — video ends on the last content scene. You can change this later in the project.")
                        .font(.caption).foregroundStyle(.secondary)
                    Toggle("Captions (running subtitles at the bottom)", isOn: $captionsEnabled)
                    Text(captionsEnabled
                         ? "Spoken words run as captions at the bottom, timed from the voice alignment."
                         : "No caption overlays. You can change this later in the project.")
                        .font(.caption).foregroundStyle(.secondary)
                }

                Section("Auto-Created Structure") {
                    let cleanName = sanitizedName
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(parentFolder.lastPathComponent)/\(cleanName)/")
                            .font(.caption.bold().monospaced())
                        Text("├── codes/       (Remotion src, public, package.json)")
                            .font(.caption2.monospaced())
                            .foregroundStyle(.secondary)
                        Text("├── outputs/     (Rendered MP4 exports)")
                            .font(.caption2.monospaced())
                            .foregroundStyle(.secondary)
                        Text(fromSample ? "├── sample/      (YOUR sample video — AI analyses this, builds in its style)" : "├── sample/      (Reference video — style comes from here)")
                            .font(.caption2.monospaced())
                            .foregroundStyle(fromSample ? .green : .secondary)
                        Text("├── assets/      (Your logo/images/clips — used in video)")
                            .font(.caption2.monospaced())
                            .foregroundStyle(.secondary)
                        Text("├── scripts/     (Timestamped + plain + ElevenLabs expression, editable)")
                            .font(.caption2.monospaced())
                            .foregroundStyle(.green)
                        Text("├── audio/       (Drop voiceover.mp3 here — master clock)")
                            .font(.caption2.monospaced())
                            .foregroundStyle(.green)
                        Text("├── .mcp.json    (Antigravity MCP pre-configured)")
                            .font(.caption2.monospaced())
                            .foregroundStyle(.green)
                        Text("├── .agents/skills/ (Remotion best-practices skill for coding agents)")
                            .font(.caption2.monospaced())
                            .foregroundStyle(.green)
                        Text("├── AGENTS.md    (Specs, languages, workflow rules)")
                            .font(.caption2.monospaced())
                            .foregroundStyle(.green)
                        Text("└── README.md    (\(aspectPreset.ratioLabel), \(finalWidth)×\(finalHeight), \(durationSpec.displayLabel) @ \(fps)fps)")
                            .font(.caption2.monospaced())
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .formStyle(.grouped)

            if let errorMsg {
                Text(errorMsg)
                    .font(.caption)
                    .foregroundStyle(.red)
            }

            HStack {
                Toggle("Also open in Antigravity IDE", isOn: $openInAntigravityAfterCreate)
                    .font(.caption)
                Spacer()
                Button("Create Project") {
                    createProject()
                }
                .buttonStyle(.borderedProminent)
                .tint(.green)
                .disabled(sanitizedName.isEmpty || exportFormats.isEmpty || (durationMode == .range && durationMinSeconds > durationMaxSeconds) || CompositionSettings.topicValidationError(source: scriptSource, topic: scriptTopic) != nil)
            }
        }
        .padding(20)
        .frame(width: 680, height: 860)
        .onAppear {
            viewModel.refreshTemplates()
            if !fromSample && !viewModel.availableTemplates.contains(where: { $0.path == selectedTemplatePath }) {
                selectedTemplatePath = "__from_sample__"
            }
            suggestUniqueProjectName()
        }
    }

    /// Big, unmissable multi-line writing area with label + placeholder.
    @ViewBuilder
    private func labeledTextArea(title: String, placeholder: String, text: Binding<String>, minHeight: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.callout.bold())
            ZStack(alignment: .topLeading) {
                TextEditor(text: text)
                    .font(.body)
                    .frame(minHeight: minHeight)
                    .padding(4)
                if text.wrappedValue.isEmpty {
                    Text(placeholder)
                        .font(.body)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 12)
                        .allowsHitTesting(false)
                }
            }
            .background(Color(nsColor: .textBackgroundColor))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.secondary.opacity(0.45), lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: 8))
        }
        .padding(.vertical, 4)
    }

    private var sanitizedName: String {
        projectName.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var finalWidth: Int {
        useCustomResolution ? max(128, customWidth) : aspectPreset.width
    }

    private var finalHeight: Int {
        useCustomResolution ? max(128, customHeight) : aspectPreset.height
    }

    private func toggleLanguage(_ lang: VideoLanguage, checked: Bool) {
        if checked {
            if !selectedLanguages.contains(where: { $0.code == lang.code }) {
                selectedLanguages.append(LanguageAllocation(code: lang.code, name: lang.name, nativeName: lang.nativeName, ratioPercent: 0))
                equalizeRatios()
            }
        } else {
            if selectedLanguages.count > 1 {
                selectedLanguages.removeAll(where: { $0.code == lang.code })
                equalizeRatios()
            }
        }
    }

    private func equalizeRatios() {
        let count = selectedLanguages.count
        guard count > 0 else { return }
        let base = 100 / count
        let rem = 100 % count
        for i in 0..<count {
            selectedLanguages[i].ratioPercent = base + (i == 0 ? rem : 0)
        }
    }

    private func updateRatio(at index: Int, newValue: Int) {
        guard index >= 0 && index < selectedLanguages.count else { return }
        let clamped = min(100, max(5, newValue))
        selectedLanguages[index].ratioPercent = clamped
        if selectedLanguages.count == 2 {
            let other = index == 0 ? 1 : 0
            selectedLanguages[other].ratioPercent = max(5, 100 - clamped)
        }
    }

    private func suggestUniqueProjectName() {
        if let root = viewModel.projectRootDirectory,
           root.path != EditorViewModel.defaultTemplateURL.path,
           root.path != EditorViewModel.blankTemplateURL.path {
            let candidateParent = root.deletingLastPathComponent()
            if FileManager.default.fileExists(atPath: candidateParent.path) {
                parentFolder = candidateParent
            }
        }
        var idx = 2
        while FileManager.default.fileExists(atPath: parentFolder.appendingPathComponent("video-\(idx)").path) {
            idx += 1
        }
        projectName = "video-\(idx)"
    }

    private func chooseSampleFile() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.movie, .video, .mpeg4Movie, .quickTimeMovie]
        if panel.runModal() == .OK { sampleFileURL = panel.url }
    }

    private func chooseParentFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.directoryURL = parentFolder
        if panel.runModal() == .OK, let url = panel.url {
            parentFolder = url
        }
    }

    private func createProject() {
        let rootURL = parentFolder.appendingPathComponent(sanitizedName)
        let chosenTpl = fromSample ? nil : viewModel.availableTemplates.first(where: { $0.path == selectedTemplatePath })
        let isBlank = chosenTpl?.isBlankStarter ?? true
        let customURL = (fromSample || isBlank) ? nil : URL(fileURLWithPath: selectedTemplatePath)
        let kind: ProjectTemplateKind = isBlank ? .blank : (chosenTpl?.name == "SaasPromoTemplate" ? .seoPromo : .blank)

        do {
            try viewModel.createStructuredVideoProject(
                name: sanitizedName,
                rootURL: rootURL,
                templateKind: kind,
                customTemplateURL: customURL,
                width: finalWidth,
                height: finalHeight,
                fps: fps,
                targetDurationSeconds: durationSpec.planningSeconds,
                brandName: brandName,
                websiteUrl: websiteUrl,
                ctaText: ctaText,
                ratioLabel: useCustomResolution ? "Custom" : aspectPreset.ratioLabel,
                autoWriteScript: autoWriteScript,
                scriptTopic: scriptTopic,
                scriptNotes: scriptNotes,
                languages: selectedLanguages,
                scriptSource: scriptSource,
                sfxEnabled: sfxEnabled,
                userScript: userScript,
                templateMode: fromSample ? .fromSample : .template,
                sampleFileURL: fromSample ? sampleFileURL : nil,
                duration: durationSpec,
                exportFormats: Array(exportFormats),
                brandEndCardEnabled: brandEndCardEnabled,
                exportQuality: exportQuality,
                captionsEnabled: captionsEnabled
            )
            if openInAntigravityAfterCreate {
                viewModel.openInAntigravityIDE()
            }
            dismiss()
        } catch {
            errorMsg = error.localizedDescription
        }
    }
}
