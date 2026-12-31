import Foundation
import AVFoundation

// MARK: - Word + sentence alignment (v2.1.0, Md Real 2026-12-24)
//
// BOTH levels, always: every sentence carries start/end AND the word-by-word
// times inside it. Scenes are bound to SENTENCES (a scene never starts or
// ends mid-sentence, so sentences can never scatter across scenes); word
// times exist for inner animation (kinetic text, counters) inside a scene.
//
// The script is the truth. Whisper only supplies timings: its transcript is
// force-aligned onto the user's actual script sentences, so a misheard word
// keeps the script's word and still lands in the right sentence.

public struct AlignedWord: Codable, Equatable, Sendable {
    public var word: String
    public var start: Double
    public var end: Double
    public init(word: String, start: Double, end: Double) {
        self.word = word
        self.start = start
        self.end = end
    }
}

public struct AlignedSentence: Codable, Equatable, Sendable {
    public var text: String
    public var start: Double
    public var end: Double
    public var words: [AlignedWord]
    public init(text: String, start: Double, end: Double, words: [AlignedWord]) {
        self.text = text
        self.start = start
        self.end = end
        self.words = words
    }
}

/// Written to `<project>/alignment.json` (copy in `audio/alignment.json`).
/// The code editor reads this when told "video create করো": sentence times
/// place scenes, word times drive animation inside each scene.
public struct VoiceAlignment: Codable, Equatable, Sendable {
    public var version: Int
    public var audioFile: String
    public var model: String
    public var durationSeconds: Double
    public var generatedAt: String
    public var sentences: [AlignedSentence]
    /// Fraction of script words Whisper actually matched (0...1, v2.5.0).
    /// Nil in alignment files written before v2.5.0. Low quality usually
    /// means the clean script differs from what was spoken (e.g. words
    /// edited inside ElevenLabs) — paste the final script and re-align.
    public var matchQuality: Double?
    public init(audioFile: String, model: String, durationSeconds: Double,
                sentences: [AlignedSentence], generatedAt: Date = Date(),
                matchQuality: Double? = nil) {
        self.version = 1
        self.audioFile = audioFile
        self.model = model
        self.durationSeconds = durationSeconds
        self.generatedAt = ISO8601DateFormatter().string(from: generatedAt)
        self.sentences = sentences
        self.matchQuality = matchQuality
    }

    /// Status warning when many script words went unmatched, else nil.
    public var matchQualityWarning: String? {
        guard let matchQuality, matchQuality < 0.75 else { return nil }
        return "Alignment match is low (\(Int((matchQuality * 100).rounded()))% of script words matched) — the final spoken script may differ from the clean script. Paste the final ElevenLabs text (Script > Paste final ElevenLabs text) and re-sync."
    }
}

/// Sentences-only view of a VoiceAlignment (v2.2.0 token economy):
/// written to `alignment-summary.json` and returned by default from the
/// `get_alignment` MCP tool, so agents do not load every word timing into
/// context. Word times stay in alignment.json, fetched per sentence.
public struct AlignmentSummary: Codable, Equatable, Sendable {
    public struct Sentence: Codable, Equatable, Sendable {
        public var index: Int
        public var text: String
        public var start: Double
        public var end: Double
        public var wordCount: Int
    }
    public var version: Int
    public var audioFile: String
    public var durationSeconds: Double
    public var sentenceCount: Int
    public var matchQuality: Double?
    public var sentences: [Sentence]
    public init(alignment: VoiceAlignment) {
        self.version = alignment.version
        self.audioFile = alignment.audioFile
        self.durationSeconds = alignment.durationSeconds
        self.sentenceCount = alignment.sentences.count
        self.matchQuality = alignment.matchQuality
        self.sentences = alignment.sentences.enumerated().map { i, s in
            Sentence(index: i, text: s.text, start: s.start, end: s.end, wordCount: s.words.count)
        }
    }
    /// One compact line per sentence: `[i] start-end text`
    public var compactText: String {
        sentences.map { "[\($0.index)] \(String(format: "%.2f", $0.start))-\(String(format: "%.2f", $0.end)) \($0.text)" }
            .joined(separator: "\n")
    }
}

