import Foundation

/// Audio-first workflow (Md Real, 2026-12-24): script first, then the user
/// records/generates audio elsewhere, then scenes are timed FROM that audio.
/// Audio is the master clock; video always follows it, never the reverse.
public enum ScriptSource: String, Codable, CaseIterable, Sendable, Identifiable {
    case userProvided = "user"
    case aiGenerated = "ai"
    public var id: String { rawValue }
    public var displayName: String {
        switch self {
        case .userProvided: return "I will provide the script"
        case .aiGenerated: return "Generate script for me (with timestamps)"
        }
    }
}

public enum ProjectFlowState: String, Codable, CaseIterable, Sendable, Identifiable {
    case scriptReady
    case waitingForAudio
    case audioSynced
    case rendering
    case done
    public var id: String { rawValue }
    public var displayName: String {
        switch self {
        case .scriptReady: return "Script"
        case .waitingForAudio: return "Waiting for audio"
        case .audioSynced: return "Audio synced"
        case .rendering: return "Rendering"
        case .done: return "Done"
        }
    }
    /// Render is only allowed once real audio has timed the scenes.
    public var canRender: Bool { self == .audioSynced || self == .done }
    public func canTransition(to next: ProjectFlowState) -> Bool {
        switch (self, next) {
        case (.scriptReady, .waitingForAudio),
             (.waitingForAudio, .audioSynced),
             (.waitingForAudio, .scriptReady),
             (.audioSynced, .rendering),
             (.audioSynced, .waitingForAudio),   // script edited / new audio needed
             (.audioSynced, .scriptReady),
             (.rendering, .done),
             (.rendering, .audioSynced),          // render failed / cancelled
             (.done, .rendering),
             (.done, .waitingForAudio),
             (.done, .scriptReady):
            return true
        default:
            return self == next
        }
    }
}

public enum AudioTrackKind: String, Codable, CaseIterable, Sendable {
    case voiceover
    case sfx
    case music
    case other
}

public enum SfxType: String, Codable, CaseIterable, Sendable {
    case whoosh
    case tick
    case sting
    // NOTE: Pop / Pop Strong are permanently banned (Md Real rule) and are
    // deliberately not representable here.
    public var fileName: String { "sfx/\(rawValue).wav" }
    public var defaultVolume: Double {
        switch self {
        case .whoosh: return 1.0 / 3.0   // Whoosh always one-third volume
        case .tick: return 0.5
        case .sting: return 0.8
        }
    }
}

public struct SfxCue: Equatable, Sendable {
    public var type: SfxType
    public var startFrame: Int
    public var volume: Double
    public init(type: SfxType, startFrame: Int, volume: Double? = nil) {
        self.type = type
        self.startFrame = max(0, startFrame)
        self.volume = volume ?? type.defaultVolume
    }
}

/// Balanced cut selection shared by pause-sync and sentence-sync.
///
/// Bug fixed in v2.4.0 (Md Real, 2026-12-31): cuts used to be the FIRST
/// detected pauses, greedily. TTS voiceover often has no detectable
/// silence for a long stretch, so the first pause can land very late —
/// scene 1 became huge and every later scene was squeezed to minimums.
/// Now each boundary starts from its ideal position (proportional to the
/// scenes' original durations) and snaps to the nearest candidate
/// (pause / sentence start / word start) inside a window around that
/// ideal. A sanity cap keeps every scene within 2.5x the average scene
/// length; when no candidate can produce a sane cut, the ideal itself
/// is used, so lengths stay balanced instead of collapsing.
public enum BalancedCuts {
    public static func cuts(
        ideals: [Double],
        candidates: [Double],
        totalSec: Double,
        minSceneSec: Double = 1.2
    ) -> [Double] {
        let sceneCount = ideals.count + 1
        guard sceneCount > 1, totalSec > 0 else { return [] }
        let average = totalSec / Double(sceneCount)
        let maxSceneSec = max(2.5 * average, minSceneSec)
        let snapWindow = max(0.6 * average, 2.0)
        let sorted = candidates.sorted()
        var cuts: [Double] = []
        var prev = 0.0
        for (i, ideal) in ideals.enumerated() {
            let scenesAfter = Double(sceneCount - 1 - i)
            // Feasible window: min length for this and later scenes, the
            // 2.5x-average cap for this scene, and enough room that the
            // remaining scenes can also stay under the cap.
            var lo = max(prev + minSceneSec, totalSec - maxSceneSec * scenesAfter)
            var hi = min(totalSec - minSceneSec * scenesAfter, prev + maxSceneSec)
            if hi < lo { hi = lo }
            lo = min(lo, hi)
            let snapped = sorted
                .filter { $0 >= lo && $0 <= hi && abs($0 - ideal) <= snapWindow }
                .min { abs($0 - ideal) < abs($1 - ideal) }
            let cut = snapped ?? min(max(ideal, lo), hi)
            cuts.append(cut)
            prev = cut
        }
        return cuts
    }

    /// True when any scene implied by these cuts exceeds the sanity cap.
    public static func isUnbalanced(cuts: [Double], totalSec: Double) -> Bool {
        let boundaries = [0.0] + cuts.sorted() + [totalSec]
        guard boundaries.count > 2, totalSec > 0 else { return false }
        let average = totalSec / Double(boundaries.count - 1)
        let cap = 2.5 * average
        return zip(boundaries, boundaries.dropFirst()).contains { $1 - $0 > cap }
    }
}

