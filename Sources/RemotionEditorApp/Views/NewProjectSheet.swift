import SwiftUI
import SharedCore
import AppKit

public struct NewProjectSheet: View {
    @ObservedObject var viewModel: EditorViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var projectName: String = "video-2"
    @State private var parentFolder: URL = URL(fileURLWithPath: "/Users/mdreal/DND/Video")
    @State private var selectedTemplatePath: String = EditorViewModel.blankTemplateURL.path
    @State private var aspectPreset: VideoAspectPreset = .vertical720
    @State private var customWidth: Int = 720
    @State private var customHeight: Int = 1280
    @State private var useCustomResolution: Bool = false
    @State private var fps: Int = 60
    @State private var targetDurationSeconds: Int = 45
    @State private var brandName: String = "My Brand"
    @State private var websiteUrl: String = "www.example.com"
    @State private var ctaText: String = "Get Started"

    // Auto-Script & Multi-Language Options
    @State private var autoWriteScript: Bool = true
    @State private var scriptTopic: String = ""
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

                    Picker("Template", selection: $selectedTemplatePath) {
                        ForEach(viewModel.availableTemplates) { tpl in
                            Text(tpl.name).tag(tpl.path)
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

                    HStack {
                        Text("Target Duration")
                        Spacer()
                        ForEach([15, 30, 45, 60, 90], id: \.self) { sec in
                            Button("\(sec)s") {
                                targetDurationSeconds = sec
                            }
                            .buttonStyle(.bordered)
                            .tint(targetDurationSeconds == sec ? .green : .secondary)
                            .controlSize(.small)
                        }
                        Stepper("\(targetDurationSeconds)s", value: $targetDurationSeconds, in: 5...600, step: 5)
                            .labelsHidden()
                        Text("\(targetDurationSeconds)s")
                            .font(.caption.monospacedDigit())
                            .frame(width: 36, alignment: .trailing)
                    }
                }

                Section("Voiceover Script & Languages") {
                    Toggle("Auto-write script (with & without timestamps)", isOn: $autoWriteScript)

                    if autoWriteScript {
                        TextField("Script Topic / Product Offer (optional)", text: $scriptTopic)
                    }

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
                        Text("├── sample/      (Reference videos & assets)")
                            .font(.caption2.monospaced())
                            .foregroundStyle(.secondary)
                        Text("├── scripts/     (Timed + clean voiceover script files)")
                            .font(.caption2.monospaced())
                            .foregroundStyle(autoWriteScript ? .green : .secondary)
                        Text("├── .mcp.json    (Antigravity MCP pre-configured)")
                            .font(.caption2.monospaced())
                            .foregroundStyle(.green)
                        Text("├── AGENTS.md    (Specs, languages, & /remotion skills)")
                            .font(.caption2.monospaced())
                            .foregroundStyle(.green)
                        Text("└── README.md    (\(aspectPreset.ratioLabel), \(finalWidth)×\(finalHeight), \(targetDurationSeconds)s @ \(fps)fps)")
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
                .disabled(sanitizedName.isEmpty)
            }
        }
        .padding(20)
        .frame(width: 620, height: 740)
        .onAppear {
            viewModel.refreshTemplates()
            if !viewModel.availableTemplates.contains(where: { $0.path == selectedTemplatePath }) {
                selectedTemplatePath = viewModel.availableTemplates.first?.path ?? EditorViewModel.blankTemplateURL.path
            }
            suggestUniqueProjectName()
        }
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
        let chosenTpl = viewModel.availableTemplates.first(where: { $0.path == selectedTemplatePath })
        let isBlank = chosenTpl?.isBlankStarter ?? true
        let customURL = isBlank ? nil : URL(fileURLWithPath: selectedTemplatePath)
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
                targetDurationSeconds: targetDurationSeconds,
                brandName: brandName,
                websiteUrl: websiteUrl,
                ctaText: ctaText,
                ratioLabel: useCustomResolution ? "Custom" : aspectPreset.ratioLabel,
                autoWriteScript: autoWriteScript,
                scriptTopic: scriptTopic,
                languages: selectedLanguages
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
