import Foundation

public struct GeneratedScripts: Sendable {
    public let withTimestamps: String
    public let cleanWithoutTimestamps: String
    /// Plain text + ElevenLabs [expression] tags, no timestamps.
    public let expressionForElevenLabs: String
}

public final class ScriptGenerator {
    public init() {}

    public func generate(
        projectName: String,
        brandName: String,
        websiteUrl: String,
        ctaText: String,
        topic: String,
        notes: String = "",
        targetDurationSeconds: Int,
        duration: DurationSpec? = nil,
        languages: [LanguageAllocation]
    ) -> GeneratedScripts {
        let activeLangs = languages.isEmpty
            ? [LanguageAllocation(code: "en", name: "English", nativeName: "English", ratioPercent: 100)]
            : languages

        let totalSec = max(10, targetDurationSeconds)
        let subject = topic.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "\(brandName) — \(projectName)"
            : topic.trimmingCharacters(in: .whitespacesAndNewlines)

        // 5 narrative beats proportioned to targetDurationSeconds
        let beatFractions: [(name: String, frac: Double)] = [
            ("Hook", 0.16),
            ("Problem", 0.22),
            ("Solution", 0.24),
            ("Benefits & Proof", 0.22),
            ("Call to Action", 0.16)
        ]

        // Distribute beats across selected languages proportionally by ratioPercent
        var beatLanguages: [LanguageAllocation] = []
        let totalRatio = max(1, activeLangs.reduce(0) { $0 + $1.ratioPercent })
        var cumulative = 0.0
        for (i, _) in beatFractions.enumerated() {
            let beatCenter = (Double(i) + 0.5) / Double(beatFractions.count)
            var chosen = activeLangs.last!
            cumulative = 0.0
            for lang in activeLangs {
                cumulative += Double(lang.ratioPercent) / Double(totalRatio)
                if beatCenter <= cumulative + 0.0001 {
                    chosen = lang
                    break
                }
            }
            beatLanguages.append(chosen)
        }

        var timedLines: [String] = []
        timedLines.append("# Voiceover Script (With Timestamps) — \(projectName)")
        timedLines.append("# Duration: \(duration?.displayLabel ?? "\(totalSec)s") | Brand: \(brandName) (\(websiteUrl))")
        timedLines.append("# Languages: \(activeLangs.map { "\($0.name) (\($0.ratioPercent)%)" }.joined(separator: ", "))")
        timedLines.append("# Topic: \(subject)")
        let trimmedNotes = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedNotes.isEmpty { timedLines.append("# Angle / Notes: \(trimmedNotes)") }
        if let duration { timedLines.append("# Length rule: \(duration.agentInstruction)") }
        timedLines.append("# Timestamps below are a planning guide only — cover every topic/animation; final length follows the audio.")
        timedLines.append("")

        var cleanLines: [String] = []
        var expressionLines: [String] = []
        var cursorSec = 0

        for (idx, beat) in beatFractions.enumerated() {
            let dur = idx == beatFractions.count - 1
                ? max(2, totalSec - cursorSec)
                : max(2, Int(round(Double(totalSec) * beat.frac)))
            let endSec = min(totalSec, cursorSec + dur)
            let lang = beatLanguages[idx]

            let line = beatLine(
                beatIndex: idx,
                langCode: lang.code,
                brandName: brandName,
                websiteUrl: websiteUrl,
                ctaText: ctaText,
                subject: subject
            )

            timedLines.append("[\(formatTimestamp(cursorSec)) - \(formatTimestamp(endSec))] (\(beat.name) • \(lang.name))")
            timedLines.append(line)
            timedLines.append("")

            cleanLines.append(line)
            let tag = ScriptExpression.beatTag(beatIndex: idx, line: line)
            expressionLines.append(idx == beatFractions.count - 1 ? "[pause] \(tag) \(line)" : "\(tag) \(line)")
            cursorSec = endSec
        }

        return GeneratedScripts(
            withTimestamps: timedLines.joined(separator: "\n"),
            cleanWithoutTimestamps: cleanLines.joined(separator: "\n\n") + "\n",
            expressionForElevenLabs: expressionLines.joined(separator: "\n\n") + "\n"
        )
    }