public extension VoiceAlignment {
    var summary: AlignmentSummary { AlignmentSummary(alignment: self) }
    /// Word timings for ONE sentence, compact: `word@start-end` per line.
    func compactWordsText(sentenceIndex: Int) -> String? {
        guard sentences.indices.contains(sentenceIndex) else { return nil }
        let s = sentences[sentenceIndex]
        let header = "[\(sentenceIndex)] \(String(format: "%.2f", s.start))-\(String(format: "%.2f", s.end)) \(s.text)"
        let words = s.words.map { "\($0.word)@\(String(format: "%.2f", $0.start))-\(String(format: "%.2f", $0.end))" }
            .joined(separator: " ")
        return header + "\n" + words
    }
}

/// One word as heard by Whisper, before script force-alignment.
public struct WhisperWord: Equatable, Sendable {
    public var text: String
    public var start: Double
    public var end: Double
    public init(text: String, start: Double, end: Double) {
        self.text = text
        self.start = start
        self.end = end
    }
}

public enum ScriptSentences {
    /// Splits the clean script into sentences. Paragraph breaks and
    /// . ! ? । all end a sentence; headings (#) and [expression] tags are
    /// not spoken, so they never become sentences.
    public static func split(_ cleanScript: String) -> [String] {
        var sentences: [String] = []
        for rawLine in cleanScript.components(separatedBy: .newlines) {
            var line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") { continue }
            // Strip ElevenLabs-style [tags] if an expression script slips in.
            while let open = line.firstIndex(of: "["),
                  let close = line[open...].firstIndex(of: "]") {
                line.removeSubrange(open...close)
            }
            var current = ""
            for ch in line {
                current.append(ch)
                if ch == "." || ch == "!" || ch == "?" || ch == "।" {
                    let s = current.trimmingCharacters(in: .whitespaces)
                    if !s.isEmpty { sentences.append(s) }
                    current = ""
                }
            }
            let tail = current.trimmingCharacters(in: .whitespaces)
            if !tail.isEmpty { sentences.append(tail) }
        }
        return sentences
    }

    public static func words(of sentence: String) -> [String] {
        sentence.split(whereSeparator: { $0.isWhitespace }).map(String.init)
    }

    /// Comparison form: lowercase, letters/digits only.
    public static func normalized(_ word: String) -> String {
        String(word.lowercased().unicodeScalars.filter {
            CharacterSet.alphanumerics.contains($0)
        })
    }
}

/// Stale-alignment detection (v2.5.2): the script can change AFTER audio
/// sync (a coding agent rewrites it in the project folder), leaving
/// alignment.json bound to the old sentences while the app still says
/// "Audio synced". Compare with the SAME sentence splitter alignment
/// uses, so counts always agree with what a re-align would produce.
public enum AlignmentStaleness {
    /// Human note when alignment no longer matches the clean script,
    /// else nil (no alignment yet, empty script, or still matching).
    public static func note(cleanScript: String,
                            alignment: VoiceAlignment?) -> String? {
        guard let alignment else { return nil }
        let scriptSentences = ScriptSentences.split(cleanScript)
        guard !scriptSentences.isEmpty else { return nil }
        if scriptSentences.count != alignment.sentences.count {
            return "Alignment is stale — script has \(scriptSentences.count) sentences, alignment has \(alignment.sentences.count). Re-align to bind scenes/storyboard to real times."
        }
        // Same count but different words (script rewritten sentence for
        // sentence): still stale — timings belong to the old words.
        let scriptWords = scriptSentences.flatMap { ScriptSentences.words(of: $0) }
            .map(ScriptSentences.normalized).filter { !$0.isEmpty }
        let alignedWords = alignment.sentences.map(\.text)
            .flatMap { ScriptSentences.words(of: $0) }
            .map(ScriptSentences.normalized).filter { !$0.isEmpty }
        if scriptWords != alignedWords {
            return "Alignment is stale — script words changed since alignment (\(scriptSentences.count) sentences). Re-align to bind scenes/storyboard to real times."
        }
        return nil
    }
}

public enum ForcedAlignment {
    /// Force-aligns Whisper word timings onto the script sentences.
    /// Token-level sequence alignment (edit distance): exact word = free,
    /// near word (misheard) = cheap substitution, extra/missing = indel.
    /// Unmatched script words interpolate between matched neighbours, so
    /// every script word and every sentence always gets a sane time.
    public static func align(
        scriptSentences: [String],
        whisperWords: [WhisperWord],
        audioDurationSec: Double
    ) -> [AlignedSentence] {
        alignWithQuality(scriptSentences: scriptSentences,
                         whisperWords: whisperWords,
                         audioDurationSec: audioDurationSec).sentences
    }

