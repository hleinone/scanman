import Foundation

/// The document's date (Asiakirjan tiedot): as exact as it is known. Stored as an ISO-style
/// string that keeps the precision ("1987-03-14", "2022-07", "2001"), shown in the app's
/// language ("14.3.1987" / "heinäkuu 2022" in Finnish, "Mar 14, 1987" / "July 2022" in
/// English) and typed in the day field as "14.3.1987". Pure, unit tested.
enum DocumentDate: Equatable {
    case none
    case day(year: Int, month: Int, day: Int)
    case month(year: Int, month: Int)
    case year(Int)

    enum Precision: String, CaseIterable {
        case day, month, year, none
    }

    /// Reads a stored date: "1987-03-14", "2022-07" or "2001". Anything else is no date.
    init(stored: String) {
        let s = stored.trimmingCharacters(in: .whitespacesAndNewlines)
        let dashed = s.split(separator: "-", omittingEmptySubsequences: false)
        if let n = Self.ints([Substring(s)]), s.count == 4 {
            self = Self.valid(.year(n[0]))
        } else if dashed.count == 2, dashed[0].count == 4, let n = Self.ints(dashed) {
            self = Self.valid(.month(year: n[0], month: n[1]))
        } else if dashed.count == 3, dashed[0].count == 4, let n = Self.ints(dashed) {
            self = Self.valid(.day(year: n[0], month: n[1], day: n[2]))
        } else {
            self = .none
        }
    }

    /// Reads a date as it's written: typed in the day field, or as Claude quotes it from the
    /// document: "14.3.1987", "7.2022", "7/2022", "2001" (and the stored forms). Anything else
    /// is no date.
    init(typed: String) {
        let s = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        let dotted = s.split(separator: ".", omittingEmptySubsequences: false)
        let slashed = s.split(separator: "/", omittingEmptySubsequences: false)
        if dotted.count == 3, dotted[2].count == 4, let n = Self.ints(dotted) {
            self = Self.valid(.day(year: n[2], month: n[1], day: n[0]))
        } else if dotted.count == 2, dotted[1].count == 4, let n = Self.ints(dotted) {
            self = Self.valid(.month(year: n[1], month: n[0]))
        } else if slashed.count == 2, slashed[1].count == 4, let n = Self.ints(slashed) {
            self = Self.valid(.month(year: n[1], month: n[0]))
        } else {
            self.init(stored: s)
        }
    }

    private static func ints(_ parts: [Substring]) -> [Int]? {
        let numbers = parts.compactMap { Int($0) }
        return numbers.count == parts.count ? numbers : nil
    }

    /// The date if it's a real one (a month 1–12, a day that month has), else none.
    private static func valid(_ date: DocumentDate) -> DocumentDate {
        switch date {
        case .year(let y): return (1...9999).contains(y) ? date : .none
        case .month(let y, let m): return (1...9999).contains(y) && (1...12).contains(m) ? date : .none
        case .day(let y, let m, let d):
            var c = DateComponents()
            c.year = y; c.month = m; c.day = d
            return (1...9999).contains(y) && c.isValidDate(in: calendar) ? date : .none
        case .none: return .none
        }
    }

    static var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }

    /// The stored form: "1987-03-14", "2022-07", "2001", "".
    var stored: String {
        switch self {
        case .none: return ""
        case .day(let y, let m, let d): return String(format: "%04d-%02d-%02d", y, m, d)
        case .month(let y, let m): return String(format: "%04d-%02d", y, m)
        case .year(let y): return String(format: "%04d", y)
        }
    }

    /// As typed in the day field: "14.3.1987", "7.2022", "2001".
    var typed: String {
        switch self {
        case .none: return ""
        case .day(let y, let m, let d): return "\(d).\(m).\(y)"
        case .month(let y, let m): return "\(m).\(y)"
        case .year(let y): return "\(y)"
        }
    }

    /// As shown to the user, in the app's language (`displayed(in:)`).
    var displayed: String { displayed(in: LanguageNames.uiLocale) }

    /// As shown in `locale`'s language: a day in Finnish as "14.3.1987", otherwise in the
    /// locale's medium form ("Mar 14, 1987"); a month by its name ("heinäkuu 2022",
    /// "July 2022"); a year as it is.
    func displayed(in locale: Locale) -> String {
        switch self {
        case .none: return ""
        case .year(let y): return "\(y)"
        case .day(let y, let m, let d):
            if locale.language.languageCode == .finnish { return "\(d).\(m).\(y)" }
            guard let date = Self.calendar.date(from: DateComponents(year: y, month: m, day: d, hour: 12)) else { return typed }
            return Self.formatter(locale, style: .medium).string(from: date)
        case .month(let y, let m):
            return "\(Self.monthName(m, in: locale)) \(y)"
        }
    }

    /// Month `month`'s name standing alone in `locale`'s language ("heinäkuu", "July").
    static func monthName(_ month: Int, in locale: Locale = LanguageNames.uiLocale) -> String {
        formatter(locale, style: .none).standaloneMonthSymbols[month - 1]
    }

    /// Date formatters by locale and style, made once (making one is slow).
    private static var formatters: [String: DateFormatter] = [:]
    private static let formattersLock = NSLock()

    private static func formatter(_ locale: Locale, style: DateFormatter.Style) -> DateFormatter {
        formattersLock.lock()
        defer { formattersLock.unlock() }
        let key = "\(locale.identifier) \(style.rawValue)"
        if let formatter = formatters[key] { return formatter }
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateStyle = style
        formatter.timeStyle = .none
        formatters[key] = formatter
        return formatter
    }

    /// How exact it is.
    var precision: Precision {
        switch self {
        case .day: .day
        case .month: .month
        case .year: .year
        case .none: .none
        }
    }

    var year: Int? {
        switch self {
        case .day(let y, _, _), .month(let y, _), .year(let y): y
        case .none: nil
        }
    }

    var month: Int? {
        switch self {
        case .day(_, let m, _), .month(_, let m): m
        case .year, .none: nil
        }
    }

    /// The same date made as exact as `precision`, keeping what's known; what isn't comes
    /// from `today` (a day picked from only a year starts on its 1 January).
    func with(precision: Precision, today: Date = Date()) -> DocumentDate {
        let now = Self.calendar.dateComponents([.year, .month, .day], from: today)
        let y = year ?? now.year!
        switch precision {
        case .none: return .none
        case .year: return .year(y)
        case .month: return .month(year: y, month: month ?? (year == nil ? now.month! : 1))
        case .day:
            if case .day = self { return self }
            if let m = month { return .day(year: y, month: m, day: 1) }
            return year == nil ? .day(year: now.year!, month: now.month!, day: now.day!) : .day(year: y, month: 1, day: 1)
        }
    }

    /// For the date picker: an exact date at noon UTC (so no time zone moves it a day).
    var pickerDate: Date? {
        guard case .day(let y, let m, let d) = self else { return nil }
        return Self.calendar.date(from: DateComponents(year: y, month: m, day: d, hour: 12))
    }

    static func day(from date: Date) -> DocumentDate {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return .day(year: c.year!, month: c.month!, day: c.day!)
    }
}
