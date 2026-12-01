import Foundation

/// The document's date (Asiakirjan tiedot): as exact as it is known. Stored as an ISO-style
/// string that keeps the precision ("1987-03-14", "2022-07", "2001"), shown and written into
/// the PDF in Finnish form ("14.3.1987", "heinäkuu 2022", "2001"). A date that can't be read
/// is kept as it was typed. Pure, unit tested.
enum DocumentDate: Equatable {
    case none
    case day(year: Int, month: Int, day: Int)
    case month(year: Int, month: Int)
    case year(Int)
    /// Typed before dates were picked, in a form that couldn't be read.
    case text(String)

    enum Precision: String, CaseIterable {
        case day, month, year, none
    }

    /// Reads a stored date: the ISO forms, and the free text typed before ("14.3.1987",
    /// "7/2022", "7.2022", "2001"). Anything else is kept as text.
    init(stored: String) {
        let s = stored.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { self = .none; return }
        func ints(_ parts: [Substring]) -> [Int]? {
            let numbers = parts.compactMap { Int($0) }
            return numbers.count == parts.count ? numbers : nil
        }
        let dashed = s.split(separator: "-", omittingEmptySubsequences: false)
        let dotted = s.split(separator: ".", omittingEmptySubsequences: false)
        let slashed = s.split(separator: "/", omittingEmptySubsequences: false)
        if let n = ints([Substring(s)]), s.count == 4 {
            self = Self.valid(.year(n[0])) ?? .text(s)
        } else if dashed.count == 2, dashed[0].count == 4, let n = ints(dashed) {
            self = Self.valid(.month(year: n[0], month: n[1])) ?? .text(s)
        } else if dashed.count == 3, dashed[0].count == 4, let n = ints(dashed) {
            self = Self.valid(.day(year: n[0], month: n[1], day: n[2])) ?? .text(s)
        } else if dotted.count == 3, dotted[2].count == 4, let n = ints(dotted) {
            self = Self.valid(.day(year: n[2], month: n[1], day: n[0])) ?? .text(s)
        } else if dotted.count == 2, dotted[1].count == 4, let n = ints(dotted) {
            self = Self.valid(.month(year: n[1], month: n[0])) ?? .text(s)
        } else if slashed.count == 2, slashed[1].count == 4, let n = ints(slashed) {
            self = Self.valid(.month(year: n[1], month: n[0])) ?? .text(s)
        } else {
            self = .text(s)
        }
    }

    /// The date if it's a real one (a month 1–12, a day that month has).
    private static func valid(_ date: DocumentDate) -> DocumentDate? {
        switch date {
        case .year(let y): return (1...9999).contains(y) ? date : nil
        case .month(let y, let m): return (1...9999).contains(y) && (1...12).contains(m) ? date : nil
        case .day(let y, let m, let d):
            var c = DateComponents()
            c.year = y; c.month = m; c.day = d
            return (1...9999).contains(y) && c.isValidDate(in: calendar) ? date : nil
        default: return date
        }
    }

    static var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }

    /// The stored form: "1987-03-14", "2022-07", "2001", "" (or the text as it was).
    var stored: String {
        switch self {
        case .none: return ""
        case .day(let y, let m, let d): return String(format: "%04d-%02d-%02d", y, m, d)
        case .month(let y, let m): return String(format: "%04d-%02d", y, m)
        case .year(let y): return String(format: "%04d", y)
        case .text(let s): return s
        }
    }

    /// The Finnish form: "14.3.1987", "heinäkuu 2022", "2001".
    var finnish: String {
        switch self {
        case .none: return ""
        case .day(let y, let m, let d): return "\(d).\(m).\(y)"
        case .month(let y, let m): return "\(Self.finnishMonths[m - 1]) \(y)"
        case .year(let y): return "\(y)"
        case .text(let s): return s
        }
    }

    static let finnishMonths = ["tammikuu", "helmikuu", "maaliskuu", "huhtikuu", "toukokuu", "kesäkuu",
                                "heinäkuu", "elokuu", "syyskuu", "lokakuu", "marraskuu", "joulukuu"]

    /// How exact it is; text that couldn't be read has none.
    var precision: Precision {
        switch self {
        case .day: .day
        case .month: .month
        case .year: .year
        case .none, .text: .none
        }
    }

    var year: Int? {
        switch self {
        case .day(let y, _, _), .month(let y, _), .year(let y): y
        default: nil
        }
    }

    var month: Int? {
        switch self {
        case .day(_, let m, _), .month(_, let m): m
        default: nil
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
