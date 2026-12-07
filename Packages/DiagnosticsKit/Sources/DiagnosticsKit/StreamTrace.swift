// StreamTrace.swift
// A short in-memory trail of the current stream launch (every attempt), shown on the failure
// screen so a photo of the TV says what went wrong. Nothing is written to disk or sent anywhere,
// and tokens are never recorded.
//

import Foundation
import os

public final class StreamTrace: Sendable {
    public struct Entry: Sendable, Equatable {
        public let date: Date
        public let message: String
    }

    public static let shared = StreamTrace()

    private static let capacity = 80
    private static let maxMessageLength = 220
    private let entries = OSAllocatedUnfairLock(initialState: [Entry]())

    private init() {}

    /// Records one step or error of the stream launch.
    public func add(_ message: String) {
        let trimmed = message.count > Self.maxMessageLength
            ? String(message.prefix(Self.maxMessageLength)) + "…"
            : message
        let entry = Entry(date: Date(), message: trimmed)
        entries.withLock { list in
            list.append(entry)
            if list.count > Self.capacity {
                list.removeFirst(list.count - Self.capacity)
            }
        }
    }

    /// Starts a fresh trail (a new launch the person asked for, not an automatic retry).
    public func clear() {
        entries.withLock { $0.removeAll() }
    }

    /// The most recent entries, oldest first.
    public func recent(_ count: Int) -> [Entry] {
        entries.withLock { Array($0.suffix(count)) }
    }
}
