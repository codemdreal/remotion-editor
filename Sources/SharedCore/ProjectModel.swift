import Foundation

public enum JSONValue: Codable, Equatable, Sendable {
    case string(String)
    case number(Double)
    case bool(Bool)
    case array([JSONValue])
    case object([String: JSONValue])
    case null

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let b = try? container.decode(Bool.self) {
            self = .bool(b)
        } else if let n = try? container.decode(Double.self) {
            self = .number(n)
        } else if let s = try? container.decode(String.self) {
            self = .string(s)
        } else if let a = try? container.decode([JSONValue].self) {
            self = .array(a)
        } else if let o = try? container.decode([String: JSONValue].self) {
            self = .object(o)
        } else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Unsupported JSON value")
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .string(let s): try container.encode(s)
        case .number(let n): try container.encode(n)
        case .bool(let b): try container.encode(b)
        case .array(let a): try container.encode(a)
        case .object(let o): try container.encode(o)
        case .null: try container.encodeNil()
        }
    }

    public var stringValue: String? {
        if case .string(let s) = self { return s }
        return nil
    }

    public var doubleValue: Double? {
        if case .number(let n) = self { return n }
        return nil
    }

    public var boolValue: Bool? {
        if case .bool(let b) = self { return b }
        return nil
    }

    public var arrayValue: [JSONValue]? {
        if case .array(let a) = self { return a }
        return nil
    }
}

public enum SceneTheme: String, Codable, CaseIterable, Sendable {
    case light
    case dark
}

public enum TransitionType: String, Codable, CaseIterable, Sendable {
    case none
    case fade
    case slideFromRight = "slide-right"
    case slideFromBottom = "slide-bottom"
    case wipeFromRight = "wipe-right"
    case wipeFromLeft = "wipe-left"

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = (try? container.decode(String.self)) ?? "fade"
        self = TransitionType(rawValue: raw) ?? .fade
    }

    public var displayName: String {
        switch self {
        case .none: return "Cut"
        case .fade: return "Cross Fade"
        case .slideFromRight: return "Slide Right"
        case .slideFromBottom: return "Slide Up"
        case .wipeFromRight: return "Wipe Right"
        case .wipeFromLeft: return "Wipe Left"
        }
    }
}

public struct TransitionSpec: Codable, Equatable, Sendable {
    public var type: TransitionType
    public var durationFrames: Int

    public init(type: TransitionType = .fade, durationFrames: Int = 18) {
        self.type = type
        self.durationFrames = durationFrames
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.type = (try? c.decodeIfPresent(TransitionType.self, forKey: .type)) ?? .fade
        self.durationFrames = (try? c.decodeIfPresent(Int.self, forKey: .durationFrames)) ?? 18
    }
}

public struct SceneType: RawRepresentable, Codable, Equatable, Hashable, Sendable {
    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    public static let blankTitle = SceneType(rawValue: "blank_title")
    public static let hookCycling = SceneType(rawValue: "hook_cycling")
    public static let painFiles = SceneType(rawValue: "pain_files")
    public static let painMessages = SceneType(rawValue: "pain_messages")
    public static let hourglassWaste = SceneType(rawValue: "hourglass_waste")
    public static let brandReveal = SceneType(rawValue: "brand_reveal")
    public static let orbitAudience = SceneType(rawValue: "orbit_audience")
    public static let featureCards3D = SceneType(rawValue: "feature_cards_3d")
    public static let workspaceFlip = SceneType(rawValue: "workspace_flip")
    public static let offerHighlight = SceneType(rawValue: "offer_highlight")
    public static let pricingCta = SceneType(rawValue: "pricing_cta")

