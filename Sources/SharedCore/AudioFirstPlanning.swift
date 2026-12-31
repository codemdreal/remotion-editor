import Foundation

/// Audio-first planning (v2.5.0, Md Real 2026-12-31): AUDIO IS THE TRUTH.
/// The expression voiceover is never cut or shortened to hit a target —
/// he asks for 90s ±30 and ElevenLabs often returns ~3 minutes. So scene
/// count and the visual storyboard are derived FROM the real audio,
/// approximately, never forced (no forced 30 scenes). Before audio, the
/// storyboard is a draft; after Whisper alignment it is bound to real
/// sentence times. The script-stage duration estimate is information
/// only — it never blocks, trims the script, or touches the audio.

// MARK: - Script-stage duration estimate

public struct ScriptDurationEstimate: Equatable, Sendable {
    public var wordCount: Int
    public var wordsPerMinute: Double
    public var estimatedSeconds: Double

    /// ~145 wpm is a normal English voiceover pace. Expression tags and
    /// dramatic pauses add time on top, so real audio usually runs longer.
    public static let defaultWordsPerMinute = 145.0

    public static func estimate(cleanScript: String,
                                wordsPerMinute: Double = defaultWordsPerMinute) -> ScriptDurationEstimate {
        // Strip [expression] tags / headings if an expression script slips
        // in — they are not spoken words.
        var spokenLines: [String] = []
        for rawLine in cleanScript.components(separatedBy: .newlines) {
            var line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") { continue }
            while let open = line.firstIndex(of: "["),
                  let close = line[open...].firstIndex(of: "]") {
                line.removeSubrange(open...close)
            }
            spokenLines.append(line)
        }
        let words = spokenLines.joined(separator: " ")
            .split(whereSeparator: { $0.isWhitespace })
            .filter { $0.contains(where: { $0.isLetter || $0.isNumber }) }
        let wpm = max(1, wordsPerMinute)
        return ScriptDurationEstimate(
            wordCount: words.count,
            wordsPerMinute: wpm,
            estimatedSeconds: Double(words.count) / wpm * 60)
    }

    /// "2m45s" / "90s" style label.
    public static func formatSeconds(_ seconds: Double) -> String {
        let total = Int(seconds.rounded())
        if total < 60 { return "\(total)s" }
        let m = total / 60, s = total % 60
        return s == 0 ? "\(m)m" : "\(m)m\(String(format: "%02d", s))s"
    }

    /// One-line UI/status label, e.g.
    /// "Script ~400 words ≈ 2m46s at normal pace; target 90s".
    /// Information only — the audio decides the final length.
    public func label(targetSeconds: Int?) -> String {
        var text = "Script ~\(wordCount) words ≈ \(Self.formatSeconds(estimatedSeconds)) at normal pace"
        if let targetSeconds, targetSeconds > 0 {
            text += "; target \(Self.formatSeconds(Double(targetSeconds)))"
        }
        text += ". Expression pauses add time; audio decides the final length."
        return text
    }
}

// MARK: - Scene count from audio

public enum SceneCountSuggestion {
    /// Default target length of one scene, seconds. User-adjustable
    /// (4/6/8s in the Inspector), persisted per project.
    public static let defaultTargetSceneSec = 6.0

    /// Approximate scene count for real audio: round(duration / target).
    /// 180s audio at 6s/scene -> ~30; 90s audio -> ~15. Approximate on
    /// purpose — grouping whole sentences moves it a little either way.
    public static func suggestedCount(audioDurationSec: Double,
                                      targetSceneSec: Double = defaultTargetSceneSec) -> Int {
        guard audioDurationSec > 0 else { return 1 }
        let target = min(max(targetSceneSec, 1), 60)
        return max(1, Int((audioDurationSec / target).rounded()))
    }

