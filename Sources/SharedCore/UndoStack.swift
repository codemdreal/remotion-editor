import Foundation

/// One undoable step: the state to return to, plus the human label of
/// the action that moved away from it ("Delete Scene", "Trim Scene"...).
public struct UndoEntry<Snapshot: Equatable>: Equatable {
    public let snapshot: Snapshot
    public let label: String
    public init(snapshot: Snapshot, label: String) {
        self.snapshot = snapshot
        self.label = label
    }
}

/// Session-only undo/redo stack over whole-state snapshots.
///
/// The editor records the new state after every mutation; the stack
/// pushes the *previous* state with the action's label. Rapid repeat
/// records with the same label inside the coalesce window (timeline
/// trim drags, slider drags, typing in inspector fields) collapse into
/// the first entry, so one Cmd+Z undoes the whole drag, not one frame
/// of it. History is capped (oldest dropped) and intentionally not
/// persisted — reopening a project starts with a clean stack.
public struct UndoStack<Snapshot: Equatable> {
    public let capacity: Int
    public let coalesceWindow: TimeInterval
    public private(set) var undoEntries: [UndoEntry<Snapshot>] = []
    public private(set) var redoEntries: [UndoEntry<Snapshot>] = []
    /// State after the last recorded change (the undo baseline).
    public private(set) var current: Snapshot?
    private var lastLabel: String?
    private var lastRecordedAt: Date?

    public init(capacity: Int = 50, coalesceWindow: TimeInterval = 1.0) {
        self.capacity = max(1, capacity)
        self.coalesceWindow = coalesceWindow
    }

    public var canUndo: Bool { !undoEntries.isEmpty }
    public var canRedo: Bool { !redoEntries.isEmpty }
    public var undoLabel: String? { undoEntries.last?.label }
    public var redoLabel: String? { redoEntries.last?.label }

    /// Start fresh from a known state (project opened/created, or an
    /// external edit reloaded from disk).
    public mutating func reset(to state: Snapshot?) {
        undoEntries = []
        redoEntries = []
        current = state
        lastLabel = nil
        lastRecordedAt = nil
    }

    /// Move the baseline without creating an undo step (render flow
    /// state, audio analysis backfill — not user edits).
    public mutating func silentlyUpdate(to state: Snapshot) {
        current = state
    }

    /// Record the state after a user mutation.
    public mutating func record(newState: Snapshot, label: String,
                                coalesce: Bool = false, now: Date = Date()) {
        guard let previous = current else {
            current = newState
            return
        }
        guard previous != newState else { return }
        redoEntries = []
        let withinWindow = lastRecordedAt.map { now.timeIntervalSince($0) < coalesceWindow } ?? false
        if coalesce, label == lastLabel, withinWindow, !undoEntries.isEmpty {
            // Same drag/typing burst: keep the original entry so one
            // undo returns to before the burst started.
            current = newState
            lastRecordedAt = now
            return
        }
        undoEntries.append(UndoEntry(snapshot: previous, label: label))
        if undoEntries.count > capacity {
            undoEntries.removeFirst(undoEntries.count - capacity)
        }
        current = newState
        lastLabel = label
        lastRecordedAt = now
    }

    /// Step back. Returns the state to apply and the undone label.
    public mutating func undo() -> (snapshot: Snapshot, label: String)? {
        guard let entry = undoEntries.popLast(), let cur = current else { return nil }
        redoEntries.append(UndoEntry(snapshot: cur, label: entry.label))
        current = entry.snapshot
        lastLabel = nil
        lastRecordedAt = nil
        return (entry.snapshot, entry.label)
    }

    /// Step forward again after an undo.
    public mutating func redo() -> (snapshot: Snapshot, label: String)? {
        guard let entry = redoEntries.popLast(), let cur = current else { return nil }
        undoEntries.append(UndoEntry(snapshot: cur, label: entry.label))
        current = entry.snapshot
        lastLabel = nil
        lastRecordedAt = nil
        return (entry.snapshot, entry.label)
    }
}

/// Everything one undo step restores: the manifest plus the clean
/// script (script saves are undoable too; timestamps regenerate).
public struct EditorSnapshot: Equatable {
    public var project: RemotionProject
    public var cleanScript: String
    public init(project: RemotionProject, cleanScript: String) {
        self.project = project
        self.cleanScript = cleanScript
    }
}