    public static let allBuiltIn: [SceneType] = [
        .blankTitle, .hookCycling, .painFiles, .painMessages, .hourglassWaste,
        .brandReveal, .orbitAudience, .featureCards3D, .workspaceFlip, .offerHighlight, .pricingCta
    ]

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = try container.decode(String.self)
        self.rawValue = raw
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }

    public var displayName: String {
        switch self {
        case .blankTitle: return "Starter Title Card"
        case .hookCycling: return "Hook (Cycling Roles)"
        case .painFiles: return "Pain (Floating Files)"
        case .painMessages: return "Pain (Chat Bubbles)"
        case .hourglassWaste: return "Hourglass & Budget Waste"
        case .brandReveal: return "Brand & Dashboard Reveal"
        case .orbitAudience: return "Built For Orbit"
        case .featureCards3D: return "3D Feature Carousel"
        case .workspaceFlip: return "Workspace Light/Dark Flip"
        case .offerHighlight: return "Free Offer Highlight"
        case .pricingCta: return "Pricing & End Card CTA"
        default:
            return rawValue
                .replacingOccurrences(of: "_", with: " ")
                .capitalized
        }
    }

    public var defaultTheme: SceneTheme {
        switch self {
        case .blankTitle, .hookCycling, .brandReveal, .workspaceFlip, .offerHighlight:
            return .light
        default:
            return .dark
        }
    }

    public var sourceFileName: String {
        switch self {
        case .blankTitle: return "src/scenes/BlankTitleScene.tsx"
        case .hookCycling: return "src/scenes/Scene01Hook.tsx"
        case .painFiles: return "src/scenes/Scene02PainFiles.tsx"
        case .painMessages: return "src/scenes/Scene03PainMessages.tsx"
        case .hourglassWaste: return "src/scenes/Scene04WastingBudget.tsx"
        case .brandReveal: return "src/scenes/Scene05MeetBrand.tsx"
        case .orbitAudience: return "src/scenes/Scene06BuiltForOrbit.tsx"
        case .featureCards3D: return "src/scenes/Scene07FeatureCards.tsx"
        case .workspaceFlip: return "src/scenes/Scene08WorkspaceFlip.tsx"
        case .offerHighlight: return "src/scenes/Scene09BestPart.tsx"
        case .pricingCta: return "src/scenes/Scene10PricingAndCta.tsx"
        default: return "src/scenes/\(rawValue).tsx"
        }
    }

    public var defaultDurationFrames: Int {
        switch self {
        case .blankTitle: return 300
        case .hookCycling: return 270
        case .painFiles: return 303
        case .painMessages: return 285
        case .hourglassWaste: return 330
        case .brandReveal: return 306
        case .orbitAudience: return 372
        case .featureCards3D: return 630
        case .workspaceFlip: return 222
        case .offerHighlight: return 465
        case .pricingCta: return 591
        default: return 300
        }
    }

    public var defaultParams: [String: JSONValue] {
        switch self {
        case .blankTitle:
            return [
                "kicker": .string("NEW VIDEO PROJECT"),
                "headline": .string("Your Story Starts Here"),
                "subtitle": .string("Edit this text in the Scene Inspector or drag it anywhere on canvas.")
            ]
        case .hookCycling:
            return [
                "prefix": .string("Are You a"),
                "roles": .array([.string("SaaS Founder"), .string("E-Commerce"), .string("Local Brand")]),
                "suffix": .string("who is..."),
                "searchQuery": .string("best seo agency near me")
            ]
        case .painFiles:
            return [
                "line1": .string("Still Guessing"),
                "highlight": .string("Google Rankings"),
                "line3": .string("through...")
            ]
        case .painMessages:
            return [
                "msg1Sender": .string("Founder / Team"),
                "msg1Text": .string("Why did our organic traffic drop 38%?"),
                "msg2Sender": .string("Sales Lead"),
                "msg2Text": .string("Competitors are ranking #1 for our top keywords!"),
                "msg3Sender": .string("Marketing"),
                "msg3Text": .string("Zero qualified inbound leads this week...")
            ]
        case .hourglassWaste:
            return [
                "prefix": .string("Wasting budget on"),
                "words": .array([.string("Paid Ads"), .string("Broken Links"), .string("Dead Content")]),
                "questionLine1": .string("Where are my"),
                "questionHighlight": .string("Organic Leads?")
            ]
        case .brandReveal:
            return [
                "badge": .string("AI-Powered"),
                "callout": .string("Done-For-You SEO Growth Engine")
            ]
        case .orbitAudience:
            return [
                "centerTitle": .string("Built For"),
                "nodes": .array([.string("SaaS Teams"), .string("E-Commerce"), .string("Local Brands"), .string("B2B Agencies")])
            ]
        case .featureCards3D:
            return [
                "card1Title": .string("Rank #1 on Google"),
                "card1Metric": .string("#1 Position"),
                "card2Title": .string("Technical SEO"),
                "card2Metric": .string("99 / 100"),
                "card3Title": .string("Buyer Keywords"),
                "card3Metric": .string("42.5K / mo"),
                "card4Title": .string("Authority Links"),
                "card4Metric": .string("DR 74+")
            ]
        case .workspaceFlip:
            return [
                "topLabel": .string("All in one proven"),
                "bottomHeadline": .string("SEO Growth System")
            ]
        case .offerHighlight:
            return [
                "intro": .string("The Best Part?"),
                "offerBadge": .string("100% FREE"),
                "offerSub": .string("SEO Growth Audit"),
                "outroTop": .string("Zero Long-Term"),
                "outroHighlight": .string("Contract Lock-In")
            ]
        case .pricingCta:
            return [
                "pricingBadge": .string("Transparent Pricing"),
                "roiTop": .string("Compounding"),
                "roiHighlight": .string("3x Organic ROI"),
                "finePrint": .string("Custom SEO roadmap delivered in 48 hours. No obligation.")
            ]
        default:
            return [:]
        }
    }
}

public struct ElementOffset: Codable, Equatable, Sendable {
    public var x: Double
    public var y: Double

    public init(x: Double = 0, y: Double = 0) {
        self.x = x
        self.y = y
    }
}

public struct CanvasRect: Codable, Equatable, Sendable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }
}

public struct SelectedCanvasElement: Codable, Equatable, Sendable, Identifiable {
    public var id: String { elementId }
    public var elementId: String
    public var text: String
    public var rect: CanvasRect
    public var offset: ElementOffset

    public init(elementId: String, text: String, rect: CanvasRect, offset: ElementOffset) {
        self.elementId = elementId
        self.text = text
        self.rect = rect
        self.offset = offset
    }
}

public struct CanvasAreaSelection: Codable, Equatable, Sendable {
    public var frame: Int
    public var timeSeconds: Double
    public var sceneId: String
    public var sceneIndex: Int?
    public var sceneType: String?
    public var sceneTitle: String?
    public var sourceFile: String?
    public var region: CanvasRect
    public var elements: [SelectedCanvasElement]
    public var updatedAtISO: String