    /// True when existing scenes and the audio-derived suggestion are far
    /// enough apart to surface (never to silently delete agent scenes).
    public static func isVeryDifferent(existing: Int, suggested: Int) -> Bool {
        guard existing > 0, suggested > 0 else { return false }
        let diff = abs(existing - suggested)
        return diff >= max(3, Int((Double(suggested) * 0.4).rounded()))
    }

    /// Status/UI note after alignment, e.g.
    /// "Audio 3m00s suggests ~30 scenes at ~6s each (approximate); project
    /// has 15 — scenes were kept, adjust in the storyboard if you want."
    public static func note(audioDurationSec: Double, targetSceneSec: Double,
                            existingScenes: Int) -> String {
        let suggested = suggestedCount(audioDurationSec: audioDurationSec,
                                       targetSceneSec: targetSceneSec)
        let targetLabel = targetSceneSec == targetSceneSec.rounded()
            ? "\(Int(targetSceneSec))s" : String(format: "%.1fs", targetSceneSec)
        var text = "Audio \(ScriptDurationEstimate.formatSeconds(audioDurationSec)) suggests ~\(suggested) scenes at ~\(targetLabel) each (approximate, from the audio)"
        if existingScenes > 0 {
            text += "; project has \(existingScenes)"
            if isVeryDifferent(existing: existingScenes, suggested: suggested) {
                text += " — existing scenes were kept, not deleted; split/merge in the storyboard if you want the suggested count"
            }
        }
        return text + "."
    }

    /// Groups sentence indices into approximately `count` balanced groups
    /// (whole sentences only), weighted by sentence duration when known,
    /// else by word count. Returns 0-based inclusive ranges.
    public static func sentenceGroups(weights: [Double], count: Int) -> [(start: Int, end: Int)] {
        guard !weights.isEmpty else { return [] }
        let groups = max(1, min(count, weights.count))
        if groups == 1 { return [(0, weights.count - 1)] }
        let total = max(0.001, weights.reduce(0, +))
        let ideal = total / Double(groups)
        var out: [(start: Int, end: Int)] = []
        var start = 0
        var acc = 0.0
        for i in weights.indices {
            acc += max(0.001, weights[i])
            let groupsLeft = groups - out.count
            let sentencesLeft = weights.count - i - 1
            // Close the group once it reaches the ideal size, always
            // leaving at least one sentence for every later group.
            if out.count < groups - 1, acc >= ideal, sentencesLeft >= groupsLeft - 1 {
                out.append((start, i))
                start = i + 1
                acc = 0
            }
        }
        if start < weights.count { out.append((start, weights.count - 1)) }
        return out
    }
}

// MARK: - Visual script / storyboard

/// The fourth script file: `scripts/visual-script-storyboard.txt`.
/// Draft before audio (approximate scenes, TODO visuals for the agent to
/// fill in with the other three scripts); after Whisper alignment the app
/// binds each entry to real sentence start/end times in place, preserving
/// the agent's visual descriptions verbatim.
public enum Storyboard {
    public static let fileName = "visual-script-storyboard.txt"