    /// As align(), plus match quality: fraction of script words mapped to
    /// a heard word that is the same word (exact, prefix, or edit
    /// distance <= 2 — a mishearing still counts, a different word does
    /// not). Low quality = script probably differs from the audio.
    public static func alignWithQuality(
        scriptSentences: [String],
        whisperWords: [WhisperWord],
        audioDurationSec: Double
    ) -> (sentences: [AlignedSentence], matchQuality: Double) {
        let sentenceWords = scriptSentences.map { ScriptSentences.words(of: $0) }
        let flat: [(sentence: Int, word: String, norm: String)] = sentenceWords.enumerated().flatMap { si, ws in
            ws.map { (sentence: si, word: $0, norm: ScriptSentences.normalized($0)) }
        }
        guard !flat.isEmpty else { return ([], 0) }
        let heard = whisperWords.filter { !ScriptSentences.normalized($0.text).isEmpty }
        let duration = max(audioDurationSec, heard.last?.end ?? 0, 0.1)

        var times: [(start: Double, end: Double)?] = Array(repeating: nil, count: flat.count)
        var matchedWords = 0
        if !heard.isEmpty {
            let heardNorms = heard.map { ScriptSentences.normalized($0.text) }
            let mapping = sequenceMap(script: flat.map(\.norm), heard: heardNorms)
            for (scriptIdx, heardIdx) in mapping {
                times[scriptIdx] = (heard[heardIdx].start, max(heard[heardIdx].end, heard[heardIdx].start + 0.05))
                let a = flat[scriptIdx].norm, b = heardNorms[heardIdx]
                if a == b || a.hasPrefix(b) || b.hasPrefix(a) || editDistance(a, b) <= 2 {
                    matchedWords += 1
                }
            }
        }
        let matchQuality = flat.isEmpty ? 0 : Double(matchedWords) / Double(flat.count)
        // Interpolate unmatched words between matched neighbours.
        let matched = times.indices.filter { times[$0] != nil }
        if matched.isEmpty {
            // No usable transcript: spread words evenly over the audio.
            let step = duration / Double(flat.count)
            for i in flat.indices { times[i] = (Double(i) * step, Double(i + 1) * step) }
        } else {
            for i in flat.indices where times[i] == nil {
                let prev = matched.last { $0 < i }
                let next = matched.first { $0 > i }
                switch (prev, next) {
                case let (p?, n?):
                    let spanStart = times[p]!.end
                    let spanEnd = max(spanStart, times[n]!.start)
                    let slots = Double(n - p)
                    let offset = Double(i - p)
                    times[i] = (spanStart + (spanEnd - spanStart) * (offset - 1) / slots,
                                spanStart + (spanEnd - spanStart) * offset / slots)
                case let (p?, nil):
                    let start = times[p]!.end + Double(i - p - 1) * 0.25
                    times[i] = (start, start + 0.25)
                case let (nil, n?):
                    let end = max(0.05, times[n]!.start - Double(n - i - 1) * 0.25)
                    times[i] = (max(0, end - 0.25), end)
                case (nil, nil):
                    times[i] = (0, 0.25)
                }
            }
        }
        // Monotonic, clamped to the audio.
        var cursor = 0.0
        for i in flat.indices {
            var t = times[i]!
            t.start = min(max(t.start, cursor), duration)
            t.end = min(max(t.end, t.start + 0.03), duration)
            times[i] = t
            cursor = t.start
        }
        var out: [AlignedSentence] = []
        var idx = 0
        for (si, sentence) in scriptSentences.enumerated() {
            let count = sentenceWords[si].count
            let words = (0..<count).map { k in
                AlignedWord(word: flat[idx + k].word,
                            start: rounded(times[idx + k]!.start),
                            end: rounded(times[idx + k]!.end))
            }
            idx += count
            guard let first = words.first, let last = words.last else { continue }
            out.append(AlignedSentence(text: sentence, start: first.start,
                                       end: max(last.end, first.start + 0.05), words: words))
        }
        return (out, matchQuality)
    }

    static func rounded(_ v: Double) -> Double { (v * 1000).rounded() / 1000 }