    public init(
        frame: Int,
        timeSeconds: Double,
        sceneId: String,
        sceneIndex: Int? = nil,
        sceneType: String? = nil,
        sceneTitle: String? = nil,
        sourceFile: String? = nil,
        region: CanvasRect,
        elements: [SelectedCanvasElement],
        updatedAtISO: String = ISO8601DateFormatter().string(from: Date())
    ) {
        self.frame = frame
        self.timeSeconds = timeSeconds
        self.sceneId = sceneId
        self.sceneIndex = sceneIndex
        self.sceneType = sceneType
        self.sceneTitle = sceneTitle
        self.sourceFile = sourceFile
        self.region = region
        self.elements = elements
        self.updatedAtISO = updatedAtISO
    }
}

public struct SceneClip: Codable, Identifiable, Equatable, Sendable {
    public var id: String
    public var type: SceneType
    public var title: String
    public var durationFrames: Int
    public var theme: SceneTheme
    public var transitionIn: TransitionSpec
    public var params: [String: JSONValue]
    public var offsets: [String: ElementOffset]?

    public init(
        id: String = UUID().uuidString,
        type: SceneType,
        title: String? = nil,
        durationFrames: Int? = nil,
        theme: SceneTheme? = nil,
        transitionIn: TransitionSpec = TransitionSpec(),
        params: [String: JSONValue]? = nil,
        offsets: [String: ElementOffset]? = nil
    ) {
        self.id = id
        self.type = type
        self.title = title ?? type.displayName
        self.durationFrames = durationFrames ?? type.defaultDurationFrames
        self.theme = theme ?? type.defaultTheme
        self.transitionIn = transitionIn
        self.params = params ?? type.defaultParams
        self.offsets = offsets
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = (try? c.decodeIfPresent(String.self, forKey: .id)) ?? UUID().uuidString
        self.type = (try? c.decodeIfPresent(SceneType.self, forKey: .type)) ?? .blankTitle
        self.title = (try? c.decodeIfPresent(String.self, forKey: .title)) ?? self.type.displayName
        self.durationFrames = max(30, (try? c.decodeIfPresent(Int.self, forKey: .durationFrames)) ?? self.type.defaultDurationFrames)
        self.theme = (try? c.decodeIfPresent(SceneTheme.self, forKey: .theme)) ?? self.type.defaultTheme
        self.transitionIn = (try? c.decodeIfPresent(TransitionSpec.self, forKey: .transitionIn)) ?? TransitionSpec()
        self.params = (try? c.decodeIfPresent([String: JSONValue].self, forKey: .params)) ?? [:]
        self.offsets = try? c.decodeIfPresent([String: ElementOffset].self, forKey: .offsets)
    }
}

public struct AudioClip: Codable, Identifiable, Equatable, Sendable {
    public var id: String
    public var name: String
    public var filePath: String
    public var startFrame: Int
    public var durationFrames: Int
    public var volume: Double
    public var detectedPausesSec: [Double]
    public var kind: AudioTrackKind
    public var sfxType: SfxType?

    public init(
        id: String = UUID().uuidString,
        name: String,
        filePath: String,
        startFrame: Int = 0,
        durationFrames: Int = 0,
        volume: Double = 1.0,
        detectedPausesSec: [Double] = [],
        kind: AudioTrackKind = .voiceover,
        sfxType: SfxType? = nil
    ) {
        self.id = id
        self.name = name
        self.filePath = filePath
        self.startFrame = startFrame
        self.durationFrames = durationFrames
        self.volume = volume
        self.detectedPausesSec = detectedPausesSec
        self.kind = kind
        self.sfxType = sfxType
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = (try? c.decodeIfPresent(String.self, forKey: .id)) ?? UUID().uuidString
        self.name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? "Audio Track"
        self.filePath = (try? c.decodeIfPresent(String.self, forKey: .filePath)) ?? ""
        self.startFrame = (try? c.decodeIfPresent(Int.self, forKey: .startFrame)) ?? 0
        self.durationFrames = (try? c.decodeIfPresent(Int.self, forKey: .durationFrames)) ?? 0
        self.volume = (try? c.decodeIfPresent(Double.self, forKey: .volume)) ?? 1.0
        self.detectedPausesSec = (try? c.decodeIfPresent([Double].self, forKey: .detectedPausesSec)) ?? []
        self.kind = (try? c.decodeIfPresent(AudioTrackKind.self, forKey: .kind)) ?? .voiceover
        self.sfxType = try? c.decodeIfPresent(SfxType.self, forKey: .sfxType)
    }
}

public struct VideoLanguage: Codable, Equatable, Hashable, Identifiable, Sendable {
    public var id: String { code }
    public let code: String
    public let name: String
    public let nativeName: String

    public init(code: String, name: String, nativeName: String) {
        self.code = code
        self.name = name
        self.nativeName = nativeName
    }

    public var displayLabel: String {
        name == nativeName ? name : "\(name) (\(nativeName))"
    }

