import Foundation

/// Holidays Ledge knows without calendar access. Dates that follow another calendar
/// (Islamic, Hebrew, Chinese) are worked out with Foundation's version of that calendar.
enum Holiday: String, CaseIterable, Identifiable {
    case newYear, lunarNewYear, valentines, stPatricks, easter, eidAlFitr, eidAlAdha
    case halloween, diwali, thanksgiving, hanukkah, christmas

    var id: String { rawValue }

    var name: String {
        switch self {
        case .newYear: "New Year"
        case .lunarNewYear: "Lunar New Year"
        case .valentines: "Valentine's Day"
        case .stPatricks: "St. Patrick's Day"
        case .easter: "Easter"
        case .eidAlFitr: "Eid al-Fitr"
        case .eidAlAdha: "Eid al-Adha"
        case .halloween: "Halloween"
        case .diwali: "Diwali"
        case .thanksgiving: "Thanksgiving (US)"
        case .hanukkah: "Hanukkah"
        case .christmas: "Christmas"
        }
    }

    /// Days before the holiday that its lights come on.
    var leadDays: Int {
        switch self {
        case .christmas: 10
        case .newYear: 5
        case .lunarNewYear, .halloween: 3
        case .valentines, .stPatricks, .hanukkah: 1
        default: 2
        }
    }

    /// Days the holiday lasts, counting the first.
    var length: Int {
        switch self {
        case .hanukkah: 8
        case .lunarNewYear, .eidAlFitr, .eidAlAdha: 3
        case .christmas, .newYear, .easter, .diwali: 2
        default: 1
        }
    }

    /// Whether the holiday starts on this day.
    func starts(on day: Date) -> Bool {
        let gregorian = Self.gregorian
        let date = gregorian.dateComponents([.year, .month, .day, .weekday, .weekdayOrdinal], from: day)
        func isDate(_ month: Int, _ dayOfMonth: Int) -> Bool { date.month == month && date.day == dayOfMonth }
        func isDate(_ month: Int, _ dayOfMonth: Int, in calendar: Calendar) -> Bool {
            let other = calendar.dateComponents([.month, .day], from: day)
            return other.month == month && other.day == dayOfMonth && other.isLeapMonth != true
        }
        switch self {
        case .newYear: return isDate(1, 1)
        case .valentines: return isDate(2, 14)
        case .stPatricks: return isDate(3, 17)
        case .halloween: return isDate(10, 31)
        case .christmas: return isDate(12, 25)
        case .thanksgiving: return date.month == 11 && date.weekday == 5 && date.weekdayOrdinal == 4
        case .easter:
            let easter = Self.easter(year: date.year ?? 0)
            return isDate(easter.month, easter.day)
        case .diwali:
            guard let diwali = Self.diwaliDates[date.year ?? 0] else { return false }
            return isDate(diwali.month, diwali.day)
        case .lunarNewYear: return isDate(1, 1, in: Self.chinese)
        case .eidAlFitr: return isDate(10, 1, in: Self.islamic)
        case .eidAlAdha: return isDate(12, 10, in: Self.islamic)
        case .hanukkah: return isDate(3, 25, in: Self.hebrew)
        }
    }

    /// Days until the holiday (0 while it's on), or nil when it isn't near `date`.
    func distance(from date: Date) -> Int? {
        let today = Self.noon(of: date)
        for offset in -(length - 1)...leadDays where starts(on: Self.day(today, plus: offset)) {
            return max(offset, 0)
        }
        return nil
    }

    /// First day of the current or next occurrence.
    func nextDate(from date: Date) -> Date? {
        let today = Self.noon(of: date)
        for offset in -(length - 1)...400 {
            let day = Self.day(today, plus: offset)
            if starts(on: day) { return day }
        }
        return nil
    }

    /// The holiday to celebrate now: one that's on wins over one coming up, then the nearest,
    /// then the shorter one (Christmas Day during Hanukkah).
    static func near(_ date: Date, excluding hidden: Set<Holiday> = []) -> Holiday? {
        allCases
            .filter { !hidden.contains($0) }
            .compactMap { holiday in holiday.distance(from: date).map { (holiday, $0) } }
            .min { ($0.1, $0.0.length) < ($1.1, $1.0.length) }?
            .0
    }

    // MARK: - Calendars

    private static let gregorian = Calendar(identifier: .gregorian)
    private static let islamic = Calendar(identifier: .islamicUmmAlQura)
    private static let hebrew = Calendar(identifier: .hebrew)
    private static let chinese: Calendar = {
        var calendar = Calendar(identifier: .chinese)
        calendar.timeZone = TimeZone.current
        return calendar
    }()

    /// Midday keeps day arithmetic clear of daylight-saving changes.
    private static func noon(of date: Date) -> Date {
        gregorian.date(bySettingHour: 12, minute: 0, second: 0, of: date) ?? date
    }

    private static func day(_ date: Date, plus days: Int) -> Date {
        gregorian.date(byAdding: .day, value: days, to: date) ?? date
    }

    /// Western Easter Sunday (anonymous Gregorian algorithm).
    private static func easter(year: Int) -> (month: Int, day: Int) {
        let a = year % 19, b = year / 100, c = year % 100
        let d = b / 4, e = b % 4, f = (b + 8) / 25, g = (b - f + 1) / 3
        let h = (19 * a + b - d - g + 15) % 30
        let i = c / 4, k = c % 4
        let l = (32 + 2 * e + 2 * i - h - k) % 7
        let m = (a + 11 * h + 22 * l) / 451
        let n = h + l - 7 * m + 114
        return (n / 31, n % 31 + 1)
    }

    /// macOS 14 has no Hindu calendar, so Diwali's dates are listed.
    private static let diwaliDates: [Int: (month: Int, day: Int)] = [
        2026: (11, 8), 2027: (10, 29), 2028: (10, 17), 2029: (11, 5), 2030: (10, 26),
        2031: (11, 14), 2032: (11, 2), 2033: (10, 22), 2034: (11, 10), 2035: (10, 30),
    ]
}