    /// Edit-distance alignment; returns scriptIndex -> heardIndex pairs.
    static func sequenceMap(script: [String], heard: [String]) -> [Int: Int] {
        let n = script.count, m = heard.count
        guard n > 0, m > 0 else { return [:] }
        func subCost(_ a: String, _ b: String) -> Double {
            if a == b { return 0 }
            if a.hasPrefix(b) || b.hasPrefix(a) { return 0.3 }
            return editDistance(a, b) <= 2 ? 0.5 : 1.0
        }
        var dp = Array(repeating: Array(repeating: 0.0, count: m + 1), count: n + 1)
        for i in 0...n { dp[i][0] = Double(i) }
        for j in 0...m { dp[0][j] = Double(j) }
        for i in 1...n {
            for j in 1...m {
                dp[i][j] = min(
                    dp[i - 1][j - 1] + subCost(script[i - 1], heard[j - 1]),
                    dp[i - 1][j] + 1,   // script word not heard
                    dp[i][j - 1] + 1    // extra heard word
                )
            }
        }
        var map: [Int: Int] = [:]
        var i = n, j = m
        while i > 0 || j > 0 {
            if i > 0, j > 0,
               abs(dp[i][j] - (dp[i - 1][j - 1] + subCost(script[i - 1], heard[j - 1]))) < 1e-9 {
                map[i - 1] = j - 1
                i -= 1; j -= 1
            } else if i > 0, abs(dp[i][j] - (dp[i - 1][j] + 1)) < 1e-9 {
                i -= 1
            } else if j > 0 {
                j -= 1
            } else {
                break
            }
        }
        return map
    }

    static func editDistance(_ a: String, _ b: String) -> Int {
        let x = Array(a), y = Array(b)
        if abs(x.count - y.count) > 2 { return 3 }
        var prev = Array(0...y.count)
        for i in 1...max(1, x.count) {
            if x.isEmpty { break }
            var cur = [i] + Array(repeating: 0, count: y.count)
            for j in 1...max(1, y.count) {
                if y.isEmpty { break }
                cur[j] = min(prev[j] + 1, cur[j - 1] + 1,
                             prev[j - 1] + (x[i - 1] == y[j - 1] ? 0 : 1))
            }
            prev = cur
        }
        return prev[y.count]
    }
}

/// Scene retiming bound to sentences: cuts only ever land on sentence
/// starts. Fewer scenes than sentences -> whole sentences group into one
/// scene. More scenes than sentences -> the longest sentence-interval is
/// split at a word start (still inside one sentence, never across).
public enum SentenceSceneRetiming {
    public static func retime(
        scenes: [SceneClip],
        alignment: VoiceAlignment,
        fps: Int,
        tailSec: Double = 0.4
    ) -> [SceneClip] {
        let sentences = alignment.sentences
        guard !scenes.isEmpty, !sentences.isEmpty, fps > 0 else { return scenes }
        let total = alignment.durationSeconds + tailSec
        var cuts: [Double] = []
        if scenes.count <= sentences.count {
            // Group whole sentences, balancing scene durations: each cut
            // is the sentence start nearest its ideal boundary, keeping at
            // least one whole sentence for every later scene.
            var searchFrom = 1
            for sceneIdx in 1..<scenes.count {
                let ideal = total * Double(sceneIdx) / Double(scenes.count)
                let latestIdx = sentences.count - (scenes.count - sceneIdx)
                guard searchFrom <= latestIdx else { break }
                var best = searchFrom
                for i in searchFrom...latestIdx
                where abs(sentences[i].start - ideal) < abs(sentences[best].start - ideal) {
                    best = i
                }
                cuts.append(sentences[best].start)
                searchFrom = best + 1
            }
        } else {
            cuts = sentences.dropFirst().map(\.start)
            let wordStarts = sentences.flatMap { $0.words.map(\.start) }.sorted()
            while cuts.count < scenes.count - 1 {
                let bounds = [0.0] + cuts.sorted() + [total]
                var bestIdx = 0
                var bestLen = 0.0
                for i in 0..<(bounds.count - 1) where bounds[i + 1] - bounds[i] > bestLen {
                    bestLen = bounds[i + 1] - bounds[i]
                    bestIdx = i
                }
                let lo = bounds[bestIdx], hi = bounds[bestIdx + 1]
                let mid = (lo + hi) / 2
                let split = wordStarts.filter { $0 > lo + 0.3 && $0 < hi - 0.3 }
                    .min { abs($0 - mid) < abs($1 - mid) } ?? mid
                cuts.append(split)
            }
            cuts.sort()
        }
        // Sanity guard (v2.4.0): sentence starts can cluster late when
        // early script words fail to match (first sentence start of
        // sentence 2 at 40s of 60s), which would make scene 1 huge and
        // squeeze the rest — the same failure pause-sync had. When the
        // sentence-bound cuts are unbalanced, fall back to balanced
        // ideals snapped to the nearest sentence/word start.
        if BalancedCuts.isUnbalanced(cuts: cuts, totalSec: total) {
            let ideals = (1..<scenes.count).map {
                total * Double($0) / Double(scenes.count)
            }
            let candidates = sentences.map(\.start)
                + sentences.flatMap { $0.words.map(\.start) }
            cuts = BalancedCuts.cuts(ideals: ideals, candidates: candidates,
                                     totalSec: total)
        }
        let boundaries = [0.0] + cuts + [total]
        var out = scenes
        for i in out.indices {
            let overlapSec = (i < out.count - 1 && out[i + 1].transitionIn.type != .none)
                ? Double(out[i + 1].transitionIn.durationFrames) / Double(fps) : 0
            out[i].durationFrames = max(30, Int(round(
                (boundaries[i + 1] - boundaries[i] + overlapSec) * Double(fps))))
        }
        return out
    }
}