    public static let allMajor: [VideoLanguage] = [
        VideoLanguage(code: "en", name: "English", nativeName: "English"),
        VideoLanguage(code: "bn", name: "Bangla", nativeName: "বাংলা"),
        VideoLanguage(code: "hi", name: "Hindi", nativeName: "हिन्दी"),
        VideoLanguage(code: "ur", name: "Urdu", nativeName: "اردو"),
        VideoLanguage(code: "ar", name: "Arabic", nativeName: "العربية"),
        VideoLanguage(code: "es", name: "Spanish", nativeName: "Español"),
        VideoLanguage(code: "fr", name: "French", nativeName: "Français"),
        VideoLanguage(code: "de", name: "German", nativeName: "Deutsch"),
        VideoLanguage(code: "pt", name: "Portuguese", nativeName: "Português"),
        VideoLanguage(code: "it", name: "Italian", nativeName: "Italiano"),
        VideoLanguage(code: "ru", name: "Russian", nativeName: "Русский"),
        VideoLanguage(code: "ja", name: "Japanese", nativeName: "日本語"),
        VideoLanguage(code: "ko", name: "Korean", nativeName: "한국어"),
        VideoLanguage(code: "zh", name: "Chinese", nativeName: "中文"),
        VideoLanguage(code: "id", name: "Indonesian", nativeName: "Bahasa Indonesia"),
        VideoLanguage(code: "tr", name: "Turkish", nativeName: "Türkçe"),
        VideoLanguage(code: "vi", name: "Vietnamese", nativeName: "Tiếng Việt"),
        VideoLanguage(code: "th", name: "Thai", nativeName: "ไทย"),
        VideoLanguage(code: "ms", name: "Malay", nativeName: "Bahasa Melayu"),
        VideoLanguage(code: "nl", name: "Dutch", nativeName: "Nederlands"),
        VideoLanguage(code: "pl", name: "Polish", nativeName: "Polski"),
    ]
}

public struct LanguageAllocation: Codable, Equatable, Identifiable, Sendable {
    public var id: String { code }
    public var code: String
    public var name: String
    public var nativeName: String
    public var ratioPercent: Int

    public var displayLabel: String {
        name == nativeName ? name : "\(name) (\(nativeName))"
    }

    public init(code: String, name: String, nativeName: String, ratioPercent: Int) {
        self.code = code
        self.name = name
        self.nativeName = nativeName
        self.ratioPercent = ratioPercent
    }
}

public struct CustomTemplateInfo: Identifiable, Equatable, Sendable {
    public var id: String { path }
    public let name: String
    public let path: String
    public let isBlankStarter: Bool

    public init(name: String, path: String, isBlankStarter: Bool = false) {
        self.name = name
        self.path = path
        self.isBlankStarter = isBlankStarter
    }
}

/// How a project starts: from a built-in/custom template, or from the
/// user's own sample video with NO template (AI analyses the sample and
/// builds scenes/code from scratch in that style).
public enum TemplateMode: String, Codable, CaseIterable, Sendable, Identifiable {
    case template = "template"
    case fromSample = "fromSample"
    public var id: String { rawValue }
    public var displayName: String {
        switch self {
        case .template: return "From a template"
        case .fromSample: return "From my sample video (no template)"
        }
    }
}

/// How strict the video length is. A fixed second count left topics and
/// animations uncovered, so length is a range/guide — coverage wins and
/// the real audio decides the final length.
public enum DurationMode: String, Codable, CaseIterable, Sendable, Identifiable {
    case flexible = "flexible"   // target ± tolerance, e.g. 60s ±30
    case range = "range"         // custom min-max seconds
    case noFixed = "noFixed"     // no fixed length — cover everything
    public var id: String { rawValue }
    public var displayName: String {
        switch self {
        case .flexible: return "Target ± plus/minus (e.g. 60s ±30)"
        case .range: return "Custom range (min–max)"
        case .noFixed: return "No fixed length — cover everything"
        }
    }
}

public struct DurationSpec: Codable, Equatable, Sendable {
    public var mode: DurationMode
    public var targetSeconds: Int
    public var toleranceSeconds: Int
    public var minSeconds: Int
    public var maxSeconds: Int
    public init(mode: DurationMode = .flexible, targetSeconds: Int = 60,
                toleranceSeconds: Int = 30, minSeconds: Int = 30, maxSeconds: Int = 120) {
        self.mode = mode
        self.targetSeconds = max(5, targetSeconds)
        self.toleranceSeconds = max(0, toleranceSeconds)
        self.minSeconds = max(5, min(minSeconds, maxSeconds))
        self.maxSeconds = max(self.minSeconds, maxSeconds)
    }
    /// Seconds used only to proportion the first script draft/timestamps.
    public var planningSeconds: Int {
        switch mode {
        case .flexible: return targetSeconds
        case .range: return (minSeconds + maxSeconds) / 2
        case .noFixed: return targetSeconds
        }
    }
    public var displayLabel: String {
        switch mode {
        case .flexible:
            let lo = max(5, targetSeconds - toleranceSeconds)
            return "\(targetSeconds)s ±\(toleranceSeconds) (\(lo)–\(targetSeconds + toleranceSeconds)s)"
        case .range: return "\(minSeconds)–\(maxSeconds)s"
        case .noFixed: return "no fixed length (cover everything)"
        }
    }
    public var agentInstruction: String {
        switch mode {
        case .flexible:
            return "Aim for about \(targetSeconds) seconds, plus/minus \(toleranceSeconds) seconds is fine (\(displayLabel)). Cover ALL topics and animations properly inside that range — NEVER cut a topic, scene or animation just to hit an exact second count. The finished audio decides the final length."
        case .range:
            return "Keep the video within \(minSeconds)–\(maxSeconds) seconds. Cover ALL topics and animations properly inside that range — NEVER cut a topic, scene or animation just to hit an exact second count. The finished audio decides the final length."
        case .noFixed:
            return "There is NO fixed length. Cover every topic and animation fully and properly, however long that takes — NEVER cut content to fit a second count. The finished audio decides the final length."
        }
    }
}

public enum ProjectTemplateKind: String, Codable, CaseIterable, Sendable, Identifiable {
    case blank = "blank"
    case seoPromo = "seo_promo"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .blank: return "Blank Project (Empty Timeline)"
        case .seoPromo: return "SEO / SaaS Promo Template (10 Scenes)"
        }
    }
}