    /// Draft storyboard from the clean script. Scene count is approximate:
    /// estimated script duration / target scene length, grouping whole
    /// sentences. The agent replaces every TODO with a real visual plan.
    public static func draft(projectName: String, cleanScript: String,
                             targetSceneSec: Double = SceneCountSuggestion.defaultTargetSceneSec) -> String {
        let sentences = ScriptSentences.split(cleanScript)
        let estimate = ScriptDurationEstimate.estimate(cleanScript: cleanScript)
        let suggested = SceneCountSuggestion.suggestedCount(
            audioDurationSec: estimate.estimatedSeconds, targetSceneSec: targetSceneSec)
        var lines = [
            "# Visual Script (Storyboard) — \(projectName)",
            "# Status: DRAFT — written before audio. Scene count is APPROXIMATE.",
            "# Audio is the truth: the voiceover is never cut or shortened to fit",
            "# a target. After audio sync + Whisper alignment, the app binds each",
            "# scene below to real sentence times (Status becomes FINAL) and the",
            "# suggested scene count is recomputed from the real audio duration.",
            "# \(estimate.label(targetSeconds: nil))",
            "# Suggested scenes: ~\(suggested) (approximate — add or merge scenes as the visuals need; never force an exact count)",
            "#",
            "# For every scene fill in: On screen / Big text / Animation / Asset /",
            "# Transition. Sentences are 1-based clean-script sentence numbers;",
            "# a scene covers whole sentences only, cuts only on sentence",
            "# boundaries. A scene longer than ~10s needs an added sub-visual so",
            "# the screen never sits still.",
            ""
        ]
        if sentences.isEmpty {
            lines += [
                "## Scene 1 — Sentences 1",
                "- Sentences: 1",
                "- Time: draft (bound to real audio after sync)",
                "- On screen: TODO — what the viewer sees",
                "- Big text: TODO — the large on-screen words (or none)",
                "- Animation: TODO — motion / reveal / camera move",
                "- Asset: none (or assets/<file> to use exactly)",
                "- Transition: cut",
                "- Voice: \"\"",
                ""
            ]
            return lines.joined(separator: "\n")
        }
        let weights = sentences.map { Double(max(1, ScriptSentences.words(of: $0).count)) }
        let groups = SceneCountSuggestion.sentenceGroups(weights: weights, count: suggested)
        for (i, group) in groups.enumerated() {
            lines += entryLines(index: i, group: group, sentences: sentences, timeLine: nil)
        }
        return lines.joined(separator: "\n")
    }

    /// Binds an existing storyboard to real alignment times. Entry bodies
    /// (the agent's visual descriptions) are preserved verbatim; only the
    /// header status and each entry's `- Time:` line are rewritten (a
    /// Time line is inserted after `- Sentences:` when missing). Entries
    /// whose sentence range is missing/invalid are kept and marked
    /// unbound. A storyboard with no parseable entries is regenerated as
    /// bound entries grouping sentences to the audio-derived count.
    public static func boundToAlignment(storyboard: String, alignment: VoiceAlignment,
                                        projectName: String,
                                        targetSceneSec: Double = SceneCountSuggestion.defaultTargetSceneSec) -> String {
        let sentences = alignment.sentences
        let suggested = SceneCountSuggestion.suggestedCount(
            audioDurationSec: alignment.durationSeconds, targetSceneSec: targetSceneSec)
        let header = [
            "# Visual Script (Storyboard) — \(projectName)",
            "# Status: FINAL — bound to real audio sentence times (Whisper alignment).",
            "# Audio is the truth: \(ScriptDurationEstimate.formatSeconds(alignment.durationSeconds)) of voiceover, never cut or shortened.",
            "# Suggested scenes: ~\(suggested) at ~\(Int(targetSceneSec.rounded()))s each (approximate, from the audio — add or merge as visuals need).",
            "# Build scenes from this storyboard + alignment: cuts only on sentence",
            "# boundaries; a scene longer than ~10s needs an added sub-visual so the",
            "# screen never sits still.",
            ""
        ]
        let entries = parseEntries(storyboard)
        guard !entries.isEmpty else {
            // Nothing usable to preserve: generate bound entries.
            var lines = header
            if sentences.isEmpty {
                lines.append("# No aligned sentences yet — sync audio first.")
                return lines.joined(separator: "\n") + "\n"
            }
            let weights = sentences.map { max(0.1, $0.end - $0.start) }
            let groups = SceneCountSuggestion.sentenceGroups(weights: weights, count: suggested)
            let texts = sentences.map(\.text)
            for (i, group) in groups.enumerated() {
                lines += entryLines(index: i, group: group, sentences: texts,
                                    timeLine: timeText(group: group, alignment: alignment))
            }
            return lines.joined(separator: "\n")
        }
        var lines = header
        for entry in entries {
            var body = entry.body
            let time = entry.sentenceRange.flatMap { range -> String? in
                guard range.lowerBound >= 1, range.upperBound <= sentences.count,
                      range.lowerBound <= range.upperBound else { return nil }
                return timeText(group: (range.lowerBound - 1, range.upperBound - 1),
                                alignment: alignment)
            } ?? "unbound — sentence range missing or outside the aligned script; fix the Sentences line"
            if let timeIdx = body.firstIndex(where: { $0.hasPrefix("- Time:") }) {
                body[timeIdx] = "- Time: \(time)"
            } else if let sentIdx = body.firstIndex(where: { $0.hasPrefix("- Sentences:") }) {
                body.insert("- Time: \(time)", at: sentIdx + 1)
            } else {
                body.insert("- Time: \(time)", at: min(1, body.count))
            }
            lines += body
            if lines.last?.isEmpty != true { lines.append("") }
        }
        return lines.joined(separator: "\n")
    }