// MARK: - Whisper engine (model + CLI live inside the app's support folder)

public enum WhisperProgress: Equatable, Sendable {
    case idle
    case downloadingModel(fraction: Double)
    case installingCLI
    case transcribing
    case done(sentences: Int)
    case failed(String)
    public var isActive: Bool {
        switch self {
        case .downloadingModel, .installingCLI, .transcribing: return true
        default: return false
        }
    }
    public var label: String {
        switch self {
        case .idle: return ""
        case .downloadingModel(let f):
            return "Downloading Whisper model (one time, ~460 MB) — \(Int(f * 100))%"
        case .installingCLI: return "Setting up Whisper inside the app (one time)…"
        case .transcribing: return "Aligning voice to script (word + sentence)…"
        case .done(let n): return "Voice aligned: \(n) sentences with word timings (alignment.json)"
        case .failed(let m): return m
        }
    }
}

public enum WhisperError: LocalizedError {
    case cliUnavailable(String)
    case modelDownloadFailed(String)
    case transcriptionFailed(String)
    case cancelled
    public var errorDescription: String? {
        switch self {
        case .cliUnavailable(let m), .modelDownloadFailed(let m), .transcriptionFailed(let m):
            return m
        case .cancelled: return "Alignment cancelled"
        }
    }
}

/// Runs whisper.cpp entirely from the app's own support folder: the small
/// model (~460 MB) downloads itself on first audio, then everything is
/// offline. The CLI is found in the support folder or Homebrew; if Homebrew
/// exists but whisper-cpp does not, the app installs it itself — the user
/// never installs anything manually. Any failure throws and the caller
/// falls back to pause-based sync with a clear status.
public final class WhisperEngine: @unchecked Sendable {
    public static let modelFileName = "ggml-small.bin"
    public static let modelURL = URL(string:
        "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-small.bin")!

    private let lock = NSLock()
    private var downloadTask: URLSessionDownloadTask?
    private var runningProcess: Process?
    private var cancelled = false

    public init() {}