public enum VideoAspectPreset: String, Codable, CaseIterable, Sendable, Identifiable {
    case vertical720 = "9:16_720p"
    case vertical1080 = "9:16_1080p"
    case landscape1080 = "16:9_1080p"
    case square1080 = "1:1_1080p"
    case portrait4x5 = "4:5_1080p"
    case vertical4K = "9:16_4k"
    case landscape4K = "16:9_4k"
    case square4K = "1:1_4k"
    case portrait4x5_4K = "4:5_4k"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .vertical720: return "9:16 Vertical (720×1280) — Reels / Shorts"
        case .vertical1080: return "9:16 Vertical HD (1080×1920) — Full HD"
        case .landscape1080: return "16:9 Landscape (1920×1080) — YouTube"
        case .square1080: return "1:1 Square (1080×1080) — Social Feed"
        case .portrait4x5: return "4:5 Portrait (1080×1350) — LinkedIn / IG"
        case .vertical4K: return "9:16 Vertical 4K (2160×3840) — Reels / Shorts"
        case .landscape4K: return "16:9 Landscape 4K (3840×2160) — YouTube"
        case .square4K: return "1:1 Square 4K (2160×2160) — Social Feed"
        case .portrait4x5_4K: return "4:5 Portrait 4K (2160×2700) — LinkedIn / IG"
        }
    }

    public var ratioLabel: String {
        switch self {
        case .vertical720, .vertical1080, .vertical4K: return "9:16"
        case .landscape1080, .landscape4K: return "16:9"
        case .square1080, .square4K: return "1:1"
        case .portrait4x5, .portrait4x5_4K: return "4:5"
        }
    }

    public var width: Int {
        switch self {
        case .vertical720: return 720
        case .vertical1080, .square1080, .portrait4x5: return 1080
        case .landscape1080: return 1920
        case .vertical4K, .square4K, .portrait4x5_4K: return 2160
        case .landscape4K: return 3840
        }
    }

    public var height: Int {
        switch self {
        case .vertical720: return 1280
        case .vertical1080: return 1920
        case .landscape1080, .square1080: return 1080
        case .portrait4x5: return 1350
        case .vertical4K: return 3840
        case .landscape4K, .square4K: return 2160
        case .portrait4x5_4K: return 2700
        }
    }

    /// Export quality this preset implies (4K preset -> 4K export default).
    public var exportQuality: ExportQuality {
        switch self {
        case .vertical720: return .p720
        case .vertical1080, .landscape1080, .square1080, .portrait4x5: return .p1080
        case .vertical4K, .landscape4K, .square4K, .portrait4x5_4K: return .p4k
        }
    }
}

/// Export resolution tier. Scales every ExportFormat's 1080p base size:
/// 720p = two-thirds, 1080p = base, 4K = double (even numbers, h264-safe).
public enum ExportQuality: String, Codable, CaseIterable, Sendable, Identifiable {
    case p720 = "720p"
    case p1080 = "1080p"
    case p4k = "4k"

    public var id: String { rawValue }
    public var displayName: String {
        switch self {
        case .p720: return "720p"
        case .p1080: return "1080p (Full HD)"
        case .p4k: return "4K"
        }
    }
    /// Suffix appended to export file names (1080p keeps the legacy name).
    public var fileSuffix: String { rawValue }
    func scaled(_ base: Int) -> Int {
        let v: Int
        switch self {
        case .p720: v = base * 2 / 3
        case .p1080: v = base
        case .p4k: v = base * 2
        }
        return v - (v % 2)
    }
    /// Accepts "720p", "1080", "4K", "2160p", "uhd" (MCP input).
    public static func parse(_ raw: String) -> ExportQuality? {
        switch raw.trimmingCharacters(in: .whitespaces).lowercased() {
        case "720", "720p", "hd": return .p720
        case "1080", "1080p", "fullhd", "full hd", "fhd": return .p1080
        case "4k", "2160", "2160p", "uhd": return .p4k
        default: return nil
        }
    }
}

/// Multi-format export target. One project renders to any combination;
/// composition width/height props are overridden per format so layout adapts.
public enum ExportFormat: String, Codable, CaseIterable, Sendable, Identifiable {
    case landscape16x9 = "16:9"
    case vertical9x16 = "9:16"
    case square1x1 = "1:1"
    case portrait4x5 = "4:5"

