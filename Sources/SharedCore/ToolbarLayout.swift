import Foundation

/// Responsive top-toolbar layout (v2.0.1, Md Real screenshot 2026-12-24).
///
/// At small window widths the old single HStack had more labelled buttons
/// than room, so SwiftUI compressed the compressible texts instead: the
/// project name wrapped letter-by-letter vertically, the flow-state pill
/// stretched into a tall capsule, and button titles truncated
/// ("Open Pro...", "Refresh P...").
///
/// The toolbar now picks a mode from the window width and NEVER wraps:
/// - full:    every button labelled, topic + save-status text visible.
/// - compact: secondary actions (New/Open/Antigravity/Refresh) move into
///            a More menu; Script/Add Audio stay icon-only with tooltips;
///            Save/Export keep labels; topic + save-status text hidden
///            (dot + tooltip remain).
/// - iconOnly: every action icon-only with tooltips, pill icon-only,
///            project name short-truncated. Export keeps its label —
///            it is the primary action and must stay findable.
public enum ToolbarMode: String, Sendable, Equatable {
    case full
    case compact
    case iconOnly

    /// Width (points) at/above which all labelled buttons fit without
    /// compressing any text. Estimated from the v2.0.0 toolbar contents
    /// with generous headroom; below it we shed labels instead of wrapping.
    public static let fullMinWidth: Double = 1580
    public static let compactMinWidth: Double = 1150

    public static func mode(forWidth width: Double) -> ToolbarMode {
        if width >= fullMinWidth { return .full }
        if width >= compactMinWidth { return .compact }
        return .iconOnly
    }

    /// Secondary actions live in the More menu unless there is full room.
    public var showsOverflowMenu: Bool { self != .full }
    /// Script topic + save-status text only when there is room for them.
    public var showsTopicAndSaveText: Bool { self == .full }
    /// Flow-state pill shows its text except in the narrowest mode.
    public var pillShowsText: Bool { self != .iconOnly }
    /// Save keeps its label in full/compact, icon-only when narrowest.
    public var saveShowsLabel: Bool { self != .iconOnly }
    /// Script / Add Audio are labelled only in full mode.
    public var secondaryShowsLabel: Bool { self == .full }

    /// Project name gets a hard cap and tail-truncates on ONE line.
    public var projectNameMaxWidth: Double {
        switch self {
        case .full: return 220
        case .compact: return 150
        case .iconOnly: return 100
        }
    }
}