    public static var supportDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("RemotionStudio/whisper", isDirectory: true)
    }
    public var modelPath: URL { Self.supportDirectory.appendingPathComponent(Self.modelFileName) }

    public func cancel() {
        lock.lock()
        cancelled = true
        let task = downloadTask
        let process = runningProcess
        lock.unlock()
        task?.cancel()
        process?.terminate()
    }

    private var isCancelled: Bool {
        lock.lock(); defer { lock.unlock() }
        return cancelled
    }

    /// Full pipeline: ensure model + CLI, transcribe, force-align to script.
    public func align(
        audioURL: URL,
        cleanScript: String,
        language: String = "auto",
        progress: @escaping @Sendable (WhisperProgress) -> Void
    ) async throws -> VoiceAlignment {
        lock.lock(); cancelled = false; lock.unlock()
        let sentences = ScriptSentences.split(cleanScript)
        guard !sentences.isEmpty else {
            throw WhisperError.transcriptionFailed("No script sentences to align — write the script first.")
        }
        try FileManager.default.createDirectory(
            at: Self.supportDirectory, withIntermediateDirectories: true)
        let cli = try await ensureCLI(progress: progress)
        try await ensureModel(progress: progress)
        if isCancelled { throw WhisperError.cancelled }
        progress(.transcribing)
        let wav = try Self.convertToWhisperWAV(audioURL)
        defer { try? FileManager.default.removeItem(at: wav) }
        let words = try await transcribe(cli: cli, wav: wav, language: language)
        if isCancelled { throw WhisperError.cancelled }
        let analysis = try AudioAnalyzer().analyze(url: audioURL)
        let result = ForcedAlignment.alignWithQuality(
            scriptSentences: sentences, whisperWords: words,
            audioDurationSec: analysis.durationSeconds)
        guard !result.sentences.isEmpty else {
            throw WhisperError.transcriptionFailed("Whisper produced no alignment for this audio.")
        }
        return VoiceAlignment(audioFile: audioURL.lastPathComponent,
                              model: "whisper-small (ggml)",
                              durationSeconds: analysis.durationSeconds,
                              sentences: result.sentences,
                              matchQuality: result.matchQuality)
    }

    // MARK: Model download (progress + cancel, cached after first time)

    private func ensureModel(progress: @escaping @Sendable (WhisperProgress) -> Void) async throws {
        let size = (try? FileManager.default.attributesOfItem(atPath: modelPath.path)[.size] as? Int) ?? 0
        if size > 400_000_000 { return }  // ggml-small.bin is ~488 MB
        progress(.downloadingModel(fraction: 0))
        let delegate = DownloadProgressDelegate { fraction in
            progress(.downloadingModel(fraction: fraction))
        }
        let session = URLSession(configuration: .default, delegate: delegate, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        let tempURL: URL
        do {
            tempURL = try await withCheckedThrowingContinuation { continuation in
                delegate.continuation = continuation
                let task = session.downloadTask(with: Self.modelURL)
                lock.lock(); downloadTask = task; lock.unlock()
                task.resume()
            }
        } catch {
            if isCancelled { throw WhisperError.cancelled }
            throw WhisperError.modelDownloadFailed(
                "Whisper model download failed (\(error.localizedDescription)). Scenes used pause sync instead; alignment will retry on the next audio.")
        }
        lock.lock(); downloadTask = nil; lock.unlock()
        let downloaded = (try? FileManager.default.attributesOfItem(atPath: tempURL.path)[.size] as? Int) ?? 0
        guard downloaded > 400_000_000 else {
            try? FileManager.default.removeItem(at: tempURL)
            throw WhisperError.modelDownloadFailed(
                "Whisper model download was incomplete. Scenes used pause sync instead; alignment will retry on the next audio.")
        }
        try? FileManager.default.removeItem(at: modelPath)
        try FileManager.default.moveItem(at: tempURL, to: modelPath)
    }

    // MARK: CLI discovery / one-time auto-install

    private func ensureCLI(progress: @escaping @Sendable (WhisperProgress) -> Void) async throws -> URL {
        let candidates = [
            Self.supportDirectory.appendingPathComponent("whisper-cli"),
            URL(fileURLWithPath: "/opt/homebrew/bin/whisper-cli"),
            URL(fileURLWithPath: "/usr/local/bin/whisper-cli"),
            URL(fileURLWithPath: "/opt/homebrew/bin/whisper-cpp"),
            URL(fileURLWithPath: "/usr/local/bin/whisper-cpp"),
        ]
        if let found = candidates.first(where: {
            FileManager.default.isExecutableFile(atPath: $0.path)
        }) { return found }

        // No CLI yet: install it ourselves via Homebrew if present.
        let brewPaths = ["/opt/homebrew/bin/brew", "/usr/local/bin/brew"]
        guard let brew = brewPaths.first(where: {
            FileManager.default.isExecutableFile(atPath: $0)
        }) else {
            throw WhisperError.cliUnavailable(
                "Whisper engine not available on this Mac yet (no Homebrew). Scenes used pause sync instead.")
        }
        progress(.installingCLI)
        let result = try await runProcess(
            executable: URL(fileURLWithPath: brew),
            arguments: ["install", "whisper-cpp"],
            environment: ["HOMEBREW_NO_AUTO_UPDATE": "1", "HOMEBREW_NO_INSTALL_CLEANUP": "1"])
        if isCancelled { throw WhisperError.cancelled }
        if let found = candidates.first(where: {
            FileManager.default.isExecutableFile(atPath: $0.path)
        }) { return found }
        throw WhisperError.cliUnavailable(
            "Whisper setup failed (\(result.tail)). Scenes used pause sync instead.")
    }

    // MARK: Transcription

    private func transcribe(cli: URL, wav: URL, language: String) async throws -> [WhisperWord] {
        let outBase = Self.supportDirectory.appendingPathComponent(
            "transcript-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: outBase.appendingPathExtension("json")) }
        var args = ["-m", modelPath.path, "-f", wav.path,
                    "-ojf", "-of", outBase.path, "-np", "-t", "8"]
        if language != "auto", !language.isEmpty { args += ["-l", language] }
        let result = try await runProcess(executable: cli, arguments: args)
        if isCancelled { throw WhisperError.cancelled }
        let jsonURL = outBase.appendingPathExtension("json")
        guard result.status == 0, let data = try? Data(contentsOf: jsonURL) else {
            throw WhisperError.transcriptionFailed(
                "Whisper transcription failed (\(result.tail)). Scenes used pause sync instead.")
        }
        return Self.parseWhisperJSON(data)
    }

    /// Parses whisper.cpp `-ojf` full JSON: transcription[].tokens[] with
    /// text + offsets{from,to} in milliseconds. Special tokens ([_BEG_]
    /// etc.) and blank tokens are dropped; sub-word pieces (no leading
    /// space) merge into the previous word.
    public static func parseWhisperJSON(_ data: Data) -> [WhisperWord] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let segments = root["transcription"] as? [[String: Any]] else { return [] }
        var words: [WhisperWord] = []
        for segment in segments {
            let tokens = segment["tokens"] as? [[String: Any]] ?? []
            if tokens.isEmpty {
                // Fallback: segment-level timing, split text evenly.
                if let text = segment["text"] as? String,
                   let offsets = segment["offsets"] as? [String: Any],
                   let from = (offsets["from"] as? NSNumber)?.doubleValue,
                   let to = (offsets["to"] as? NSNumber)?.doubleValue {
                    let parts = text.split(whereSeparator: { $0.isWhitespace }).map(String.init)
                    if !parts.isEmpty {
                        let step = max(0.05, (to - from) / 1000 / Double(parts.count))
                        for (i, part) in parts.enumerated() {
                            words.append(WhisperWord(
                                text: part,
                                start: from / 1000 + Double(i) * step,
                                end: from / 1000 + Double(i + 1) * step))
                        }
                    }
                }
                continue
            }
            for token in tokens {
                guard let text = token["text"] as? String,
                      let offsets = token["offsets"] as? [String: Any],
                      let from = (offsets["from"] as? NSNumber)?.doubleValue,
                      let to = (offsets["to"] as? NSNumber)?.doubleValue else { continue }
                let trimmed = text.trimmingCharacters(in: .whitespaces)
                if trimmed.isEmpty || trimmed.hasPrefix("[_") { continue }
                let startsWord = text.first?.isWhitespace == true || words.isEmpty
                if startsWord {
                    words.append(WhisperWord(text: trimmed, start: from / 1000,
                                             end: max(to / 1000, from / 1000 + 0.03)))
                } else {
                    words[words.count - 1].text += trimmed
                    words[words.count - 1].end = max(words[words.count - 1].end, to / 1000)
                }
            }
        }
        return words
    }

    /// whisper.cpp wants 16 kHz mono WAV; convert any mp3/wav/m4a with
    /// AVFoundation so the user can drop in whatever ElevenLabs gave them.
    static func convertToWhisperWAV(_ source: URL) throws -> URL {
        let inFile = try AVAudioFile(forReading: source)
        guard let format = AVAudioFormat(
            commonFormat: .pcmFormatInt16, sampleRate: 16000, channels: 1,
            interleaved: true),
            let converter = AVAudioConverter(from: inFile.processingFormat, to: format)
        else {
            throw WhisperError.transcriptionFailed("Could not prepare audio for Whisper.")
        }
        let outURL = supportDirectory.appendingPathComponent("align-\(UUID().uuidString).wav")
        let outFile = try AVAudioFile(forWriting: outURL, settings: format.settings,
                                      commonFormat: .pcmFormatInt16, interleaved: true)
        let capacity: AVAudioFrameCount = 16384
        var inputDone = false
        while !inputDone {
            guard let outBuffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity)
            else { break }
            var conversionError: NSError?
            let status = converter.convert(to: outBuffer, error: &conversionError) { _, outStatus in
                guard let inBuffer = AVAudioPCMBuffer(
                    pcmFormat: inFile.processingFormat, frameCapacity: capacity) else {
                    outStatus.pointee = .endOfStream
                    return nil
                }
                do {
                    try inFile.read(into: inBuffer)
                } catch {
                    outStatus.pointee = .endOfStream
                    return nil
                }
                if inBuffer.frameLength == 0 {
                    outStatus.pointee = .endOfStream
                    return nil
                }
                outStatus.pointee = .haveData
                return inBuffer
            }
            if outBuffer.frameLength > 0 { try outFile.write(from: outBuffer) }
            if status == .endOfStream || status == .error { inputDone = true }
            if let conversionError { throw conversionError }
        }
        return outURL
    }

    private struct ProcessResult { var status: Int32; var tail: String }

    private func runProcess(executable: URL, arguments: [String],
                            environment: [String: String] = [:]) async throws -> ProcessResult {
        try await withCheckedThrowingContinuation { continuation in
            let process = Process()
            process.executableURL = executable
            process.arguments = arguments
            var env = ProcessInfo.processInfo.environment
            for (k, v) in environment { env[k] = v }
            process.environment = env
            process.standardInput = FileHandle.nullDevice
            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError = pipe
            // Drain output continuously: brew install prints far more than
            // a pipe buffer holds, reading only at exit would deadlock.
            let outputBox = OutputBox()
            pipe.fileHandleForReading.readabilityHandler = { handle in
                let chunk = handle.availableData
                if !chunk.isEmpty { outputBox.append(chunk) }
            }
            // Handler BEFORE launch (v1.6.0 lesson): a fast-failing process
            // must never leave the caller hanging.
            process.terminationHandler = { [weak self] proc in
                self?.lock.lock(); self?.runningProcess = nil; self?.lock.unlock()
                pipe.fileHandleForReading.readabilityHandler = nil
                let text = String(data: outputBox.data, encoding: .utf8) ?? ""
                let tail = text.split(separator: "\n").suffix(3)
                    .joined(separator: " ").prefix(220)
                continuation.resume(returning: ProcessResult(
                    status: proc.terminationStatus, tail: String(tail)))
            }
            lock.lock(); runningProcess = process; lock.unlock()
            do {
                try process.run()
            } catch {
                lock.lock(); runningProcess = nil; lock.unlock()
                continuation.resume(throwing: error)
            }
        }
    }
}