    public var id: String { rawValue }
    public var width: Int { self == .landscape16x9 ? 1920 : 1080 }
    public var height: Int {
        switch self {
        case .landscape16x9, .square1x1: return 1080
        case .vertical9x16: return 1920
        case .portrait4x5: return 1350
        }
    }
    public var fileSuffix: String { rawValue.replacingOccurrences(of: ":", with: "x") }
    /// Dimensions at an export quality tier (base width/height = 1080p).
    public func width(quality: ExportQuality) -> Int { quality.scaled(width) }
    public func height(quality: ExportQuality) -> Int { quality.scaled(height) }
    public func displayName(quality: ExportQuality) -> String {
        let base: String
        switch self {
        case .landscape16x9: base = "16:9 Landscape"
        case .vertical9x16: base = "9:16 Vertical"
        case .square1x1: base = "1:1 Square"
        case .portrait4x5: base = "4:5 Portrait"
        }
        return "\(base) \(width(quality: quality))x\(height(quality: quality))"
    }
    public var displayName: String {
        switch self {
        case .landscape16x9: return "16:9 Landscape 1920x1080 — YouTube / LinkedIn"
        case .vertical9x16: return "9:16 Vertical 1080x1920 — Reels / Shorts / TikTok"
        case .square1x1: return "1:1 Square 1080x1080 — Social Feed"
        case .portrait4x5: return "4:5 Portrait 1080x1350 — LinkedIn / Instagram"
        }
    }
    /// Text safe-zone guidance handed to AI scene builders (generated AGENTS.md).
    public var safeAreaGuidance: String {
        switch self {
        case .landscape16x9: return "16:9: keep text inside the centre 90% width / 88% height; captions clear of the bottom 8%."
        case .vertical9x16: return "9:16: keep text inside the centre 84% width, between 12% from top and 22% from bottom (platform UI covers top/bottom edges); captions above the bottom 22%."
        case .square1x1: return "1:1: keep text inside the centre 88% both ways; captions clear of the bottom 10%."
        case .portrait4x5: return "4:5: keep text inside the centre 86% width / 90% height; captions clear of the bottom 10%."
        }
    }
    /// Accepts "16:9", "16x9", "landscape", "vertical", "square", "portrait" (MCP input).
    public static func parse(_ raw: String) -> ExportFormat? {
        switch raw.trimmingCharacters(in: .whitespaces).lowercased() {
        case "16:9", "16x9", "landscape", "landscape16x9": return .landscape16x9
        case "9:16", "9x16", "vertical", "vertical9x16": return .vertical9x16
        case "1:1", "1x1", "square", "square1x1": return .square1x1
        case "4:5", "4x5", "portrait", "portrait4x5": return .portrait4x5
        default: return nil
        }
    }
    /// Match by exact size first, then by aspect ratio, so 720p and 4K
    /// sizes (720x1280, 2160x3840, 3840x2160, ...) map to their format.
    public static func matching(width: Int, height: Int) -> ExportFormat? {
        if let exact = allCases.first(where: { $0.width == width && $0.height == height }) {
            return exact
        }
        guard width > 0, height > 0 else { return nil }
        return allCases.first { width * $0.height == height * $0.width }
    }
    /// Deduped, canonical order; empty input stays empty (caller validates).
    public static func normalized(_ formats: [ExportFormat]) -> [ExportFormat] {
        allCases.filter { formats.contains($0) }
    }
}

public struct CompositionSettings: Codable, Equatable, Sendable {
    public var id: String
    public var width: Int
    public var height: Int
    public var fps: Int
    public var targetDurationSeconds: Int?
    public var brandName: String
    public var websiteUrl: String
    public var ctaText: String
    public var headlineTag: String
    public var primaryColor: String
    public var darkBgColor: String
    public var lightBgColor: String
    public var autoWriteScript: Bool?
    public var scriptTopic: String?
    /// Optional angle/notes for the generated script (audience, offer, must-say points).
    public var scriptNotes: String?
    public var languages: [LanguageAllocation]?
    public var scriptSource: ScriptSource?
    public var sfxEnabled: Bool?
    public var flowState: ProjectFlowState?
    /// staticFile() path of the user's own logo from assets/, e.g. "assets/logo.svg".
    public var logoPath: String?
    /// template | fromSample (nil = legacy template project).
    public var templateMode: TemplateMode?
    /// Template folder name when templateMode == .template; nil in sample mode.
    public var templateName: String?
    /// Flexible length (nil = legacy fixed targetDurationSeconds).
    public var duration: DurationSpec?
    /// Export formats selected by default (nil/empty = derive from width/height).
    public var exportFormats: [ExportFormat]?
    /// Brand end card at the end (nil = on, the previous behaviour).
    /// Off = no end-card scene, no logo/CTA outro.
    public var brandEndCardEnabled: Bool?
    /// Export resolution tier (nil = 1080p, the previous behaviour).
    public var exportQuality: ExportQuality?
    /// Target seconds per scene for the audio-derived scene-count
    /// suggestion (v2.5.0; nil = ~6s default). Approximate, never forced.
    public var targetSceneSeconds: Double?
    /// Running captions/subtitles at the bottom (v2.5.1; nil = ON, the
    /// default — most viewers watch muted). Off = no caption overlays.
    public var captionsEnabled: Bool?