/// Pure scene retiming from real audio. Boundaries start from ideal
/// positions proportional to the scenes' previous durations and snap to
/// the nearest detected pause; no scene may exceed 2.5x the average
/// length (see BalancedCuts). The last scene ends exactly at the audio
/// end (plus a short tail), so total video length tracks audio.
public enum SceneRetiming {
    public static func retime(
        scenes: [SceneClip],
        pauseTimestampsSec: [Double],
        audioDurationSec: Double,
        fps: Int,
        minSceneSec: Double = 1.2,
        tailSec: Double = 0.4
    ) -> [SceneClip] {
        guard !scenes.isEmpty, audioDurationSec > 0, fps > 0 else { return scenes }
        let totalSec = audioDurationSec + tailSec
        if scenes.count == 1 {
            var out = scenes
            out[0].durationFrames = max(30, Int(round(totalSec * Double(fps))))
            return out
        }
        let weights = scenes.map { Double(max(30, $0.durationFrames)) }
        let weightSum = weights.reduce(0, +)
        var ideals: [Double] = []
        var acc = 0.0
        for i in 0..<(scenes.count - 1) {
            acc += weights[i] / weightSum * totalSec
            ideals.append(acc)
        }
        let cuts = BalancedCuts.cuts(
            ideals: ideals,
            candidates: pauseTimestampsSec,
            totalSec: totalSec,
            minSceneSec: minSceneSec)
        let boundaries = [0.0] + cuts + [totalSec]
        var out = scenes
        for i in out.indices {
            let start = boundaries[i]
            let end = boundaries[i + 1]
            let overlapSec = (i < out.count - 1 && out[i + 1].transitionIn.type != .none)
                ? Double(out[i + 1].transitionIn.durationFrames) / Double(fps) : 0
            out[i].durationFrames = max(30, Int(round((end - start + overlapSec) * Double(fps))))
        }
        return out
    }
}

/// Places SFX over the voiceover: Whoosh (one-third volume) on scene
/// changes, Tick on counter/metric scenes, Sting on the final end-card scene.
public enum SfxPlanner {
    public static func plan(scenes: [SceneClip], fps: Int, enabled: Bool) -> [SfxCue] {
        guard enabled, scenes.count > 1, fps > 0 else {
            // A single scene still gets the end-card sting when enabled.
            if enabled, scenes.count == 1 {
                return [SfxCue(type: .sting, startFrame: 0)]
            }
            return []
        }
        var cues: [SfxCue] = []
        var cursor = 0
        for i in scenes.indices {
            if i > 0 {
                // Whoosh leads the cut by ~0.1s so it lands with the transition.
                cues.append(SfxCue(type: .whoosh, startFrame: max(0, cursor - fps / 10)))
            }
            if isCounterScene(scenes[i]) {
                for step in 0..<5 {
                    cues.append(SfxCue(type: .tick, startFrame: cursor + step * fps / 2))
                }
            }
            if i == scenes.count - 1 {
                cues.append(SfxCue(type: .sting, startFrame: cursor))
            }
            cursor += scenes[i].durationFrames
            if i + 1 < scenes.count, scenes[i + 1].transitionIn.type != .none {
                cursor -= scenes[i + 1].transitionIn.durationFrames
            }
        }
        return cues.sorted { $0.startFrame < $1.startFrame }
    }

    static func isCounterScene(_ scene: SceneClip) -> Bool {
        let haystack = (scene.title + " " + scene.params.keys.joined(separator: " ")).lowercased()
        return ["counter", "count", "metric", "stat", "number", "ranking", "score"]
            .contains { haystack.contains($0) }
    }
}

/// Splits a user-provided (or edited) script into timed beats. Paragraphs are
/// beats; a single block is split into sentences. Beat lengths are
/// proportional to word count, scaled to the target duration. Editing the
/// clean script and re-running this regenerates the timestamped version.
public enum ScriptBeats {
    public static func beats(fromCleanScript text: String) -> [String] {
        let paragraphs = text
            .components(separatedBy: "\n\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && !$0.hasPrefix("#") }
        if paragraphs.count > 1 { return paragraphs }
        let single = paragraphs.first ?? ""
        // Sentence split that keeps Bengali danda and Latin terminators.
        var sentences: [String] = []
        var current = ""
        for ch in single {
            current.append(ch)
            if ch == "।" || ch == "." || ch == "!" || ch == "?" {
                let trimmed = current.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty { sentences.append(trimmed) }
                current = ""
            }
        }
        let tail = current.trimmingCharacters(in: .whitespacesAndNewlines)
        if !tail.isEmpty { sentences.append(tail) }
        return sentences.isEmpty ? (single.isEmpty ? [] : [single]) : sentences
    }

    public static func timedScript(
        projectName: String,
        beats: [String],
        targetDurationSeconds: Int,
        duration: DurationSpec? = nil
    ) -> String {
        let total = max(5, targetDurationSeconds)
        let weights = beats.map { max(1, $0.split(whereSeparator: { $0.isWhitespace }).count) }
        let weightSum = max(1, weights.reduce(0, +))
        var lines = [
            "# Voiceover Script (With Timestamps) — \(projectName)",
            "# Duration: \(duration?.displayLabel ?? "\(total)s")",
            "# Timestamps are a planning guide only — cover every topic/animation; final length follows the audio.",
            ""
        ]
        var cursor = 0.0
        for (i, beat) in beats.enumerated() {
            let dur = i == beats.count - 1
                ? Double(total) - cursor
                : Double(total) * Double(weights[i]) / Double(weightSum)
            let end = min(Double(total), cursor + max(1, dur))
            lines.append("[\(timestamp(cursor)) - \(timestamp(end))]")
            lines.append(beat)
            lines.append("")
            cursor = end
        }
        return lines.joined(separator: "\n")
    }

    static func timestamp(_ sec: Double) -> String {
        let whole = Int(sec.rounded())
        return String(format: "%02d:%02d", whole / 60, whole % 60)
    }
}