private final class OutputBox: @unchecked Sendable {
    private let lock = NSLock()
    private var buffer = Data()
    func append(_ chunk: Data) {
        lock.lock(); buffer.append(chunk); lock.unlock()
    }
    var data: Data {
        lock.lock(); defer { lock.unlock() }
        return buffer
    }
}

private final class DownloadProgressDelegate: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    var continuation: CheckedContinuation<URL, Error>?
    private let onProgress: @Sendable (Double) -> Void
    init(onProgress: @escaping @Sendable (Double) -> Void) { self.onProgress = onProgress }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didWriteData bytesWritten: Int64, totalBytesWritten: Int64,
                    totalBytesExpectedToWrite: Int64) {
        guard totalBytesExpectedToWrite > 0 else { return }
        onProgress(Double(totalBytesWritten) / Double(totalBytesExpectedToWrite))
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didFinishDownloadingTo location: URL) {
        // Move out of the temp spot before the delegate returns.
        let dest = FileManager.default.temporaryDirectory
            .appendingPathComponent("ggml-small-\(UUID().uuidString).bin")
        do {
            try FileManager.default.moveItem(at: location, to: dest)
            continuation?.resume(returning: dest)
        } catch {
            continuation?.resume(throwing: error)
        }
        continuation = nil
    }

    func urlSession(_ session: URLSession, task: URLSessionTask,
                    didCompleteWithError error: Error?) {
        if let error {
            continuation?.resume(throwing: error)
            continuation = nil
        }
    }
}