    public init(
        id: String = "MainVideo",
        width: Int = 720,
        height: Int = 1280,
        fps: Int = 60,
        targetDurationSeconds: Int? = 45,
        brandName: String = "My Brand",
        websiteUrl: String = "www.example.com",
        ctaText: String = "Get Started",
        headlineTag: String = "Welcome",
        primaryColor: String = "#3B82F6",
        darkBgColor: String = "#090D14",
        lightBgColor: String = "#F8FAFC",
        autoWriteScript: Bool? = false,
        scriptTopic: String? = nil,
        scriptNotes: String? = nil,
        languages: [LanguageAllocation]? = nil,
        scriptSource: ScriptSource? = nil,
        sfxEnabled: Bool? = nil,
        flowState: ProjectFlowState? = nil,
        logoPath: String? = nil,
        templateMode: TemplateMode? = nil,
        templateName: String? = nil,
        duration: DurationSpec? = nil,
        exportFormats: [ExportFormat]? = nil,
        brandEndCardEnabled: Bool? = nil,
        exportQuality: ExportQuality? = nil,
        targetSceneSeconds: Double? = nil,
        captionsEnabled: Bool? = nil
    ) {
        self.id = id
        self.width = width
        self.height = height
        self.fps = fps
        self.targetDurationSeconds = targetDurationSeconds
        self.brandName = brandName
        self.websiteUrl = websiteUrl
        self.ctaText = ctaText
        self.headlineTag = headlineTag
        self.primaryColor = primaryColor
        self.darkBgColor = darkBgColor
        self.lightBgColor = lightBgColor
        self.autoWriteScript = autoWriteScript
        self.scriptTopic = scriptTopic
        self.scriptNotes = scriptNotes
        self.languages = languages
        self.scriptSource = scriptSource
        self.sfxEnabled = sfxEnabled
        self.flowState = flowState
        self.logoPath = logoPath
        self.templateMode = templateMode
        self.templateName = templateName
        self.duration = duration
        self.exportFormats = exportFormats
        self.brandEndCardEnabled = brandEndCardEnabled
        self.exportQuality = exportQuality
        self.targetSceneSeconds = targetSceneSeconds
        self.captionsEnabled = captionsEnabled
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = (try? c.decodeIfPresent(String.self, forKey: .id)) ?? "MainVideo"
        self.width = (try? c.decodeIfPresent(Int.self, forKey: .width)) ?? 720
        self.height = (try? c.decodeIfPresent(Int.self, forKey: .height)) ?? 1280
        self.fps = (try? c.decodeIfPresent(Int.self, forKey: .fps)) ?? 60
        self.targetDurationSeconds = try? c.decodeIfPresent(Int.self, forKey: .targetDurationSeconds)
        self.brandName = (try? c.decodeIfPresent(String.self, forKey: .brandName)) ?? "My Brand"
        self.websiteUrl = (try? c.decodeIfPresent(String.self, forKey: .websiteUrl)) ?? "www.example.com"
        self.ctaText = (try? c.decodeIfPresent(String.self, forKey: .ctaText)) ?? "Get Started"
        self.headlineTag = (try? c.decodeIfPresent(String.self, forKey: .headlineTag)) ?? "Welcome"
        self.primaryColor = (try? c.decodeIfPresent(String.self, forKey: .primaryColor)) ?? "#3B82F6"
        self.darkBgColor = (try? c.decodeIfPresent(String.self, forKey: .darkBgColor)) ?? "#090D14"
        self.lightBgColor = (try? c.decodeIfPresent(String.self, forKey: .lightBgColor)) ?? "#F8FAFC"
        self.autoWriteScript = try? c.decodeIfPresent(Bool.self, forKey: .autoWriteScript)
        self.scriptTopic = try? c.decodeIfPresent(String.self, forKey: .scriptTopic)
        self.scriptNotes = try? c.decodeIfPresent(String.self, forKey: .scriptNotes)
        self.languages = try? c.decodeIfPresent([LanguageAllocation].self, forKey: .languages)
        self.scriptSource = try? c.decodeIfPresent(ScriptSource.self, forKey: .scriptSource)
        self.sfxEnabled = try? c.decodeIfPresent(Bool.self, forKey: .sfxEnabled)
        self.flowState = try? c.decodeIfPresent(ProjectFlowState.self, forKey: .flowState)
        self.logoPath = try? c.decodeIfPresent(String.self, forKey: .logoPath)
        self.templateMode = try? c.decodeIfPresent(TemplateMode.self, forKey: .templateMode)
        self.templateName = try? c.decodeIfPresent(String.self, forKey: .templateName)
        self.duration = try? c.decodeIfPresent(DurationSpec.self, forKey: .duration)
        self.exportFormats = try? c.decodeIfPresent([ExportFormat].self, forKey: .exportFormats)
        self.brandEndCardEnabled = try? c.decodeIfPresent(Bool.self, forKey: .brandEndCardEnabled)
        self.exportQuality = try? c.decodeIfPresent(ExportQuality.self, forKey: .exportQuality)
        self.targetSceneSeconds = try? c.decodeIfPresent(Double.self, forKey: .targetSceneSeconds)
        self.captionsEnabled = try? c.decodeIfPresent(Bool.self, forKey: .captionsEnabled)
    }

    /// Effective workflow state; legacy projects with audio count as synced.
    public var effectiveFlowState: ProjectFlowState {
        flowState ?? .scriptReady
    }
    public var effectiveScriptSource: ScriptSource {
        scriptSource ?? ((autoWriteScript ?? false) ? .aiGenerated : .userProvided)
    }
    public var effectiveSfxEnabled: Bool { sfxEnabled ?? true }
    /// Default on (previous behaviour); user can disable the brand end card.
    public var effectiveBrandEndCardEnabled: Bool { brandEndCardEnabled ?? true }
    /// Selected export formats; legacy projects derive one from their size.
    public var effectiveExportFormats: [ExportFormat] {
        let chosen = ExportFormat.normalized(exportFormats ?? [])
        if !chosen.isEmpty { return chosen }
        return [ExportFormat.matching(width: width, height: height) ?? .vertical9x16]
    }
    /// Export quality tier; legacy projects default to 1080p.
    public var effectiveExportQuality: ExportQuality { exportQuality ?? .p1080 }
    /// Target scene length for scene-count suggestions; legacy = ~6s.
    public var effectiveTargetSceneSeconds: Double {
        min(max(targetSceneSeconds ?? SceneCountSuggestion.defaultTargetSceneSec, 2), 20)
    }
    /// Running captions; legacy projects (nil) default ON.
    public var effectiveCaptionsEnabled: Bool { captionsEnabled ?? true }
    public var effectiveTemplateMode: TemplateMode { templateMode ?? .template }
    /// Legacy projects (fixed seconds only) become target ±30.
    public var effectiveDuration: DurationSpec {
        duration ?? DurationSpec(mode: .flexible, targetSeconds: targetDurationSeconds ?? 45, toleranceSeconds: 30)
    }
    /// Trimmed topic, nil when blank.
    public var effectiveScriptTopic: String? {
        let t = (scriptTopic ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? nil : t
    }
    /// "Generate script for me" needs a topic — what should the script be about?
    public static func topicValidationError(source: ScriptSource, topic: String) -> String? {
        if source == .aiGenerated && topic.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return "Topic is required when \"Generate script for me\" is selected — what should the script be about?"
        }
        return nil
    }
}

