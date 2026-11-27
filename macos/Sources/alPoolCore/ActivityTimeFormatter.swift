import Foundation

public enum ActivityTimeFormatter {
    public static func localTime(
        _ timestamp: String,
        timeZone: TimeZone = .current
    ) -> String {
        guard let date = parse(timestamp) else { return timestamp }

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let components = calendar.dateComponents([.hour, .minute, .second], from: date)
        guard let hour = components.hour,
              let minute = components.minute,
              let second = components.second else {
            return timestamp
        }

        return String(format: "%02d:%02d:%02d", hour, minute, second)
    }

    public static func durationLabel(_ milliseconds: Double?) -> String {
        guard let ms = milliseconds, ms.isFinite, ms >= 0 else { return "—" }
        if ms < 1_000 { return String(format: "%.0f ms", ms) }
        if ms < 59_950 { return String(format: "%.1f s", ms / 1_000) }
        let seconds = (ms / 1_000).rounded()
        return String(format: "%.0f min %.0f s", floor(seconds / 60), seconds.truncatingRemainder(dividingBy: 60))
    }

    public static func shortDateTime(_ timestamp: String?) -> String {
        guard let timestamp, let date = parse(timestamp) else { return "—" }
        return date.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened))
    }

    static func parse(_ timestamp: String) -> Date? {
        let fractional = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
        if let date = try? fractional.parse(timestamp) { return date }
        return try? Date.ISO8601FormatStyle().parse(timestamp)
    }
}
