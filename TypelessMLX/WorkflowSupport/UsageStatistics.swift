import Foundation

/// One day of local usage.  Counts only: no recognized text, no original
/// text, no application identity is ever stored here.
public struct UsageDay: Codable, Equatable, Sendable {
    /// `yyyy-MM-dd` in the user's own time zone.
    public let day: String
    public var dictations: Int
    public var characters: Int
    /// Presses discarded by the minimum press threshold (A-064).  This is the
    /// number that shows whether accidental starts actually went down.
    public var shortPresses: Int

    public init(day: String, dictations: Int = 0, characters: Int = 0, shortPresses: Int = 0) {
        self.day = day
        self.dictations = dictations
        self.characters = characters
        self.shortPresses = shortPresses
    }
}

/// Per-day usage counts, newest last.
public struct UsageStatistics: Codable, Equatable, Sendable {
    public private(set) var days: [UsageDay]

    public init(days: [UsageDay] = []) {
        // A restored or hand-edited file may hold the same date twice.  The
        // counts of a day are its sum, so duplicates are merged on the way in
        // rather than double-counted by totals and ignored by the grid.
        var merged: [String: UsageDay] = [:]
        for day in days {
            if var existing = merged[day.day] {
                existing.dictations += day.dictations
                existing.characters += day.characters
                existing.shortPresses += day.shortPresses
                merged[day.day] = existing
            } else {
                merged[day.day] = day
            }
        }
        self.days = merged.values.sorted { $0.day < $1.day }
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(days: try container.decode([UsageDay].self, forKey: .days))
    }

    /// Adds one finished dictation and the characters it delivered.
    public mutating func recordDictation(day: String, characters: Int) {
        update(day) {
            $0.dictations += 1
            $0.characters += max(0, characters)
        }
    }

    /// Adds one press that was too short to start recording.
    public mutating func recordShortPress(day: String) {
        update(day) { $0.shortPresses += 1 }
    }

    private mutating func update(_ day: String, _ change: (inout UsageDay) -> Void) {
        if let index = days.firstIndex(where: { $0.day == day }) {
            change(&days[index])
            return
        }
        var entry = UsageDay(day: day)
        change(&entry)
        // Days arrive in order in normal use; sorting keeps an edited clock
        // or a restored file from breaking the grid.
        days.append(entry)
        days.sort { $0.day < $1.day }
    }

    /// Drops days before `earliest`, keeping that day itself.
    public func trimmed(keepingDaysFrom earliest: String) -> UsageStatistics {
        UsageStatistics(days: days.filter { $0.day >= earliest })
    }

    /// Totals over an inclusive day range.
    public func total(from start: String, to end: String) -> (dictations: Int, characters: Int, shortPresses: Int) {
        days.reduce(into: (0, 0, 0)) { result, day in
            guard day.day >= start, day.day <= end else { return }
            result.0 += day.dictations
            result.1 += day.characters
            result.2 += day.shortPresses
        }
    }

    /// One entry per day in `calendarDays`, oldest first, zero where there is
    /// no record.  The caller supplies the day strings, so this stays free of
    /// calendar and time-zone behavior.
    public func grid(calendarDays: [String]) -> [UsageDay] {
        let known = Dictionary(days.map { ($0.day, $0) }, uniquingKeysWith: { first, _ in first })
        return calendarDays.map { known[$0] ?? UsageDay(day: $0) }
    }

    public var busiestDay: UsageDay? {
        days.max { $0.dictations < $1.dictations }
    }
}
