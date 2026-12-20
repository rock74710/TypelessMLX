import Foundation
import TypelessCoreAIWorkflowSupport

/// Keeps the per-day usage counts on disk, beside `history.json`.
///
/// Nothing here touches recognized text.  A failed write is logged and
/// otherwise ignored: a missing count must never cost the user a dictation.
final class UsageStore {
    /// How long counts are kept.
    static let retainedDays = 365

    private let url: URL
    private let fm = FileManager.default
    private(set) var statistics = UsageStatistics()

    /// Day strings use the user's own time zone, with a fixed format so a
    /// language change cannot alter stored keys.
    private static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    static func dayString(_ date: Date = Date()) -> String {
        dayFormatter.string(from: date)
    }

    init(directory: URL) {
        try? fm.createDirectory(at: directory, withIntermediateDirectories: true)
        url = directory.appendingPathComponent("usage.json")
        load()
    }

    private func load() {
        guard let data = try? Data(contentsOf: url) else { return }
        guard let decoded = try? JSONDecoder().decode(UsageStatistics.self, from: data) else {
            logWarn("Usage", "使用統計檔無法解讀，從零開始累計")
            return
        }
        statistics = decoded.trimmed(keepingDaysFrom: Self.earliestRetainedDay())
    }

    /// Calendar arithmetic, not a fixed 86400 seconds, so a daylight-saving
    /// change cannot shift a day boundary.
    private static func day(before days: Int, from now: Date) -> String {
        let date = Calendar.current.date(byAdding: .day, value: -days, to: now) ?? now
        return dayString(date)
    }

    /// Today counts as one of the retained days, so the window is 365 dates.
    private static func earliestRetainedDay(now: Date = Date()) -> String {
        day(before: retainedDays - 1, from: now)
    }

    /// Records one delivered dictation.
    func recordDictation(characters: Int, now: Date = Date()) {
        statistics.recordDictation(day: Self.dayString(now), characters: characters)
        save(now: now)
    }

    /// Records one press discarded by the minimum press threshold.
    func recordShortPress(now: Date = Date()) {
        statistics.recordShortPress(day: Self.dayString(now))
        save(now: now)
    }

    /// Reports whether the stored counts are really gone.  Deleting the file
    /// can fail, so an empty file is written over it; if that fails too the
    /// caller must say so rather than show an empty heat map.
    @discardableResult func clear() -> Bool {
        statistics = UsageStatistics()
        do {
            if fm.fileExists(atPath: url.path) { try fm.removeItem(at: url) }
            return true
        } catch {
            logWarn("Usage", "使用統計檔無法刪除：\(error.localizedDescription)")
            let data = (try? JSONEncoder().encode(statistics)) ?? Data()
            guard (try? data.write(to: url, options: .atomic)) != nil else { return false }
            return true
        }
    }

    private func save(now: Date) {
        statistics = statistics.trimmed(keepingDaysFrom: Self.earliestRetainedDay(now: now))
        do {
            let data = try JSONEncoder().encode(statistics)
            try data.write(to: url, options: .atomic)
            try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        } catch {
            logWarn("Usage", "使用統計寫入失敗：\(error.localizedDescription)")
        }
    }

    /// The last `days` calendar days, oldest first.
    func recentDays(_ days: Int, now: Date = Date()) -> [UsageDay] {
        let calendarDays = (0..<max(0, days)).reversed().map { Self.day(before: $0, from: now) }
        return statistics.grid(calendarDays: calendarDays)
    }

    /// Totals for the calendar month containing `now`.
    func monthTotal(now: Date = Date()) -> (dictations: Int, characters: Int, shortPresses: Int) {
        let month = String(Self.dayString(now).prefix(7))
        return statistics.total(from: month + "-01", to: month + "-31")
    }
}
