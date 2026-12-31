import XCTest
@testable import SharedCore

final class SharedCoreTests: XCTestCase {

    // MARK: Project JSON round-trip + partial manifest defaults
    func testProjectRoundTrip() throws {
        var project = RemotionProject(projectName: "টেস্ট ভিডিও", scenes: RemotionProject.defaultSeoScenes())
        project.composition.brandName = "DIGI5 LTD"
        let data = try JSONEncoder().encode(project)
        let decoded = try JSONDecoder().decode(RemotionProject.self, from: data)
        XCTAssertEqual(decoded, project)
    }

    func testPartialManifestDecodesWithDefaults() throws {
        let json = Data(#"{"projectName":"External","scenes":[{"id":"scene-01-intro","type":"BinanceIntroScene","durationFrames":120}]}"#.utf8)
        let decoded = try JSONDecoder().decode(RemotionProject.self, from: json)
        XCTAssertEqual(decoded.projectName, "External")
        XCTAssertEqual(decoded.scenes.first?.id, "scene-01-intro")
        XCTAssertEqual(decoded.scenes.first?.type.rawValue, "BinanceIntroScene")
        XCTAssertEqual(decoded.composition.id, "MainVideo")
    }

    func testTotalDurationSubtractsTransitionOverlap() {
        let project = RemotionProject(scenes: RemotionProject.defaultSeoScenes())
        let raw = project.scenes.reduce(0) { $0 + $1.durationFrames }
        XCTAssertLessThan(project.totalDurationFrames, raw)
        XCTAssertGreaterThanOrEqual(project.totalDurationFrames, 60)
        XCTAssertEqual(project.sceneStartFrame(at: 0), 0)
    }

    // MARK: Script generation
    func testScriptGeneratorBanglaAndTimestamps() {
        let gen = ScriptGenerator().generate(
            projectName: "Demo", brandName: "DIGI5 LTD", websiteUrl: "digi5.net",
            ctaText: "শুরু করুন", topic: "SEO", targetDurationSeconds: 45,
            languages: [LanguageAllocation(code: "bn", name: "Bangla", nativeName: "বাংলা", ratioPercent: 100)]
        )
        XCTAssertTrue(gen.withTimestamps.contains("[00:00 -"))
        XCTAssertTrue(gen.withTimestamps.contains("Bangla"))
        XCTAssertFalse(gen.cleanWithoutTimestamps.contains("[00:"))
        XCTAssertTrue(gen.cleanWithoutTimestamps.contains("digi5.net"))
    }

    func testScriptGeneratorLanguageRatioSplit() {
        let gen = ScriptGenerator().generate(
            projectName: "Demo", brandName: "Brand", websiteUrl: "example.com",
            ctaText: "Start", topic: "", targetDurationSeconds: 60,
            languages: [
                LanguageAllocation(code: "bn", name: "Bangla", nativeName: "বাংলা", ratioPercent: 50),
                LanguageAllocation(code: "en", name: "English", nativeName: "English", ratioPercent: 50),
            ]
        )
        XCTAssertTrue(gen.withTimestamps.contains("Bangla (50%)"))
        XCTAssertTrue(gen.withTimestamps.contains("English (50%)"))
    }

    // MARK: Pause detection (pure)
    func testDetectPausesFindsSilenceGap() {
        let sr = 1000.0
        var samples = [Float](repeating: 0.5, count: 1000)   // 1s loud
        samples += [Float](repeating: 0.0, count: 600)       // 0.6s silence
        samples += [Float](repeating: 0.5, count: 1000)      // 1s loud
        let pauses = AudioAnalyzer.detectPauses(samples: samples, sampleRate: sr)
        XCTAssertEqual(pauses.count, 1)
        XCTAssertEqual(pauses.first ?? 0, 1.3, accuracy: 0.05)
    }

    func testDetectPausesIgnoresShortGapAndEmpty() {
        let sr = 1000.0
        var samples = [Float](repeating: 0.5, count: 500)
        samples += [Float](repeating: 0.0, count: 100)       // 0.1s < 0.22s min
        samples += [Float](repeating: 0.5, count: 500)
        XCTAssertTrue(AudioAnalyzer.detectPauses(samples: samples, sampleRate: sr).isEmpty)
        XCTAssertTrue(AudioAnalyzer.detectPauses(samples: [], sampleRate: sr).isEmpty)
    }

    // MARK: Paths are portable
    func testAppPathsHaveNoPersonalHardcoding() {
        XCTAssertFalse(AppPaths.templatesRootURL.path.contains("/Users/" + "mdreal"))
        XCTAssertFalse(AppPaths.defaultProjectsURL.path.contains("/Users/" + "mdreal"))
        XCTAssertFalse(AppPaths.mcpBinaryPath.contains("/Users/" + "mdreal"))
        XCTAssertTrue(AppPaths.blankTemplateURL.path.hasSuffix("BlankVideoTemplate"))
    }
}

// MARK: Audio-first workflow
extension SharedCoreTests {
    func testFlowStateRenderGateAndTransitions() {
        XCTAssertFalse(ProjectFlowState.scriptReady.canRender)
        XCTAssertFalse(ProjectFlowState.waitingForAudio.canRender)
        XCTAssertTrue(ProjectFlowState.audioSynced.canRender)
        XCTAssertTrue(ProjectFlowState.done.canRender)
        XCTAssertTrue(ProjectFlowState.scriptReady.canTransition(to: .waitingForAudio))
        XCTAssertTrue(ProjectFlowState.waitingForAudio.canTransition(to: .audioSynced))
        XCTAssertFalse(ProjectFlowState.waitingForAudio.canTransition(to: .rendering))
        XCTAssertFalse(ProjectFlowState.scriptReady.canTransition(to: .done))
        XCTAssertTrue(ProjectFlowState.audioSynced.canTransition(to: .waitingForAudio)) // script edited
    }

    func testRetimeFromPausesFollowsAudio() {
        let scenes = (0..<3).map { _ in SceneClip(type: .blankTitle, durationFrames: 300, transitionIn: TransitionSpec(type: .none, durationFrames: 0)) }
        let retimed = SceneRetiming.retime(scenes: scenes, pauseTimestampsSec: [4.0, 9.0], audioDurationSec: 15, fps: 60)
        XCTAssertEqual(retimed[0].durationFrames, 240)          // 0-4s
        XCTAssertEqual(retimed[1].durationFrames, 300)          // 4-9s
        XCTAssertEqual(retimed[2].durationFrames, Int(round(6.4 * 60))) // 9-15.4s incl tail
    }

    func testRetimeWithoutPausesSplitsProportionally() {
        let scenes = [SceneClip(type: .blankTitle, durationFrames: 600, transitionIn: TransitionSpec(type: .none, durationFrames: 0)),
                      SceneClip(type: .blankTitle, durationFrames: 600, transitionIn: TransitionSpec(type: .none, durationFrames: 0))]
        let retimed = SceneRetiming.retime(scenes: scenes, pauseTimestampsSec: [], audioDurationSec: 20, fps: 30)
        XCTAssertEqual(Double(retimed[0].durationFrames), Double(retimed[1].durationFrames), accuracy: 2)
        XCTAssertEqual(Double(retimed.reduce(0) { $0 + $1.durationFrames }), 20.4 * 30, accuracy: 2)
    }

    /// Regression (Md Real, 2026-12-31): TTS voiceover with no detectable
    /// pause until 40s made scene 1 ~40s and squeezed the rest. Balanced
    /// cuts must keep every scene in a sane band instead.
    func testRetimeLateFirstPauseDoesNotMakeFirstSceneHuge() {
        let scenes = (0..<10).map { _ in
            SceneClip(type: .blankTitle, durationFrames: 300,
                      transitionIn: TransitionSpec(type: .none, durationFrames: 0))
        }
        // First detected pause at 40s, then every 2s; 60s audio.
        let pauses = stride(from: 40.0, through: 58.0, by: 2.0).map { $0 }
        let retimed = SceneRetiming.retime(
            scenes: scenes, pauseTimestampsSec: pauses,
            audioDurationSec: 60, fps: 30)
        let secs = retimed.map { Double($0.durationFrames) / 30 }
        // Average is ~6s; no scene may approach the old ~40s first scene.
        XCTAssertLessThan(secs[0], 15, "first scene must not swallow the late first pause: \(secs)")
        for (i, sec) in secs.enumerated() {
            XCTAssertGreaterThanOrEqual(sec, 2.5, "scene \(i) squeezed: \(secs)")
            XCTAssertLessThanOrEqual(sec, 15.1, "scene \(i) over 2.5x average: \(secs)")
        }
        XCTAssertEqual(secs.reduce(0, +), 60.4, accuracy: 0.2)
    }

    func testRetimeEvenPausesStillCutOnPauses() {
        let scenes = (0..<6).map { _ in
            SceneClip(type: .blankTitle, durationFrames: 300,
                      transitionIn: TransitionSpec(type: .none, durationFrames: 0))
        }
        // Pauses exactly every 10s in 60s audio: cuts land on them.
        let retimed = SceneRetiming.retime(
            scenes: scenes, pauseTimestampsSec: [10, 20, 30, 40, 50],
            audioDurationSec: 60, fps: 30)
        let secs = retimed.map { Double($0.durationFrames) / 30 }
        for sec in secs.dropLast() {
            XCTAssertEqual(sec, 10, accuracy: 0.1)
        }
        XCTAssertEqual(secs.last ?? 0, 10.4, accuracy: 0.1)
    }

    func testSfxPlannerRules() {
        var scenes = RemotionProject.defaultSeoScenes()
        scenes[1].title = "Counter metric scene"
        let cues = SfxPlanner.plan(scenes: scenes, fps: 60, enabled: true)
        XCTAssertTrue(cues.contains { $0.type == .whoosh && abs($0.volume - 1.0 / 3.0) < 0.001 })
        XCTAssertTrue(cues.contains { $0.type == .tick })
        XCTAssertEqual(cues.filter { $0.type == .sting }.count, 1)
        XCTAssertTrue(SfxPlanner.plan(scenes: scenes, fps: 60, enabled: false).isEmpty)
        // Pop is not representable at all.
        XCTAssertEqual(Set(SfxType.allCases.map(\.rawValue)), ["whoosh", "tick", "sting"])
    }

