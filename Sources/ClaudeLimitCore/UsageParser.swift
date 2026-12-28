import Foundation

/// Parses the human-readable output of `claude -p "/usage"` into a `Snapshot`.
///
///     Current session: 1% used · resets Oct 26 at 2:40pm (Europe/Istanbul)
///     Current week (all models): 6% used · resets Oct 31 at 11pm (Europe/Istanbul)
///
/// Reset times in the next calendar year also carry the year ("Jan 2, 2027 at 11pm"). They are
/// sometimes a minute off (10:59pm vs 11pm), so they are rounded to the nearest 5 minutes, which
/// keeps consecutive polls identical.
public enum UsageParser {
    /// Reset times are rounded to the nearest 5 minutes.
    private static let resetRounding: TimeInterval = 300
    private static let months = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]

    public static func parse(_ text: String, now: Date) -> Snapshot? {
        guard let week = window(prefix: "Current week (all models)", in: text, now: now) else { return nil }
        let session = window(prefix: "Current session", in: text, now: now)
        return Snapshot(timestamp: now.timeIntervalSince1970, fiveHour: session, sevenDay: week)
    }

    /// True when the output is the bare session-cost summary that `claude` prints for
    /// `/usage` while signed out, instead of the limit lines:
    ///
    ///     Total cost:            $0.0000
    ///     Usage:                 0 input, 0 output, 0 cache read, 0 cache write
    public static func isSignedOutSummary(_ text: String) -> Bool {
        text.contains("Total cost:") && !text.contains("Current week")
    }

    private static func window(prefix: String, in text: String, now: Date) -> LimitWindow? {
        let pattern = #"(\d+(?:\.\d+)?)%\s*used.*?resets\s+([A-Za-z]{3})[a-z]*\s+(\d{1,2})(?:,?\s+(\d{4}))?\s+at\s+(\d{1,2})(?::(\d{2}))?\s*([ap]m)\s*\(([^)]+)\)"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return nil }
        for line in text.split(whereSeparator: \.isNewline) {
            let text = String(line).trimmingCharacters(in: .whitespaces)
            guard text.hasPrefix(prefix) else { continue }
            let range = NSRange(text.startIndex..., in: text)
            guard let match = regex.firstMatch(in: text, range: range) else { continue }
            func group(_ index: Int) -> String? {
                Range(match.range(at: index), in: text).map { String(text[$0]) }
            }
            guard let percent = group(1).flatMap(Double.init),
                  let monthIndex = group(2).flatMap({ months.firstIndex(of: $0.lowercased()) }),
                  let day = group(3).flatMap(Int.init),
                  var hour = group(5).flatMap(Int.init),
                  let meridiem = group(7)?.lowercased(),
                  let timeZone = group(8).flatMap({ TimeZone(identifier: $0) }) else { continue }
            let minute = group(6).flatMap(Int.init) ?? 0
            hour = hour % 12 + (meridiem == "pm" ? 12 : 0)
            guard let epoch = resolve(year: group(4).flatMap(Int.init), month: monthIndex + 1, day: day,
                                      hour: hour, minute: minute, timeZone: timeZone, now: now) else { continue }
            return LimitWindow(percent: percent, resetsAt: (epoch / resetRounding).rounded() * resetRounding)
        }
        return nil
    }

    /// Without a printed year, picks the one that puts the date closest to `now`.
    private static func resolve(year printedYear: Int?, month: Int, day: Int, hour: Int, minute: Int,
                                timeZone: TimeZone, now: Date) -> TimeInterval? {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let currentYear = calendar.component(.year, from: now)
        let years = printedYear.map { [$0] } ?? [currentYear - 1, currentYear, currentYear + 1]
        let candidates = years.compactMap { candidateYear -> TimeInterval? in
            calendar.date(from: DateComponents(year: candidateYear, month: month, day: day, hour: hour, minute: minute))?.timeIntervalSince1970
        }
        return candidates.min { abs($0 - now.timeIntervalSince1970) < abs($1 - now.timeIntervalSince1970) }
    }
}
