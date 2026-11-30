import Foundation

/// Controls how the speech queue handles new items when busy or over capacity.
public enum DropPolicy: String, Codable, CaseIterable {
    /// New line waits; stale queued lines are dropped to make room.
    case natural
    /// New line immediately interrupts current synthesis/playback.
    case fast
}