    private func formatTimestamp(_ sec: Int) -> String {
        let mm = sec / 60
        let ss = sec % 60
        return String(format: "%02d:%02d", mm, ss)
    }

    private func beatLine(
        beatIndex: Int,
        langCode: String,
        brandName: String,
        websiteUrl: String,
        ctaText: String,
        subject: String
    ) -> String {
        switch langCode {
        case "bn":
            switch beatIndex {
            case 0: return "আপনি কি এখনো \(subject) নিয়ে পুরোনো পদ্ধতিতে সময় নষ্ট করছেন?"
            case 1: return "ধীরগতি আর এলোমেলো কাজের কারণে প্রতিদিনই আপনার গুরুত্বপূর্ণ সুযোগ হাতছাড়া হচ্ছে।"
            case 2: return "এখনই পরিচিত হোন \(brandName)-এর সাথে — দ্রুত, স্মার্ট ও ঝামেলামুক্ত সমাধান।"
            case 3: return "একটি আধুনিক সিস্টেমেই পাবেন নিখুঁত গতি, স্বচ্ছ হিসাব এবং তিনগুণ ভালো ফলাফল।"
            default: return "আজই ভিজিট করুন \(websiteUrl) এবং এখনই \(ctaText)।"
            }
        case "hi":
            switch beatIndex {
            case 0: return "क्या आप अभी भी \(subject) के लिए पुराने तरीकों पर समय बर्बाद कर रहे हैं?"
            case 1: return "धीमी प्रक्रियाओं और बिखरे काम की वजह से हर दिन आपके कीमती अवसर छूट रहे हैं।"
            case 2: return "मिलिए \(brandName) से — तेज़, स्मार्ट और भरोसेमंद समाधान जो आपके लिए काम करता है।"
            case 3: return "एक ही जगह पर पाएं बेहतर गति, स्पष्ट परिणाम और लगातार बढ़ती ग्रोथ।"
            default: return "आज ही \(websiteUrl) पर जाएं और \(ctaText)।"
            }
        case "es":
            switch beatIndex {
            case 0: return "¿Sigues perdiendo tiempo con procesos lentos en \(subject)?"
            case 1: return "Cada minuto de retraso hace que tus mejores clientes elijan a la competencia."
            case 2: return "Descubre \(brandName): la solución inteligente diseñada para escalar sin fricción."
            case 3: return "Automatiza tu flujo, ahorra horas cada semana y multiplica tus resultados."
            default: return "Visita \(websiteUrl) hoy mismo y haz clic en \(ctaText)."
            }
        case "ar":
            switch beatIndex {
            case 0: return "هل ما زلت تضيع وقتك بالطرق التقليدية في \(subject)؟"
            case 1: return "كل تأخير يعني خسارة فرص حقيقية وعملاء مهمين لصالح المنافسين."
            case 2: return "تعرّف على \(brandName)، الحل الذكي والعملي المصمم لنتائج أسرع."
            case 3: return "نظام متكامل يمنحك سرعة أعلى، وضوحاً كاملاً، ونمواً مستمراً."
            default: return "تفضل بزيارة \(websiteUrl) اليوم وابدأ الآن: \(ctaText)."
            }
        case "fr":
            switch beatIndex {
            case 0: return "Vous perdez encore un temps précieux avec des outils lents pour \(subject) ?"
            case 1: return "Chaque jour de retard laisse passer des opportunités et des clients qualifiés."
            case 2: return "Découvrez \(brandName), la plateforme intelligente conçue pour accélérer votre croissance."
            case 3: return "Gagnez des heures chaque semaine avec un système fluide, clair et mesurable."
            default: return "Rendez-vous sur \(websiteUrl) dès aujourd'hui pour \(ctaText)."
            }
        default:
            switch beatIndex {
            case 0: return "Still wasting hours trying to scale \(subject) the hard way?"
            case 1: return "Manual guesswork and scattered tools cost you qualified leads every single day."
            case 2: return "Meet \(brandName) — the smart, automated system built to deliver faster growth."
            case 3: return "Get crystal-clear workflows, measurable ROI, and consistent results in one place."
            default: return "Visit \(websiteUrl) today and \(ctaText)."
            }
        }
    }
}