    func testUserScriptBeatsAndTimestamps() {
        let script = "প্রথম লাইন এখানে।\n\nদ্বিতীয় অংশ একটু বড় করে লেখা হলো যাতে সময় বেশি পায়।\n\nশেষ কথা।"
        let beats = ScriptBeats.beats(fromCleanScript: script)
        XCTAssertEqual(beats.count, 3)
        let timed = ScriptBeats.timedScript(projectName: "Demo", beats: beats, targetDurationSeconds: 30)
        XCTAssertTrue(timed.contains("[00:00 -"))
        XCTAssertTrue(timed.contains("প্রথম লাইন"))
        let single = ScriptBeats.beats(fromCleanScript: "এক। দুই। তিন।")
        XCTAssertEqual(single.count, 3)
    }

    func testWorkflowFieldsRoundTripAndLegacyDefaults() throws {
        var project = RemotionProject(projectName: "Flow")
        project.composition.scriptSource = .userProvided
        project.composition.sfxEnabled = false
        project.composition.flowState = .waitingForAudio
        project.audioTracks = [AudioClip(name: "SFX Whoosh", filePath: "sfx/whoosh.wav", kind: .sfx, sfxType: .whoosh)]
        let decoded = try JSONDecoder().decode(RemotionProject.self, from: JSONEncoder().encode(project))
        XCTAssertEqual(decoded, project)
        XCTAssertEqual(decoded.composition.effectiveFlowState, .waitingForAudio)

        let legacy = try JSONDecoder().decode(RemotionProject.self, from: Data(#"{"projectName":"Old"}"#.utf8))
        XCTAssertEqual(legacy.composition.effectiveFlowState, .scriptReady)
        XCTAssertTrue(legacy.composition.effectiveSfxEnabled)
    }

    func testAssetClassificationAndLogoDetection() throws {
        XCTAssertEqual(ProjectAssetKind.classify(filename: "logo.svg"), .logo)
        XCTAssertEqual(ProjectAssetKind.classify(filename: "Logo.PNG"), .logo)
        XCTAssertEqual(ProjectAssetKind.classify(filename: "photo.jpg"), .image)
        XCTAssertEqual(ProjectAssetKind.classify(filename: "clip.mp4"), .video)
        XCTAssertEqual(ProjectAssetKind.classify(filename: "my-logo.svg"), .image)

        let root = FileManager.default.temporaryDirectory.appendingPathComponent("assets-test-\(UUID().uuidString)")
        let assets = ProjectAssets.assetsDirectory(rootURL: root)
        try FileManager.default.createDirectory(at: assets, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try Data("png".utf8).write(to: assets.appendingPathComponent("logo.png"))
        try Data("svg".utf8).write(to: assets.appendingPathComponent("logo.svg"))
        try Data("img".utf8).write(to: assets.appendingPathComponent("hero.jpg"))
        try Data("x".utf8).write(to: assets.appendingPathComponent(".hidden"))

        XCTAssertEqual(ProjectAssets.listAssets(rootURL: root).map(\.name), ["hero.jpg", "logo.png", "logo.svg"])
        XCTAssertEqual(ProjectAssets.detectLogo(rootURL: root)?.staticPath, "assets/logo.svg") // svg preferred

        var project = RemotionProject(projectName: "Assets")
        XCTAssertTrue(ProjectAssets.applyLogo(rootURL: root, project: &project))
        XCTAssertEqual(project.composition.logoPath, "assets/logo.svg")
        XCTAssertFalse(ProjectAssets.applyLogo(rootURL: root, project: &project))
        // sample/ scaffolded alongside assets/
        XCTAssertTrue(FileManager.default.fileExists(atPath: ProjectAssets.sampleDirectory(rootURL: root).path))
    }

    func testSyncAssetsToPublicAndStaleRemoval() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("sync-test-\(UUID().uuidString)")
        let codes = root.appendingPathComponent("codes")
        let assets = ProjectAssets.assetsDirectory(rootURL: root)
        try FileManager.default.createDirectory(at: assets, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: codes, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try Data("svg".utf8).write(to: assets.appendingPathComponent("logo.svg"))

        XCTAssertEqual(ProjectAssets.syncAssetsToPublic(rootURL: root, codesURL: codes), ["logo.svg"])
        let synced = codes.appendingPathComponent("public/assets/logo.svg")
        XCTAssertTrue(FileManager.default.fileExists(atPath: synced.path))

        try FileManager.default.removeItem(at: assets.appendingPathComponent("logo.svg"))
        XCTAssertEqual(ProjectAssets.syncAssetsToPublic(rootURL: root, codesURL: codes), [])
        XCTAssertFalse(FileManager.default.fileExists(atPath: synced.path))
    }

    func testTopicRequiredForGeneratedScript() {
        XCTAssertNotNil(CompositionSettings.topicValidationError(source: .aiGenerated, topic: ""))
        XCTAssertNotNil(CompositionSettings.topicValidationError(source: .aiGenerated, topic: "   "))
        XCTAssertNil(CompositionSettings.topicValidationError(source: .aiGenerated, topic: "SME CUBE Eid offer"))
        XCTAssertNil(CompositionSettings.topicValidationError(source: .userProvided, topic: ""))
    }

    func testTopicAndNotesRoundTrip() throws {
        var project = RemotionProject(projectName: "Topic")
        project.composition.scriptTopic = "  DIGI5 automation for UK agencies  "
        project.composition.scriptNotes = "Angle: save 10 hours/week"
        let data = try JSONEncoder().encode(project)
        let decoded = try JSONDecoder().decode(RemotionProject.self, from: data)
        XCTAssertEqual(decoded.composition.scriptNotes, "Angle: save 10 hours/week")
        XCTAssertEqual(decoded.composition.effectiveScriptTopic, "DIGI5 automation for UK agencies")
        // Legacy manifest without the fields still decodes.
        let legacy = try JSONDecoder().decode(CompositionSettings.self, from: Data("{}".utf8))
        XCTAssertNil(legacy.effectiveScriptTopic)
        XCTAssertNil(legacy.scriptNotes)
    }

    func testGeneratedScriptUsesTopicAndNotes() {
        let scripts = ScriptGenerator().generate(
            projectName: "P", brandName: "DIGI5", websiteUrl: "digi5.net", ctaText: "Start",
            topic: "WhatsApp automation", notes: "For Bangladeshi SMEs",
            targetDurationSeconds: 45,
            languages: [LanguageAllocation(code: "en", name: "English", nativeName: "English", ratioPercent: 100)])
        XCTAssertTrue(scripts.withTimestamps.contains("# Topic: WhatsApp automation"))
        XCTAssertTrue(scripts.withTimestamps.contains("# Angle / Notes: For Bangladeshi SMEs"))
        XCTAssertTrue(scripts.cleanWithoutTimestamps.contains("WhatsApp automation"))
    }

    func testTemplateModeRoundTripBothModes() throws {
        for mode in TemplateMode.allCases {
            var project = RemotionProject(projectName: "Mode")
            project.composition.templateMode = mode
            project.composition.templateName = mode == .template ? "SaasPromoTemplate" : nil
            let decoded = try JSONDecoder().decode(RemotionProject.self, from: JSONEncoder().encode(project))
            XCTAssertEqual(decoded.composition.effectiveTemplateMode, mode)
            XCTAssertEqual(decoded.composition.templateName, project.composition.templateName)
        }
        // Legacy manifest without templateMode = template project.
        let legacy = try JSONDecoder().decode(CompositionSettings.self, from: Data("{}".utf8))
        XCTAssertEqual(legacy.effectiveTemplateMode, .template)
        XCTAssertNil(legacy.templateName)
    }

    func testFromSampleScaffoldNoTemplateScenes() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("sample-mode-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        // Minimal fake blank template (player host only).
        let tpl = root.appendingPathComponent("tpl")
        try FileManager.default.createDirectory(at: tpl.appendingPathComponent("src"), withIntermediateDirectories: true)
        try "{}".write(to: tpl.appendingPathComponent("package.json"), atomically: true, encoding: .utf8)
        let sample = root.appendingPathComponent("ref.mp4")
        try Data("video".utf8).write(to: sample)
        let projRoot = root.appendingPathComponent("proj")
        let project = try ProjectStore().createStructuredProject(
            templateURL: tpl, blankTemplateURL: tpl, rootURL: projRoot,
            projectName: "FromSample", templateKind: .seoPromo,
            width: 720, height: 1280, fps: 60, brandName: "B",
            websiteUrl: "x.com", ctaText: "Go", ratioLabel: "9:16",
            templateMode: .fromSample, sampleFileURL: sample)
        XCTAssertEqual(project.composition.effectiveTemplateMode, .fromSample)
        XCTAssertNil(project.composition.templateName)
        XCTAssertTrue(project.scenes.isEmpty)
        XCTAssertTrue(FileManager.default.fileExists(atPath: projRoot.appendingPathComponent("sample/ref.mp4").path))
        let agents = try String(contentsOf: projRoot.appendingPathComponent("AGENTS.md"), encoding: .utf8)
        XCTAssertTrue(agents.contains("NO TEMPLATE"))
        XCTAssertTrue(agents.contains("FIRST analyse the sample video"))
    }

    func testNodeResolverCandidateDirs() {
        let dirs = NodeResolver.candidateBinDirs(home: "/Users/test")
        XCTAssertTrue(dirs.contains("/opt/homebrew/bin"))
        XCTAssertTrue(dirs.contains("/usr/local/bin"))
        XCTAssertTrue(dirs.contains("/Users/test/.volta/bin"))
        XCTAssertTrue(NodeResolver.augmentedPATH(home: "/Users/test").contains("/opt/homebrew/bin"))
    }

    func testRenderMissingNodeModulesSurfacesErrorNotHang() async {
        // Empty project dir + fake home: must fail fast with a message,
        // never hang at 0 frames.
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("render-test-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let manager = RenderManager()
        manager.noOutputTimeoutSeconds = 5
        do {
            _ = try await manager.render(projectDirectory: dir, compositionId: "MainVideo",
                outputURL: dir.appendingPathComponent("outputs/out.mp4"),
                browserExecutable: nil, totalFrames: 10) { _ in }
            XCTFail("render without dependencies must throw")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains("render.log"))
            XCTAssertTrue(FileManager.default.fileExists(
                atPath: dir.appendingPathComponent("outputs/render.log").path))
        }
    }

    func testFlexibleDurationModesAndLabels() {
        let flex = DurationSpec(mode: .flexible, targetSeconds: 60, toleranceSeconds: 30)
        XCTAssertEqual(flex.displayLabel, "60s ±30 (30–90s)")
        XCTAssertEqual(flex.planningSeconds, 60)
        XCTAssertTrue(flex.agentInstruction.contains("NEVER cut"))
        let range = DurationSpec(mode: .range, minSeconds: 90, maxSeconds: 30)
        XCTAssertEqual(range.minSeconds, 30); XCTAssertEqual(range.maxSeconds, 90)
        XCTAssertEqual(range.planningSeconds, 60)
        let noFixed = DurationSpec(mode: .noFixed)
        XCTAssertTrue(noFixed.displayLabel.contains("no fixed length"))
        XCTAssertTrue(noFixed.agentInstruction.contains("NO fixed length"))
    }

    func testDurationRoundTripAndLegacy() throws {
        var comp = CompositionSettings(targetDurationSeconds: 45)
        XCTAssertEqual(comp.effectiveDuration.mode, .flexible)
        XCTAssertEqual(comp.effectiveDuration.targetSeconds, 45)
        comp.duration = DurationSpec(mode: .range, minSeconds: 40, maxSeconds: 100)
        let data = try JSONEncoder().encode(comp)
        let back = try JSONDecoder().decode(CompositionSettings.self, from: data)
        XCTAssertEqual(back.duration?.mode, .range)
        XCTAssertEqual(back.effectiveDuration.maxSeconds, 100)
        // Legacy JSON without duration key still decodes.
        let legacy = #"{"id":"MainVideo","targetDurationSeconds":45}"#.data(using: .utf8)!
        let old = try JSONDecoder().decode(CompositionSettings.self, from: legacy)
        XCTAssertNil(old.duration)
        XCTAssertEqual(old.effectiveDuration.toleranceSeconds, 30)
    }

    func testGeneratedScriptCarriesFlexibleDurationRule() {
        let spec = DurationSpec(mode: .flexible, targetSeconds: 60, toleranceSeconds: 40)
        let gen = ScriptGenerator().generate(
            projectName: "P", brandName: "B", websiteUrl: "x.com", ctaText: "Go",
            topic: "CRM", targetDurationSeconds: spec.planningSeconds, duration: spec,
            languages: [LanguageAllocation(code: "en", name: "English", nativeName: "English", ratioPercent: 100)])
        XCTAssertTrue(gen.withTimestamps.contains("60s ±40"))
        XCTAssertTrue(gen.withTimestamps.contains("cover every topic"))
    }

    // MARK: Multi-format export + brand end card (v1.7.0)
    func testExportFormatDimensionsAndNames() {
        XCTAssertEqual(ExportFormat.landscape16x9.width, 1920)
        XCTAssertEqual(ExportFormat.landscape16x9.height, 1080)
        XCTAssertEqual(ExportFormat.vertical9x16.width, 1080)
        XCTAssertEqual(ExportFormat.vertical9x16.height, 1920)
        XCTAssertEqual(ExportFormat.square1x1.width, 1080)
        XCTAssertEqual(ExportFormat.square1x1.height, 1080)
        XCTAssertEqual(ExportFormat.portrait4x5.width, 1080)
        XCTAssertEqual(ExportFormat.portrait4x5.height, 1350)
        XCTAssertEqual(RemotionProject.outputFileName(base: "my-video", format: .landscape16x9), "my-video-16x9.mp4")
        XCTAssertEqual(RemotionProject.outputFileName(base: "my-video.mp4", format: .portrait4x5), "my-video-4x5.mp4")
        XCTAssertEqual(ExportFormat.parse("9x16"), .vertical9x16)
        XCTAssertEqual(ExportFormat.parse("square"), .square1x1)
        XCTAssertNil(ExportFormat.parse("21:9"))
        XCTAssertEqual(ExportFormat.normalized([.portrait4x5, .landscape16x9, .portrait4x5]),
                       [.landscape16x9, .portrait4x5])
        XCTAssertTrue(ExportFormat.vertical9x16.safeAreaGuidance.contains("safe") == false)
        XCTAssertTrue(ExportFormat.vertical9x16.safeAreaGuidance.contains("22%"))
    }

    func testExportFormatsAndBrandEndCardRoundTripAndLegacy() throws {
        var comp = CompositionSettings(width: 1920, height: 1080)
        // Legacy: no fields -> derive format from size, end card on.
        XCTAssertEqual(comp.effectiveExportFormats, [.landscape16x9])
        XCTAssertTrue(comp.effectiveBrandEndCardEnabled)
        comp.exportFormats = [.vertical9x16, .landscape16x9]
        comp.brandEndCardEnabled = false
        let back = try JSONDecoder().decode(CompositionSettings.self,
                                            from: JSONEncoder().encode(comp))
        XCTAssertEqual(back.effectiveExportFormats, [.landscape16x9, .vertical9x16])
        XCTAssertFalse(back.effectiveBrandEndCardEnabled)
        let legacy = #"{"id":"MainVideo","width":720,"height":1280}"#.data(using: .utf8)!
        let old = try JSONDecoder().decode(CompositionSettings.self, from: legacy)
        XCTAssertEqual(old.effectiveExportFormats, [.vertical9x16])
        XCTAssertTrue(old.effectiveBrandEndCardEnabled)
    }

    func testRenderPropsOverrideDimensionsPerFormat() throws {
        var project = RemotionProject(projectName: "P", scenes: RemotionProject.defaultSeoScenes())
        project.composition.width = 720; project.composition.height = 1280
        project.composition.brandEndCardEnabled = false
        let data = try project.renderPropsData(format: .landscape16x9)
        let decoded = try JSONDecoder().decode(RemotionProject.self, from: data)
        XCTAssertEqual(decoded.composition.width, 1920)
        XCTAssertEqual(decoded.composition.height, 1080)
        XCTAssertEqual(decoded.composition.effectiveExportFormats, [.landscape16x9])
        XCTAssertFalse(decoded.composition.effectiveBrandEndCardEnabled)
        // Original untouched.
        XCTAssertEqual(project.composition.width, 720)
    }

    // MARK: 4K presets + export quality (v2.4.0)
    func test4KPresetsForEveryRatio() {
        XCTAssertEqual(VideoAspectPreset.vertical4K.width, 2160)
        XCTAssertEqual(VideoAspectPreset.vertical4K.height, 3840)
        XCTAssertEqual(VideoAspectPreset.landscape4K.width, 3840)
        XCTAssertEqual(VideoAspectPreset.landscape4K.height, 2160)
        XCTAssertEqual(VideoAspectPreset.square4K.width, 2160)
        XCTAssertEqual(VideoAspectPreset.square4K.height, 2160)
        XCTAssertEqual(VideoAspectPreset.portrait4x5_4K.width, 2160)
        XCTAssertEqual(VideoAspectPreset.portrait4x5_4K.height, 2700)
        XCTAssertEqual(VideoAspectPreset(rawValue: "16:9_4k"), .landscape4K)
        XCTAssertEqual(VideoAspectPreset.landscape4K.exportQuality, .p4k)
        XCTAssertEqual(VideoAspectPreset.vertical720.exportQuality, .p720)
        // Existing raw values unchanged (old projects / MCP calls).
        XCTAssertEqual(VideoAspectPreset.vertical1080.rawValue, "9:16_1080p")
    }

    func testExportQualityScalingAndNames() {
        XCTAssertEqual(ExportFormat.landscape16x9.width(quality: .p4k), 3840)
        XCTAssertEqual(ExportFormat.landscape16x9.height(quality: .p4k), 2160)
        XCTAssertEqual(ExportFormat.vertical9x16.width(quality: .p4k), 2160)
        XCTAssertEqual(ExportFormat.vertical9x16.height(quality: .p4k), 3840)
        XCTAssertEqual(ExportFormat.square1x1.width(quality: .p4k), 2160)
        XCTAssertEqual(ExportFormat.portrait4x5.height(quality: .p4k), 2700)
        XCTAssertEqual(ExportFormat.landscape16x9.width(quality: .p720), 1280)
        XCTAssertEqual(ExportFormat.landscape16x9.height(quality: .p720), 720)
        XCTAssertEqual(ExportFormat.vertical9x16.width(quality: .p720), 720)
        XCTAssertEqual(ExportFormat.portrait4x5.height(quality: .p720), 900)
        XCTAssertEqual(ExportFormat.landscape16x9.width(quality: .p1080), 1920)
        XCTAssertEqual(RemotionProject.outputFileName(base: "my-video", format: .landscape16x9, quality: .p4k),
                       "my-video-16x9-4k.mp4")
        XCTAssertEqual(RemotionProject.outputFileName(base: "my-video", format: .vertical9x16, quality: .p720),
                       "my-video-9x16-720p.mp4")
        XCTAssertEqual(ExportQuality.parse("4K"), .p4k)
        XCTAssertEqual(ExportQuality.parse("2160p"), .p4k)
        XCTAssertNil(ExportQuality.parse("8k"))
    }

    func testExportFormatMatchingByRatio() {
        XCTAssertEqual(ExportFormat.matching(width: 3840, height: 2160), .landscape16x9)
        XCTAssertEqual(ExportFormat.matching(width: 2160, height: 3840), .vertical9x16)
        XCTAssertEqual(ExportFormat.matching(width: 2160, height: 2160), .square1x1)
        XCTAssertEqual(ExportFormat.matching(width: 2160, height: 2700), .portrait4x5)
        XCTAssertEqual(ExportFormat.matching(width: 720, height: 1280), .vertical9x16)
        XCTAssertNil(ExportFormat.matching(width: 2560, height: 1080))
    }

    func testExportQualityRoundTripAndLegacyDefault() throws {
        var comp = CompositionSettings(width: 3840, height: 2160)
        XCTAssertEqual(comp.effectiveExportQuality, .p1080)
        XCTAssertEqual(comp.effectiveExportFormats, [.landscape16x9])
        comp.exportQuality = .p4k
        let back = try JSONDecoder().decode(CompositionSettings.self,
                                            from: JSONEncoder().encode(comp))
        XCTAssertEqual(back.effectiveExportQuality, .p4k)
        let legacy = #"{"id":"MainVideo","width":1920,"height":1080}"#.data(using: .utf8)!
        let old = try JSONDecoder().decode(CompositionSettings.self, from: legacy)
        XCTAssertEqual(old.effectiveExportQuality, .p1080)
    }

    func testRenderProps4KDimensions() throws {
        var project = RemotionProject(projectName: "P", scenes: RemotionProject.defaultSeoScenes())
        project.composition.width = 1920; project.composition.height = 1080
        let data = try project.renderPropsData(format: .landscape16x9, quality: .p4k)
        let decoded = try JSONDecoder().decode(RemotionProject.self, from: data)
        XCTAssertEqual(decoded.composition.width, 3840)
        XCTAssertEqual(decoded.composition.height, 2160)
        XCTAssertEqual(decoded.composition.effectiveExportQuality, .p4k)
        XCTAssertEqual(project.composition.width, 1920)
    }

    func testBrandEndCardOffDropsEndCardSceneFromDuration() {
        var project = RemotionProject(scenes: RemotionProject.defaultSeoScenes())
        let withCard = project.totalDurationFrames
        XCTAssertTrue(project.renderableScenes.contains { $0.type == .pricingCta })
        project.composition.brandEndCardEnabled = false
        XCTAssertFalse(project.renderableScenes.contains { $0.type == .pricingCta })
        XCTAssertLessThan(project.totalDurationFrames, withCard)
    }

    // MARK: Playback watchdog (v1.7.1 playhead freeze)
    func testWatchdogRetriesThenGivesUpWhenFrameNeverAdvances() {
        var dog = PlaybackWatchdog(stallThreshold: 1.0, maxRetries: 3)
        let t0 = Date(timeIntervalSince1970: 1_000)
        dog.playbackStarted(at: t0, frame: 25)
        // Inside the stall window: nothing.
        XCTAssertEqual(dog.evaluate(desiredPlaying: true, at: t0.addingTimeInterval(0.5)), .none)
        // Same frame re-reported is not progress.
        dog.frameReported(25, at: t0.addingTimeInterval(0.9))
        XCTAssertEqual(dog.evaluate(desiredPlaying: true, at: t0.addingTimeInterval(1.0)),
                       .retryPlay(attempt: 1))
        XCTAssertEqual(dog.evaluate(desiredPlaying: true, at: t0.addingTimeInterval(2.0)),
                       .retryPlay(attempt: 2))
        XCTAssertEqual(dog.evaluate(desiredPlaying: true, at: t0.addingTimeInterval(3.0)),
                       .retryPlay(attempt: 3))
        XCTAssertEqual(dog.evaluate(desiredPlaying: true, at: t0.addingTimeInterval(4.0)),
                       .giveUp)
    }

    func testWatchdogStaysQuietWhileFramesAdvanceAndResetsRetries() {
        var dog = PlaybackWatchdog(stallThreshold: 1.0, maxRetries: 3)
        let t0 = Date(timeIntervalSince1970: 2_000)
        dog.playbackStarted(at: t0, frame: 0)
        dog.frameReported(30, at: t0.addingTimeInterval(0.5))
        dog.frameReported(60, at: t0.addingTimeInterval(1.0))
        XCTAssertEqual(dog.evaluate(desiredPlaying: true, at: t0.addingTimeInterval(1.9)), .none)
        // Stall after real progress: retry counter starts from zero again.
        XCTAssertEqual(dog.evaluate(desiredPlaying: true, at: t0.addingTimeInterval(2.0)),
                       .retryPlay(attempt: 1))
        // A retry that works clears the counter.
        dog.frameReported(61, at: t0.addingTimeInterval(2.2))
        XCTAssertEqual(dog.retryCount, 0)
        XCTAssertEqual(dog.evaluate(desiredPlaying: true, at: t0.addingTimeInterval(3.0)), .none)
    }

    func testPlayerHostSyncDecision() {
        XCTAssertFalse(PlayerHostSync.shouldSync(projectContent: "same", sharedContent: "same"))
        XCTAssertTrue(PlayerHostSync.shouldSync(projectContent: "old bridge", sharedContent: "new bridge"))
        XCTAssertFalse(PlayerHostSync.shouldSync(
            projectContent: "// custom-player-host\nmine", sharedContent: "new bridge"))
    }

    func testWatchdogIgnoresPausedState() {
        var dog = PlaybackWatchdog()
        let t0 = Date(timeIntervalSince1970: 3_000)
        dog.playbackStarted(at: t0, frame: 10)
        dog.playbackStopped()
        XCTAssertEqual(dog.evaluate(desiredPlaying: false, at: t0.addingTimeInterval(60)), .none)
        XCTAssertEqual(dog.evaluate(desiredPlaying: true, at: t0.addingTimeInterval(60)), .none)
    }

    // MARK: Undo/redo stack (v1.8.0)
    func testUndoRedoRoundTripWithLabels() {
        var stack = UndoStack<Int>(capacity: 50)
        stack.reset(to: 0)
        XCTAssertFalse(stack.canUndo)
        stack.record(newState: 1, label: "Add Scene")
        stack.record(newState: 2, label: "Delete Scene")
        XCTAssertEqual(stack.undoLabel, "Delete Scene")
        XCTAssertEqual(stack.undo()?.snapshot, 1)
        XCTAssertEqual(stack.undoLabel, "Add Scene")
        XCTAssertEqual(stack.redoLabel, "Delete Scene")
        XCTAssertEqual(stack.redo()?.snapshot, 2)
        XCTAssertFalse(stack.canRedo)
        XCTAssertEqual(stack.undo()?.snapshot, 1)
        XCTAssertEqual(stack.undo()?.snapshot, 0)
        XCTAssertNil(stack.undo())
    }

    func testUndoCoalescesDragBurstIntoOneStep() {
        var stack = UndoStack<Int>(capacity: 50, coalesceWindow: 1.0)
        let t0 = Date(timeIntervalSince1970: 4_000)
        stack.reset(to: 100)
        // Timeline trim drag: many records, one undo step.
        for (i, dur) in [110, 130, 160, 200].enumerated() {
            stack.record(newState: dur, label: "Trim Scene", coalesce: true,
                         now: t0.addingTimeInterval(Double(i) * 0.2))
        }
        XCTAssertEqual(stack.undoEntries.count, 1)
        XCTAssertEqual(stack.undo()?.snapshot, 100)
        XCTAssertEqual(stack.redo()?.snapshot, 200)
        // Same label after the window is a new step.
        stack.record(newState: 220, label: "Trim Scene", coalesce: true,
                     now: t0.addingTimeInterval(5))
        XCTAssertEqual(stack.undoEntries.count, 2)
    }

    func testUndoNewEditClearsRedoAndCapDropsOldest() {
        var stack = UndoStack<Int>(capacity: 3)
        stack.reset(to: 0)
        for i in 1...5 { stack.record(newState: i, label: "Edit \(i)") }
        XCTAssertEqual(stack.undoEntries.count, 3)
        XCTAssertEqual(stack.undo()?.snapshot, 4)
        XCTAssertTrue(stack.canRedo)
        stack.record(newState: 99, label: "Rename Scene")
        XCTAssertFalse(stack.canRedo)
        // No-op record (unchanged state) creates no step.
        let before = stack.undoEntries.count
        stack.record(newState: 99, label: "Rename Scene")
        XCTAssertEqual(stack.undoEntries.count, before)
    }

    func testUndoSilentUpdateAndReset() {
        var stack = UndoStack<Int>()
        stack.reset(to: 0)
        stack.record(newState: 1, label: "Add Scene")
        stack.silentlyUpdate(to: 2) // render flow state, not an edit
        XCTAssertEqual(stack.undoEntries.count, 1)
        XCTAssertEqual(stack.undo()?.snapshot, 0)
        XCTAssertEqual(stack.redo()?.snapshot, 2)
        stack.reset(to: 7)
        XCTAssertFalse(stack.canUndo)
        XCTAssertFalse(stack.canRedo)
    }

    func testEditorSnapshotCarriesScript() {
        var project = RemotionProject(projectName: "Demo")
        let before = EditorSnapshot(project: project, cleanScript: "old script")
        project.scenes = []
        let after = EditorSnapshot(project: project, cleanScript: "new script")
        var stack = UndoStack<EditorSnapshot>()
        stack.reset(to: before)
        stack.record(newState: after, label: "Edit Script")
        XCTAssertEqual(stack.undo()?.snapshot.cleanScript, "old script")
        XCTAssertEqual(stack.redo()?.snapshot.cleanScript, "new script")
    }

    func testSaveStatusLabelsAndDirty() {
        let t = Date(timeIntervalSince1970: 1_700_000_000) // 22:13:20 UTC
        XCTAssertTrue(ProjectSaveStatus.unsaved.isDirty)
        XCTAssertEqual(ProjectSaveStatus.unsaved.label(), "Unsaved changes")
        XCTAssertNil(ProjectSaveStatus.unsaved.lastSavedAt)
        let manual = ProjectSaveStatus.saved(at: t, autosave: false)
        XCTAssertFalse(manual.isDirty)
        XCTAssertEqual(manual.lastSavedAt, t)
        XCTAssertEqual(manual.label(timeZone: TimeZone(secondsFromGMT: 0)!), "Saved 22:13:20")
        XCTAssertEqual(ProjectSaveStatus.saved(at: t, autosave: true)
            .label(timeZone: TimeZone(secondsFromGMT: 0)!), "Autosaved 22:13:20")
    }

    func testExpressionScriptTagsNoTimestamps() {
        let clean = "Still wasting hours on this?\n\nManual work costs you leads every day.\n\nMeet the smart system.\n\nVisit us today and start now."
        let expr = ScriptExpression.expressionScript(fromCleanScript: clean)
        XCTAssertTrue(expr.hasPrefix("[curious] Still wasting"))
        XCTAssertTrue(expr.contains("[pause] [warm] Visit us today"))
        XCTAssertFalse(expr.contains("00:"))
        // Same spoken words once tags are stripped.
        XCTAssertTrue(ScriptExpression.isAutoGenerated(expression: expr, forClean: clean))
        // Hand-edited words are NOT auto-generated: must be preserved.
        XCTAssertFalse(ScriptExpression.isAutoGenerated(
            expression: "[whispers] Completely different words.", forClean: clean))
        XCTAssertEqual(ScriptExpression.expressionScript(fromCleanScript: ""), "")
    }

    func testGeneratedScriptsIncludeExpressionVersion() {
        let generated = ScriptGenerator().generate(
            projectName: "Demo", brandName: "DIGI5", websiteUrl: "digi5.net",
            ctaText: "book a call", topic: "SEO", targetDurationSeconds: 60,
            languages: [LanguageAllocation(code: "en", name: "English", nativeName: "English", ratioPercent: 100)])
        XCTAssertTrue(generated.withTimestamps.contains("[00:00 -"))
        XCTAssertFalse(generated.cleanWithoutTimestamps.contains("["))
        XCTAssertTrue(generated.expressionForElevenLabs.contains("[curious]"))
        XCTAssertTrue(generated.expressionForElevenLabs.contains("[pause] [warm]"))
        XCTAssertFalse(generated.expressionForElevenLabs.contains("00:"))
    }

    func testToolbarModeBreakpoints() {
        // Screenshot width (~1280) must NOT be full: that is where the
        // project name wrapped vertically and buttons truncated.
        XCTAssertEqual(ToolbarMode.mode(forWidth: 1280), .compact)
        XCTAssertEqual(ToolbarMode.mode(forWidth: 1920), .full)
        XCTAssertEqual(ToolbarMode.mode(forWidth: ToolbarMode.fullMinWidth), .full)
        XCTAssertEqual(ToolbarMode.mode(forWidth: ToolbarMode.fullMinWidth - 1), .compact)
        XCTAssertEqual(ToolbarMode.mode(forWidth: ToolbarMode.compactMinWidth), .compact)
        XCTAssertEqual(ToolbarMode.mode(forWidth: ToolbarMode.compactMinWidth - 1), .iconOnly)
        XCTAssertEqual(ToolbarMode.mode(forWidth: 1024), .iconOnly)

        XCTAssertFalse(ToolbarMode.full.showsOverflowMenu)
        XCTAssertTrue(ToolbarMode.compact.showsOverflowMenu)
        XCTAssertTrue(ToolbarMode.iconOnly.showsOverflowMenu)
        XCTAssertTrue(ToolbarMode.full.showsTopicAndSaveText)
        XCTAssertFalse(ToolbarMode.compact.showsTopicAndSaveText)
        XCTAssertTrue(ToolbarMode.compact.pillShowsText)
        XCTAssertFalse(ToolbarMode.iconOnly.pillShowsText)
        XCTAssertTrue(ToolbarMode.compact.saveShowsLabel)
        XCTAssertFalse(ToolbarMode.iconOnly.saveShowsLabel)
        XCTAssertLessThan(ToolbarMode.iconOnly.projectNameMaxWidth,
                          ToolbarMode.compact.projectNameMaxWidth)
        XCTAssertLessThan(ToolbarMode.compact.projectNameMaxWidth,
                          ToolbarMode.full.projectNameMaxWidth)
    }

    func testAudioImportSupportedExtensions() {
        XCTAssertTrue(AudioImport.isSupported(URL(fileURLWithPath: "/tmp/voice.mp3")))
        XCTAssertTrue(AudioImport.isSupported(URL(fileURLWithPath: "/tmp/voice.WAV")))
        XCTAssertTrue(AudioImport.isSupported(URL(fileURLWithPath: "/tmp/voice.m4a")))
        XCTAssertFalse(AudioImport.isSupported(URL(fileURLWithPath: "/tmp/movie.mp4")))
        XCTAssertFalse(AudioImport.isSupported(URL(fileURLWithPath: "/tmp/notes.txt")))
    }
    // MARK: - Whisper word+sentence alignment (v2.1.0)

    func testForcedAlignmentBothLevelsAndMisheardWord() {
        let script = "Your workflow is broken. We fix it in seven days! Start today."
        let sentences = ScriptSentences.split(script)
        XCTAssertEqual(sentences.count, 3)
        // Whisper mishears "workflow" as "work flow" and "seven" as "sever".
        let heard = [
            WhisperWord(text: "Your", start: 0.10, end: 0.30),
            WhisperWord(text: "work", start: 0.32, end: 0.55),
            WhisperWord(text: "flow", start: 0.56, end: 0.80),
            WhisperWord(text: "is", start: 0.85, end: 0.95),
            WhisperWord(text: "broken", start: 1.00, end: 1.45),
            WhisperWord(text: "We", start: 1.80, end: 1.95),
            WhisperWord(text: "fix", start: 2.00, end: 2.25),
            WhisperWord(text: "it", start: 2.30, end: 2.40),
            WhisperWord(text: "in", start: 2.45, end: 2.55),
            WhisperWord(text: "sever", start: 2.60, end: 2.95),
            WhisperWord(text: "days", start: 3.00, end: 3.35),
            WhisperWord(text: "Start", start: 3.80, end: 4.10),
            WhisperWord(text: "today", start: 4.15, end: 4.60),
        ]
        let aligned = ForcedAlignment.align(
            scriptSentences: sentences, whisperWords: heard, audioDurationSec: 5.0)
        XCTAssertEqual(aligned.count, 3)
        // Script text is truth, misheard words keep script spelling.
        XCTAssertEqual(aligned[0].text, "Your workflow is broken.")
        XCTAssertEqual(aligned[0].words.map(\.word), ["Your", "workflow", "is", "broken."])
        XCTAssertEqual(aligned[1].words.map(\.word),
                       ["We", "fix", "it", "in", "seven", "days!"])
        // Both levels: sentence bounds wrap their word times, in order.
        for sentence in aligned {
            XCTAssertEqual(sentence.start, sentence.words.first!.start, accuracy: 0.001)
            XCTAssertGreaterThanOrEqual(sentence.end, sentence.words.last!.end - 0.001)
            for (a, b) in zip(sentence.words, sentence.words.dropFirst()) {
                XCTAssertLessThanOrEqual(a.start, b.start)
                XCTAssertLessThan(a.start, a.end)
            }
        }
        XCTAssertLessThan(aligned[0].end, aligned[1].start + 0.5)
        XCTAssertEqual(aligned[2].start, 3.80, accuracy: 0.01)
    }

    func testSentenceSceneRetimingCutsOnlyOnSentenceStarts() {
        let sentences: [AlignedSentence] = (0..<6).map { i in
            let start = Double(i) * 2
            let words = [
                AlignedWord(word: "Sentence", start: start, end: start + 0.9),
                AlignedWord(word: "\(i).", start: start + 0.9, end: start + 1.8)
            ]
            return AlignedSentence(text: "Sentence \(i).", start: start, end: start + 1.8, words: words)
        }
        let alignment = VoiceAlignment(
            audioFile: "voiceover.mp3", model: "test", durationSeconds: 12,
            sentences: sentences)
        let scenes = (0..<3).map { _ in SceneClip(type: .blankTitle, title: "S", transitionIn: TransitionSpec(type: .none, durationFrames: 0)) }
        let retimed = SentenceSceneRetiming.retime(scenes: scenes, alignment: alignment, fps: 30)
        // 12.4s total, 3 scenes grouped 2 sentences each: ~4.13s scenes.
        XCTAssertEqual(retimed[0].durationFrames, 120, accuracy: 2)
        XCTAssertEqual(retimed[1].durationFrames, 120, accuracy: 2)
        XCTAssertEqual(retimed.reduce(0) { $0 + $1.durationFrames }, 372, accuracy: 3)
    }

    /// Same failure through alignment: sentence starts clustered late
    /// (sentence 2 starts at 40s of 60s) must not make scene 1 huge.
    func testSentenceRetimingClusteredLateStartsStayBalanced() {
        let starts = [0.0, 40, 42, 44, 46, 48, 50, 52, 54, 56]
        let sentences: [AlignedSentence] = starts.enumerated().map { i, start in
            AlignedSentence(
                text: "Sentence \(i).", start: start, end: start + 1.8,
                words: [AlignedWord(word: "Sentence", start: start, end: start + 0.9),
                        AlignedWord(word: "\(i).", start: start + 0.9, end: start + 1.8)])
        }
        let alignment = VoiceAlignment(
            audioFile: "voiceover.mp3", model: "test", durationSeconds: 60,
            sentences: sentences)
        let scenes = (0..<10).map { _ in
            SceneClip(type: .blankTitle, title: "S",
                      transitionIn: TransitionSpec(type: .none, durationFrames: 0))
        }
        let retimed = SentenceSceneRetiming.retime(scenes: scenes, alignment: alignment, fps: 30)
        let secs = retimed.map { Double($0.durationFrames) / 30 }
        XCTAssertLessThan(secs[0], 15, "first scene huge: \(secs)")
        for (i, sec) in secs.enumerated() {
            XCTAssertLessThanOrEqual(sec, 15.1, "scene \(i) over 2.5x average: \(secs)")
            XCTAssertGreaterThanOrEqual(sec, 1.0, "scene \(i) squeezed: \(secs)")
        }
        XCTAssertEqual(secs.reduce(0, +), 60.4, accuracy: 0.2)
    }

    func testWhisperJSONParsingMergesSubwords() {
        let json = """
        {"transcription":[{"text":" Hello world","offsets":{"from":0,"to":900},"tokens":[
          {"text":"[_BEG_]","offsets":{"from":0,"to":0}},
          {"text":" Hello","offsets":{"from":100,"to":400}},
          {"text":" wor","offsets":{"from":450,"to":650}},
          {"text":"ld","offsets":{"from":650,"to":900}}
        ]}]}
        """
        let words = WhisperEngine.parseWhisperJSON(Data(json.utf8))
        XCTAssertEqual(words.map(\.text), ["Hello", "world"])
        XCTAssertEqual(words[1].start, 0.45, accuracy: 0.001)
        XCTAssertEqual(words[1].end, 0.90, accuracy: 0.001)
    }

    func testAlignmentSummaryIsSentencesOnlyAndCompact() throws {
        let alignment = VoiceAlignment(
            audioFile: "voiceover.mp3", model: "test", durationSeconds: 4,
            sentences: [
                AlignedSentence(text: "Hello world.", start: 0, end: 2,
                                words: [AlignedWord(word: "Hello", start: 0, end: 1),
                                        AlignedWord(word: "world.", start: 1, end: 2)]),
                AlignedSentence(text: "Again now.", start: 2, end: 4,
                                words: [AlignedWord(word: "Again", start: 2, end: 3),
                                        AlignedWord(word: "now.", start: 3, end: 4)]),
            ])
        let summary = alignment.summary
        XCTAssertEqual(summary.sentenceCount, 2)
        XCTAssertEqual(summary.sentences[0].wordCount, 2)
        XCTAssertEqual(summary.compactText, "[0] 0.00-2.00 Hello world.\n[1] 2.00-4.00 Again now.")
        // Summary JSON must not carry word timings.
        let json = String(data: try JSONEncoder().encode(summary), encoding: .utf8) ?? ""
        XCTAssertFalse(json.contains("Hello@"))
        XCTAssertFalse(json.contains("\"words\""))
        XCTAssertEqual(alignment.compactWordsText(sentenceIndex: 1),
                       "[1] 2.00-4.00 Again now.\nAgain@2.00-3.00 now.@3.00-4.00")
        XCTAssertNil(alignment.compactWordsText(sentenceIndex: 9))
    }

    func testTokenEconomyScaffoldPieces() {
        XCTAssertTrue(ProjectStore.tokenEconomySection.contains("/compact"))
        XCTAssertTrue(ProjectStore.tokenEconomySection.contains("style.md"))
        XCTAssertTrue(ProjectStore.tokenEconomySection.contains("node_modules"))
        XCTAssertTrue(ProjectStore.projectGitignore.contains("codes/public/player.js"))
        XCTAssertTrue(ProjectStore.projectGitignore.contains("codes/package-lock.json"))
        XCTAssertTrue(ProjectStore.projectGitignore.contains("outputs/"))
    }

    // MARK: Audio-first planning (v2.5.0): storyboard, scene count, estimate

    func testScriptDurationEstimate() {
        // 400 words at 145 wpm = ~165.5s; label carries target, info only.
        let script = Array(repeating: "word", count: 400).joined(separator: " ") + "."
        let estimate = ScriptDurationEstimate.estimate(cleanScript: script)
        XCTAssertEqual(estimate.wordCount, 400)
        XCTAssertEqual(estimate.estimatedSeconds, 400.0 / 145.0 * 60, accuracy: 0.01)
        XCTAssertTrue(estimate.label(targetSeconds: 90).contains("~400 words"))
        XCTAssertTrue(estimate.label(targetSeconds: 90).contains("target 1m30s"))
        // Expression tags / headings are not spoken words.
        let tagged = ScriptDurationEstimate.estimate(
            cleanScript: "# Title\n[excited] Hello brave world. [pause] Again now.")
        XCTAssertEqual(tagged.wordCount, 5)
        XCTAssertEqual(ScriptDurationEstimate.formatSeconds(165), "2m45s")
        XCTAssertEqual(ScriptDurationEstimate.formatSeconds(90), "1m30s")
        XCTAssertEqual(ScriptDurationEstimate.formatSeconds(45), "45s")
    }

    func testSceneCountSuggestionFromAudio() {
        // Asked 90s, audio came out ~3 minutes: ~30 scenes at 6s each.
        XCTAssertEqual(SceneCountSuggestion.suggestedCount(audioDurationSec: 180, targetSceneSec: 6), 30)
        XCTAssertEqual(SceneCountSuggestion.suggestedCount(audioDurationSec: 90, targetSceneSec: 6), 15)
        XCTAssertEqual(SceneCountSuggestion.suggestedCount(audioDurationSec: 180, targetSceneSec: 4), 45)
        XCTAssertEqual(SceneCountSuggestion.suggestedCount(audioDurationSec: 180, targetSceneSec: 8), 23)
        XCTAssertEqual(SceneCountSuggestion.suggestedCount(audioDurationSec: 0), 1)
        XCTAssertTrue(SceneCountSuggestion.isVeryDifferent(existing: 15, suggested: 30))
        XCTAssertFalse(SceneCountSuggestion.isVeryDifferent(existing: 28, suggested: 30))
        let note = SceneCountSuggestion.note(audioDurationSec: 180, targetSceneSec: 6, existingScenes: 15)
        XCTAssertTrue(note.contains("~30 scenes"))
        XCTAssertTrue(note.contains("kept, not deleted"))
    }

    func testSentenceGroupsApproximateBalanced() {
        // 30 equal sentences into ~30 groups = one each; into 15 = pairs.
        let weights = Array(repeating: 6.0, count: 30)
        XCTAssertEqual(SceneCountSuggestion.sentenceGroups(weights: weights, count: 30).count, 30)
        let pairs = SceneCountSuggestion.sentenceGroups(weights: weights, count: 15)
        XCTAssertEqual(pairs.count, 15)
        XCTAssertEqual(pairs.first?.start, 0)
        XCTAssertEqual(pairs.last?.end, 29)
        XCTAssertTrue(SceneCountSuggestion.sentenceGroups(weights: [], count: 5).isEmpty)
    }

    func testStoryboardDraftAndAlignmentBindingPreservesVisuals() {
        let script = "First point lands here. Second point follows now. Third point closes it."
        let draft = Storyboard.draft(projectName: "Demo", cleanScript: script)
        XCTAssertTrue(draft.contains("Status: DRAFT"))
        XCTAssertTrue(draft.contains("## Scene 1 — Sentences"))
        XCTAssertTrue(draft.contains("- On screen: TODO"))
        XCTAssertTrue(draft.contains("Audio is the truth"))
        // Agent fills in a real visual; binding must preserve it verbatim.
        let filled = draft.replacingOccurrences(
            of: "- On screen: TODO — what the viewer sees",
            with: "- On screen: Big lime counter ticking up over a clean white card")
        let alignment = VoiceAlignment(
            audioFile: "voiceover.mp3", model: "test", durationSeconds: 18,
            sentences: [
                AlignedSentence(text: "First point lands here.", start: 0, end: 6, words: []),
                AlignedSentence(text: "Second point follows now.", start: 6, end: 12, words: []),
                AlignedSentence(text: "Third point closes it.", start: 12, end: 18, words: []),
            ])
        let bound = Storyboard.boundToAlignment(
            storyboard: filled, alignment: alignment, projectName: "Demo")
        XCTAssertTrue(bound.contains("Status: FINAL"))
        XCTAssertTrue(bound.contains("Big lime counter ticking up over a clean white card"))
        XCTAssertTrue(bound.contains("- Time: 0.00s-"))
        XCTAssertFalse(bound.contains("Status: DRAFT"))
        // No usable storyboard: bound entries are generated from alignment.
        let generated = Storyboard.boundToAlignment(
            storyboard: "", alignment: alignment, projectName: "Demo")
        XCTAssertTrue(generated.contains("Status: FINAL"))
        XCTAssertTrue(generated.contains("## Scene 1"))
        // Long scene warns about a sub-visual.
        let longAlignment = VoiceAlignment(
            audioFile: "voiceover.mp3", model: "test", durationSeconds: 30,
            sentences: [AlignedSentence(text: "One very long sentence.", start: 0, end: 30, words: [])])
        let longBound = Storyboard.boundToAlignment(
            storyboard: "", alignment: longAlignment, projectName: "Demo")
        XCTAssertTrue(longBound.contains("add a sub-visual"))
    }

    func testTargetSceneSecondsLegacyDefaultAndRoundTrip() throws {
        let legacy = try JSONDecoder().decode(
            CompositionSettings.self, from: Data("{\"id\":\"MainVideo\"}".utf8))
        XCTAssertEqual(legacy.effectiveTargetSceneSeconds, 6, accuracy: 0.001)
        var comp = CompositionSettings()
        comp.targetSceneSeconds = 8
        let back = try JSONDecoder().decode(
            CompositionSettings.self, from: JSONEncoder().encode(comp))
        XCTAssertEqual(back.effectiveTargetSceneSeconds, 8, accuracy: 0.001)
    }

    func testStoryboardFileCreatedAndBoundOnAlignment() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("storyboard-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let tpl = root.appendingPathComponent("tpl")
        try FileManager.default.createDirectory(
            at: tpl.appendingPathComponent("src"), withIntermediateDirectories: true)
        try "{}".write(to: tpl.appendingPathComponent("package.json"),
                       atomically: true, encoding: .utf8)
        let projRoot = root.appendingPathComponent("proj")
        let store = ProjectStore()
        let script = "Alpha opens the story. Beta builds the middle. Gamma closes with proof."
        _ = try store.createStructuredProject(
            templateURL: tpl, blankTemplateURL: tpl, rootURL: projRoot,
            projectName: "StoryboardDemo", width: 720, height: 1280, fps: 60,
            brandName: "B", websiteUrl: "x.com", ctaText: "Go", ratioLabel: "9:16",
            userScript: script, templateMode: .fromSample)
        let visualURL = projRoot.appendingPathComponent("scripts/visual-script-storyboard.txt")
        XCTAssertTrue(FileManager.default.fileExists(atPath: visualURL.path))
        let draft = try String(contentsOf: visualURL, encoding: .utf8)
        XCTAssertTrue(draft.contains("Status: DRAFT"))
        let agents = try String(contentsOf: projRoot.appendingPathComponent("AGENTS.md"), encoding: .utf8)
        XCTAssertTrue(agents.contains("visual-script-storyboard.txt"))
        XCTAssertTrue(agents.contains("NEVER cut or shorten"))
        // Agent writes a visual, then alignment binds times, keeping text.
        try store.saveVisualScript(
            draft.replacingOccurrences(of: "- Big text: TODO — the large on-screen words (or none)",
                                       with: "- Big text: ALPHA"),
            rootURL: projRoot)
        let alignment = VoiceAlignment(
            audioFile: "voiceover.mp3", model: "test", durationSeconds: 180,
            sentences: [
                AlignedSentence(text: "Alpha opens the story.", start: 0, end: 60, words: []),
                AlignedSentence(text: "Beta builds the middle.", start: 60, end: 120, words: []),
                AlignedSentence(text: "Gamma closes with proof.", start: 120, end: 180, words: []),
            ])
        let project = try store.applyAlignment(alignment, rootURL: projRoot)
        // No scenes existed: ~30 suggested from 180s audio, capped by the
        // 3 whole sentences available for grouping.
        XCTAssertEqual(project.scenes.count, 3)
        let bound = try String(contentsOf: visualURL, encoding: .utf8)
        XCTAssertTrue(bound.contains("Status: FINAL"))
        XCTAssertTrue(bound.contains("- Big text: ALPHA"))
        XCTAssertTrue(bound.contains("Suggested scenes: ~30"))
        XCTAssertEqual(store.readScripts(rootURL: projRoot).visual, bound)
    }

    func testShortCommandsInGeneratedAgentsMd() throws {
        // v2.5.1: topic/details at creation, then only three short commands.
        let section = ProjectStore.shortCommandsSection(
            durationLabel: "90s ±30s", targetSceneSec: 6)
        XCTAssertTrue(section.contains(ProjectStore.shortCommandsMarker))
        XCTAssertTrue(section.contains("\"generate script\""))
        XCTAssertTrue(section.contains("\"generate visual script\""))
        XCTAssertTrue(section.contains("\"make the video\""))
        XCTAssertTrue(section.contains("does NOT supply a script"))
        XCTAssertTrue(section.contains("only AFTER audio is imported and aligned"))
        XCTAssertTrue(section.contains("~6s per scene"))
        XCTAssertTrue(section.contains("NEVER cut or shorten"))

        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("shortcmd-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let tpl = root.appendingPathComponent("tpl")
        try FileManager.default.createDirectory(
            at: tpl.appendingPathComponent("src"), withIntermediateDirectories: true)
        try "{}".write(to: tpl.appendingPathComponent("package.json"),
                       atomically: true, encoding: .utf8)
        let projRoot = root.appendingPathComponent("proj")
        let store = ProjectStore()
        _ = try store.createStructuredProject(
            templateURL: tpl, blankTemplateURL: tpl, rootURL: projRoot,
            projectName: "ShortCmdDemo", width: 720, height: 1280, fps: 60,
            brandName: "B", websiteUrl: "x.com", ctaText: "Go", ratioLabel: "9:16",
            scriptTopic: "Why workflows break", templateMode: .fromSample)
        let agents = try String(contentsOf: projRoot.appendingPathComponent("AGENTS.md"),
                                encoding: .utf8)
        XCTAssertTrue(agents.contains(ProjectStore.shortCommandsMarker))
        XCTAssertTrue(agents.contains("\"generate script\""))
        XCTAssertTrue(agents.contains("\"generate visual script\""))
        XCTAssertTrue(agents.contains("\"make the video\""))
        XCTAssertTrue(agents.contains("Why workflows break"))
        let readme = try String(contentsOf: projRoot.appendingPathComponent("README.md"),
                                encoding: .utf8)
        XCTAssertTrue(readme.contains("generate visual script"))
    }

    func testShortCommandsMigrationIdempotent() throws {
        // Existing (pre-v2.5.1) project: AGENTS.md without the section gains
        // it once on alignment, and never twice.
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("shortmig-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let tpl = root.appendingPathComponent("tpl")
        try FileManager.default.createDirectory(
            at: tpl.appendingPathComponent("src"), withIntermediateDirectories: true)
        try "{}".write(to: tpl.appendingPathComponent("package.json"),
                       atomically: true, encoding: .utf8)
        let projRoot = root.appendingPathComponent("proj")
        let store = ProjectStore()
        _ = try store.createStructuredProject(
            templateURL: tpl, blankTemplateURL: tpl, rootURL: projRoot,
            projectName: "MigDemo", width: 720, height: 1280, fps: 60,
            brandName: "B", websiteUrl: "x.com", ctaText: "Go", ratioLabel: "9:16",
            userScript: "Alpha opens. Beta closes.", templateMode: .fromSample)
        // Simulate a pre-v2.5.1 project file.
        let agentsURL = projRoot.appendingPathComponent("AGENTS.md")
        try "# AGENTS.md — MigDemo\n\nOld instructions, alignment.json mentioned.\n"
            .write(to: agentsURL, atomically: true, encoding: .utf8)
        let alignment = VoiceAlignment(
            audioFile: "voiceover.mp3", model: "test", durationSeconds: 12,
            sentences: [
                AlignedSentence(text: "Alpha opens.", start: 0, end: 6, words: []),
                AlignedSentence(text: "Beta closes.", start: 6, end: 12, words: []),
            ])
        _ = try store.applyAlignment(alignment, rootURL: projRoot)
        var agents = try String(contentsOf: agentsURL, encoding: .utf8)
        XCTAssertEqual(agents.components(separatedBy: ProjectStore.shortCommandsMarker).count - 1, 1)
        XCTAssertTrue(agents.contains("\"generate visual script\""))
        XCTAssertEqual(agents.components(separatedBy: ProjectStore.styleProfileMarker).count - 1, 1)
        XCTAssertEqual(agents.components(separatedBy: ProjectStore.captionsMarker).count - 1, 1)
        XCTAssertTrue(agents.contains("Captions (v2.5.1): ON")) // legacy default
        // Second alignment must not duplicate the sections.
        _ = try store.applyAlignment(alignment, rootURL: projRoot)
        agents = try String(contentsOf: agentsURL, encoding: .utf8)
        XCTAssertEqual(agents.components(separatedBy: ProjectStore.shortCommandsMarker).count - 1, 1)
        XCTAssertEqual(agents.components(separatedBy: ProjectStore.styleProfileMarker).count - 1, 1)
        XCTAssertEqual(agents.components(separatedBy: ProjectStore.captionsMarker).count - 1, 1)
    }

    func testWeakModelProofAndStyleProfileAndCaptionsInstructions() {
        let section = ProjectStore.shortCommandsSection(
            durationLabel: "90s ±30s", targetSceneSec: 6, captionsEnabled: false)
        // Weak-model-proof: steps, exact paths, examples, checklists, if-missing.
        XCTAssertTrue(section.contains("scripts/voiceover-script-clean.txt"))
        XCTAssertTrue(section.contains("Checklist before saying done"))
        XCTAssertTrue(section.contains("Common mistake"))
        XCTAssertTrue(section.contains("never guess"))
        XCTAssertTrue(section.contains("Captions are OFF"))
        let profile = ProjectStore.sampleStyleProfileSection
        XCTAssertTrue(profile.contains(ProjectStore.styleProfileMarker))
        XCTAssertTrue(profile.contains("sample/style-profile.md"))
        XCTAssertTrue(profile.contains("frame-by-frame"))
        XCTAssertTrue(profile.contains("exact hex"))
        XCTAssertTrue(profile.contains("REUSE the profile"))
        XCTAssertTrue(profile.contains("NEVER ship the sample's own logo"))
        let on = ProjectStore.captionsSection(enabled: true)
        XCTAssertTrue(on.contains("Captions (v2.5.1): ON"))
        XCTAssertTrue(on.contains("ONLY from alignment"))
        XCTAssertTrue(on.contains("safe zone"))
        let off = ProjectStore.captionsSection(enabled: false)
        XCTAssertTrue(off.contains("Captions (v2.5.1): OFF"))
        XCTAssertTrue(off.contains("Do NOT add any caption"))
    }

    func testCaptionsLegacyDefaultOnAndRoundTrip() throws {
        let legacy = try JSONDecoder().decode(
            CompositionSettings.self, from: Data("{\"id\":\"MainVideo\"}".utf8))
        XCTAssertTrue(legacy.effectiveCaptionsEnabled)
        var comp = CompositionSettings()
        comp.captionsEnabled = false
        let back = try JSONDecoder().decode(
            CompositionSettings.self, from: JSONEncoder().encode(comp))
        XCTAssertFalse(back.effectiveCaptionsEnabled)
    }

    func testFinalScriptStripsTagsAndDetectsWordChanges() {
        let final = "[excited] Hello brave world. [pause] This stays simple.\n\n[warm] Final line here."
        XCTAssertEqual(FinalScript.cleanText(fromFinalExpression: final),
                       "Hello brave world. This stays simple.\n\nFinal line here.")
        // Tag-only edit: words identical, alignment unaffected.
        XCTAssertFalse(FinalScript.wordsChanged(
            previousClean: "Hello brave world. This stays simple.\n\nFinal line here.",
            finalText: "[serious] Hello brave world. This stays simple. [laughs]\n\nFinal line here."))
        // Word edit inside ElevenLabs: detected.
        XCTAssertTrue(FinalScript.wordsChanged(
            previousClean: "Hello brave world.",
            finalText: "[excited] Hello brave new world."))
    }

    func testAlignmentMatchQualityHighAndLow() {
        let script = ["Hello brave world today.", "We build simple systems."]
        let heardGood = ["Hello", "brave", "world", "today", "We", "build", "simple", "systems"]
            .enumerated().map { WhisperWord(text: $0.element, start: Double($0.offset), end: Double($0.offset) + 0.8) }
        let good = ForcedAlignment.alignWithQuality(
            scriptSentences: script, whisperWords: heardGood, audioDurationSec: 8)
        XCTAssertEqual(good.matchQuality, 1, accuracy: 0.001)
        // Audio says something else entirely (script edited in ElevenLabs).
        let heardBad = ["Completely", "different", "spoken", "words", "here", "now", "yes", "okay"]
            .enumerated().map { WhisperWord(text: $0.element, start: Double($0.offset), end: Double($0.offset) + 0.8) }
        let bad = ForcedAlignment.alignWithQuality(
            scriptSentences: script, whisperWords: heardBad, audioDurationSec: 8)
        XCTAssertLessThan(bad.matchQuality, 0.75)
        let alignment = VoiceAlignment(audioFile: "v.mp3", model: "t", durationSeconds: 8,
                                       sentences: bad.sentences, matchQuality: bad.matchQuality)
        XCTAssertNotNil(alignment.matchQualityWarning)
        XCTAssertTrue(alignment.matchQualityWarning?.contains("final ElevenLabs text") == true)
        // Legacy alignment.json without matchQuality still decodes.
        let legacy = "{\"version\":1,\"audioFile\":\"v.mp3\",\"model\":\"t\",\"durationSeconds\":8,\"generatedAt\":\"2026-12-31T00:00:00Z\",\"sentences\":[]}"
        let decoded = try? JSONDecoder().decode(VoiceAlignment.self, from: Data(legacy.utf8))
        XCTAssertNotNil(decoded)
        XCTAssertNil(decoded?.matchQuality)
        XCTAssertNil(decoded?.matchQualityWarning)
    }

    func testAlignmentStalenessDetection() {
        let alignment = VoiceAlignment(
            audioFile: "v.mp3", model: "t", durationSeconds: 12,
            sentences: [
                AlignedSentence(text: "Alpha opens.", start: 0, end: 6, words: []),
                AlignedSentence(text: "Beta closes.", start: 6, end: 12, words: []),
            ])
        // Matching script: not stale. No alignment / empty script: nil.
        XCTAssertNil(AlignmentStaleness.note(
            cleanScript: "Alpha opens. Beta closes.", alignment: alignment))
        XCTAssertNil(AlignmentStaleness.note(
            cleanScript: "Alpha opens. Beta closes.", alignment: nil))
        XCTAssertNil(AlignmentStaleness.note(cleanScript: "", alignment: alignment))
        // The live bug: script rewritten after sync (7 aligned, 40 new).
        let many = (1...40).map { "Sentence number \($0) here." }
            .joined(separator: " ")
        let stale = AlignmentStaleness.note(cleanScript: many, alignment: alignment)
        XCTAssertEqual(stale,
            "Alignment is stale — script has 40 sentences, alignment has 2. Re-align to bind scenes/storyboard to real times.")
        // Same count, different words: still stale.
        let rewritten = AlignmentStaleness.note(
            cleanScript: "Gamma starts. Delta ends.", alignment: alignment)
        XCTAssertTrue(rewritten?.contains("words changed") == true)
        // Bengali danda sentences split the same way alignment splits.
        let bn = VoiceAlignment(
            audioFile: "v.mp3", model: "t", durationSeconds: 4,
            sentences: [AlignedSentence(text: "প্রথম বাক্য।", start: 0, end: 4, words: [])])
        XCTAssertNotNil(AlignmentStaleness.note(
            cleanScript: "প্রথম বাক্য। দ্বিতীয় বাক্য।", alignment: bn))
        XCTAssertNil(AlignmentStaleness.note(
            cleanScript: "প্রথম বাক্য।", alignment: bn))
    }

    func testStaleRecoveryInstructionMigrationIdempotent() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("stalemig-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let tpl = root.appendingPathComponent("tpl")
        try FileManager.default.createDirectory(
            at: tpl.appendingPathComponent("src"), withIntermediateDirectories: true)
        try "{}".write(to: tpl.appendingPathComponent("package.json"),
                       atomically: true, encoding: .utf8)
        let projRoot = root.appendingPathComponent("proj")
        let store = ProjectStore()
        _ = try store.createStructuredProject(
            templateURL: tpl, blankTemplateURL: tpl, rootURL: projRoot,
            projectName: "StaleDemo", width: 720, height: 1280, fps: 60,
            brandName: "B", websiteUrl: "x.com", ctaText: "Go", ratioLabel: "9:16",
            userScript: "Alpha opens. Beta closes.", templateMode: .fromSample)
        // New projects carry the recovery line from birth.
        let agentsURL = projRoot.appendingPathComponent("AGENTS.md")
        var agents = try String(contentsOf: agentsURL, encoding: .utf8)
        XCTAssertTrue(agents.contains("Re-align Audio"))
        // Simulate a pre-v2.5.2 project: section arrives once, never twice.
        try "# AGENTS.md — StaleDemo\n\nOld instructions, alignment.json mentioned.\n"
            .write(to: agentsURL, atomically: true, encoding: .utf8)
        let alignment = VoiceAlignment(
            audioFile: "voiceover.mp3", model: "test", durationSeconds: 12,
            sentences: [
                AlignedSentence(text: "Alpha opens.", start: 0, end: 6, words: []),
                AlignedSentence(text: "Beta closes.", start: 6, end: 12, words: []),
            ])
        _ = try store.applyAlignment(alignment, rootURL: projRoot)
        agents = try String(contentsOf: agentsURL, encoding: .utf8)
        XCTAssertEqual(agents.components(separatedBy: "Stale Alignment Recovery (v2.5.2)").count - 1, 1)
        _ = try store.applyAlignment(alignment, rootURL: projRoot)
        agents = try String(contentsOf: agentsURL, encoding: .utf8)
        XCTAssertEqual(agents.components(separatedBy: "Stale Alignment Recovery (v2.5.2)").count - 1, 1)
    }

    func testBundledRemotionSkillScaffoldAndBackfill() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("skillmig-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let tpl = root.appendingPathComponent("tpl")
        try FileManager.default.createDirectory(
            at: tpl.appendingPathComponent("src"), withIntermediateDirectories: true)
        try "{}".write(to: tpl.appendingPathComponent("package.json"),
                       atomically: true, encoding: .utf8)
        let projRoot = root.appendingPathComponent("proj")
        let store = ProjectStore()
        _ = try store.createStructuredProject(
            templateURL: tpl, blankTemplateURL: tpl, rootURL: projRoot,
            projectName: "SkillDemo", width: 720, height: 1280, fps: 60,
            brandName: "B", websiteUrl: "x.com", ctaText: "Go", ratioLabel: "9:16",
            userScript: "Alpha opens. Beta closes.", templateMode: .fromSample)
        // New project carries the actual skill file + Claude symlink.
        let skillURL = projRoot.appendingPathComponent(
            ".agents/skills/remotion-studio-best-practices/SKILL.md")
        let skill = try String(contentsOf: skillURL, encoding: .utf8)
        XCTAssertTrue(skill.contains("name: remotion-studio-best-practices"))
        XCTAssertTrue(skill.contains("useCurrentFrame"))
        XCTAssertTrue(skill.contains("staticFile"))
        let linkDest = try FileManager.default.destinationOfSymbolicLink(
            atPath: projRoot.appendingPathComponent(".claude/skills").path)
        XCTAssertEqual(linkDest, "../.agents/skills")
        // AGENTS.md points at the exact path, no generic line remains.
        let agentsURL = projRoot.appendingPathComponent("AGENTS.md")
        var agents = try String(contentsOf: agentsURL, encoding: .utf8)
        XCTAssertTrue(agents.contains(".agents/skills/remotion-studio-best-practices/SKILL.md"))
        XCTAssertTrue(agents.contains("npx skills add remotion-dev/skills"))
        XCTAssertFalse(agents.contains(
            "Remotion best practices: follow the official Remotion documentation"))
        // Existing project: backfill once, never overwrite user edits.
        try "# AGENTS.md — SkillDemo\n\nOld instructions.\n"
            .write(to: agentsURL, atomically: true, encoding: .utf8)
        try "USER EDITED SKILL".write(to: skillURL, atomically: true, encoding: .utf8)
        store.ensureProjectInstructions(rootURL: projRoot)
        agents = try String(contentsOf: agentsURL, encoding: .utf8)
        XCTAssertEqual(agents.components(separatedBy: ProjectStore.remotionSkillMarker).count - 1, 1)
        XCTAssertEqual(try String(contentsOf: skillURL, encoding: .utf8), "USER EDITED SKILL")
        store.ensureProjectInstructions(rootURL: projRoot)
        agents = try String(contentsOf: agentsURL, encoding: .utf8)
        XCTAssertEqual(agents.components(separatedBy: ProjectStore.remotionSkillMarker).count - 1, 1)
    }
}
