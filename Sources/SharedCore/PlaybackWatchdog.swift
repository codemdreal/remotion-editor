import Foundation

/// Pure playback-stall logic for the preview player (v1.7.1).
///
/// The Swift side owns the *desired* state (`isPlaying`); the Remotion
/// Player inside WKWebView owns the *actual* state. They desync when a
/// play command is dropped (page not mounted yet) or blocked (WKWebView
/// media autoplay policy), which left the timeline playhead frozen while
/// the UI showed "pause". This watchdog turns "desired playing but the
/// frame has not advanced" into an explicit action instead of a silent
/// freeze: retry the play command a bounded number of times, then give
/// up loudly so the UI can resync to paused and tell the user.
public struct PlaybackWatchdog: Equatable {
    public enum Action: Equatable {
        /// Nothing to do (paused, or frames are advancing).
        case none
        /// Re-send the play command to the player (attempt is 1-based).
        case retryPlay(attempt: Int)
        /// Playback never started: stop pretending, surface the stall.
        case giveUp
    }

    /// How long the frame may stay put while "playing" before we act.
    public var stallThreshold: TimeInterval
    /// Bounded play-command retries before giving up.
    public var maxRetries: Int

    public private(set) var retryCount: Int = 0
    /// Last time the reported frame actually changed (or play started).
    public private(set) var lastAdvanceAt: Date?
    public private(set) var lastFrame: Int?

    public init(stallThreshold: TimeInterval = 1.0, maxRetries: Int = 3) {
        self.stallThreshold = stallThreshold
        self.maxRetries = maxRetries
    }

    /// Call when the user (or app) switches desired state to playing.
    public mutating func playbackStarted(at now: Date, frame: Int) {
        retryCount = 0
        lastAdvanceAt = now
        lastFrame = frame
    }

    /// Call when desired state switches to paused; clears stall tracking.
    public mutating func playbackStopped() {
        retryCount = 0
        lastAdvanceAt = nil
        lastFrame = nil
    }

    /// Call on every frame report from the player. Only a *changed*
    /// frame counts as progress — a player stuck re-reporting the same
    /// frame (or reporting nothing) is still stalled.
    public mutating func frameReported(_ frame: Int, at now: Date) {
        if frame != lastFrame {
            lastFrame = frame
            lastAdvanceAt = now
            retryCount = 0
        }
    }

    /// Periodic check while desired state is playing.
    public mutating func evaluate(desiredPlaying: Bool, at now: Date) -> Action {
        guard desiredPlaying, let lastAdvanceAt else { return .none }
        guard now.timeIntervalSince(lastAdvanceAt) >= stallThreshold else { return .none }
        if retryCount < maxRetries {
            retryCount += 1
            // Give the retry a full stall window before judging it.
            self.lastAdvanceAt = now
            return .retryPlay(attempt: retryCount)
        }
        return .giveUp
    }
}