    static func timeText(group: (start: Int, end: Int), alignment: VoiceAlignment) -> String {
        let first = alignment.sentences[group.start]
        let last = alignment.sentences[group.end]
        let dur = max(0, last.end - first.start)
        var text = String(format: "%.2fs-%.2fs (%.1fs)", first.start, last.end, dur)
        if dur > 10 {
            text += " — over ~10s: add a sub-visual so the screen never sits still"
        }
        return text
    }

    static func entryLines(index: Int, group: (start: Int, end: Int),
                           sentences: [String], timeLine: String?) -> [String] {
        let rangeLabel = group.start == group.end
            ? "\(group.start + 1)" : "\(group.start + 1)-\(group.end + 1)"
        let voice = sentences[group.start...group.end].joined(separator: " ")
        return [
            "## Scene \(index + 1) — Sentences \(rangeLabel)",
            "- Sentences: \(rangeLabel)",
            "- Time: \(timeLine ?? "draft (bound to real audio after sync)")",
            "- On screen: TODO — what the viewer sees",
            "- Big text: TODO — the large on-screen words (or none)",
            "- Animation: TODO — motion / reveal / camera move",
            "- Asset: none (or assets/<file> to use exactly)",
            "- Transition: \(index == 0 ? "none (opening)" : "cut")",
            "- Voice: \"\(voice)\"",
            ""
        ]
    }

    /// Splits a storyboard into `## Scene ...` entries, keeping each
    /// entry's lines verbatim. The 1-based sentence range comes from the
    /// `- Sentences:` line, falling back to the header.
    static func parseEntries(_ storyboard: String) -> [(body: [String], sentenceRange: ClosedRange<Int>?)] {
        var entries: [(body: [String], sentenceRange: ClosedRange<Int>?)] = []
        var current: [String]? = nil
        func flush() {
            guard var body = current else { return }
            while body.last?.trimmingCharacters(in: .whitespaces).isEmpty == true { body.removeLast() }
            if !body.isEmpty {
                entries.append((body, sentenceRange(in: body)))
            }
            current = nil
        }
        for line in storyboard.components(separatedBy: .newlines) {
            if line.hasPrefix("## Scene") {
                flush()
                current = [line]
            } else if current != nil {
                current?.append(line)
            }
        }
        flush()
        return entries
    }

    static func sentenceRange(in body: [String]) -> ClosedRange<Int>? {
        // Prefer the explicit "- Sentences: a-b" line; else the header.
        for line in body where line.hasPrefix("- Sentences:") {
            if let range = parseRange(String(line.dropFirst("- Sentences:".count))) {
                return range
            }
        }
        if let header = body.first, let marker = header.range(of: "Sentences ") {
            return parseRange(String(header[marker.upperBound...]))
        }
        return nil
    }

    static func parseRange(_ text: String) -> ClosedRange<Int>? {
        let numbers = text.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
        guard let first = numbers.first, first >= 1 else { return nil }
        let last = numbers.count > 1 ? numbers[1] : first
        guard last >= first else { return nil }
        return first...last
    }
}
