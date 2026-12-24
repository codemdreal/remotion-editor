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