public struct RemotionProject: Codable, Equatable, Sendable {
    public var version: Int
    public var projectName: String
    public var composition: CompositionSettings
    public var scenes: [SceneClip]
    public var audioTracks: [AudioClip]

    public init(
        version: Int = 1,
        projectName: String = "New Video",
        composition: CompositionSettings = CompositionSettings(),
        scenes: [SceneClip] = [],
        audioTracks: [AudioClip] = []
    ) {
        self.version = version
        self.projectName = projectName
        self.composition = composition
        self.scenes = scenes
        self.audioTracks = audioTracks
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.version = (try? c.decodeIfPresent(Int.self, forKey: .version)) ?? 1
        self.projectName = (try? c.decodeIfPresent(String.self, forKey: .projectName)) ?? "Untitled Project"
        self.composition = (try? c.decodeIfPresent(CompositionSettings.self, forKey: .composition)) ?? CompositionSettings()
        self.scenes = (try? c.decodeIfPresent([SceneClip].self, forKey: .scenes)) ?? []
        self.audioTracks = (try? c.decodeIfPresent([AudioClip].self, forKey: .audioTracks)) ?? []
    }

    /// Scenes that actually render: brand end-card scenes drop out when
    /// the end card is disabled (templates filter the same way).
    public var renderableScenes: [SceneClip] {
        composition.effectiveBrandEndCardEnabled
            ? scenes
            : scenes.filter { $0.type != .pricingCta }
    }

    public var totalDurationFrames: Int {
        let active = renderableScenes
        guard !active.isEmpty else {
            return max(60, (composition.targetDurationSeconds ?? 45) * max(1, composition.fps))
        }
        let raw = active.reduce(0) { $0 + $1.durationFrames }
        let overlap = active.dropFirst().reduce(0) { acc, scene in
            acc + (scene.transitionIn.type == .none ? 0 : scene.transitionIn.durationFrames)
        }
        return max(60, raw - overlap)
    }

    /// Composition props for one export format: width/height overridden so
    /// calculateMetadata + responsive layout adapt to that format.
    public func renderPropsData(format: ExportFormat, quality: ExportQuality = .p1080) throws -> Data {
        var copy = self
        copy.composition.width = format.width(quality: quality)
        copy.composition.height = format.height(quality: quality)
        copy.composition.exportFormats = [format]
        copy.composition.exportQuality = quality
        return try JSONEncoder().encode(copy)
    }

    /// "<base>-16x9.mp4" style output name for a format. Non-1080p tiers
    /// add a quality suffix ("<base>-16x9-4k.mp4") so exports at different
    /// qualities never overwrite each other; 1080p keeps the legacy name.
    public static func outputFileName(base: String, format: ExportFormat,
                                      quality: ExportQuality = .p1080) -> String {
        let clean = base.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: ".mp4", with: "")
        let stem = clean.isEmpty ? "video" : clean
        return quality == .p1080
            ? "\(stem)-\(format.fileSuffix).mp4"
            : "\(stem)-\(format.fileSuffix)-\(quality.fileSuffix).mp4"
    }

    public func sceneStartFrame(at index: Int) -> Int {
        guard index > 0 && index < scenes.count else { return 0 }
        var cursor = 0
        for i in 0..<index {
            cursor += scenes[i].durationFrames
            let nextTrans = scenes[i + 1].transitionIn
            if nextTrans.type != .none {
                cursor -= nextTrans.durationFrames
            }
        }
        return max(0, cursor)
    }

    public static func blankStarterScenes(projectName: String) -> [SceneClip] {
        []
    }

    public static func defaultSeoScenes() -> [SceneClip] {
        [
            SceneClip(type: .hookCycling, transitionIn: TransitionSpec(type: .none, durationFrames: 0)),
            SceneClip(type: .painFiles, transitionIn: TransitionSpec(type: .wipeFromRight, durationFrames: 18)),
            SceneClip(type: .painMessages, transitionIn: TransitionSpec(type: .slideFromBottom, durationFrames: 18)),
            SceneClip(type: .hourglassWaste, transitionIn: TransitionSpec(type: .fade, durationFrames: 18)),
            SceneClip(type: .brandReveal, transitionIn: TransitionSpec(type: .wipeFromLeft, durationFrames: 18)),
            SceneClip(type: .orbitAudience, transitionIn: TransitionSpec(type: .fade, durationFrames: 18)),
            SceneClip(type: .featureCards3D, transitionIn: TransitionSpec(type: .slideFromRight, durationFrames: 18)),
            SceneClip(type: .workspaceFlip, transitionIn: TransitionSpec(type: .fade, durationFrames: 18)),
            SceneClip(type: .offerHighlight, transitionIn: TransitionSpec(type: .slideFromBottom, durationFrames: 18)),
            SceneClip(type: .pricingCta, transitionIn: TransitionSpec(type: .fade, durationFrames: 18))
        ]
    }
}
