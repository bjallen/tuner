import Foundation

/// Running statistics of how sharp/flat the player sits on each note across a session.
public struct TendencyTracker: Sendable, Equatable {
    public struct Stat: Sendable, Equatable {
        public var count: Int = 0
        public var mean: Double = 0
        var m2: Double = 0

        public var stddev: Double { count > 1 ? sqrt(m2 / Double(count - 1)) : 0 }

        /// Welford's online update.
        mutating func add(_ x: Double) {
            count += 1
            let delta = x - mean
            mean += delta / Double(count)
            m2 += delta * (x - mean)
        }
    }

    public private(set) var stats: [Int: Stat] = [:]
    /// Samples required before a note's mean is considered meaningful.
    public var minimumSamples = 10

    public init() {}

    public mutating func record(midi: Int, cents: Double) {
        guard cents.isFinite, abs(cents) <= 50 else { return }
        stats[midi, default: Stat()].add(cents)
    }

    public func stat(for midi: Int) -> Stat? {
        guard let s = stats[midi], s.count >= minimumSamples else { return nil }
        return s
    }

    public mutating func reset() { stats.removeAll() }

    /// Notes with enough data, ordered by absolute mean deviation, worst first.
    public func worstNotes(limit: Int = 3) -> [(midi: Int, stat: Stat)] {
        stats.filter { $0.value.count >= minimumSamples }
            .sorted { abs($0.value.mean) > abs($1.value.mean) }
            .prefix(limit)
            .map { ($0.key, $0.value) }
    }
}
