import SwiftUI

/// Part of the day, by the clock (no location needed).
enum DayPhase: String, CaseIterable, Identifiable {
    case morning, day, evening, night

    var id: String { rawValue }
    var name: String { rawValue.capitalized }

    init(at date: Date) {
        switch Calendar.current.component(.hour, from: date) {
        case 5..<9: self = .morning
        case 9..<17: self = .day
        case 17..<21: self = .evening
        default: self = .night
        }
    }
}

/// What the lights around the idle notch look like.
enum AmbientScene: Hashable {
    case holiday(Holiday)
    /// A holiday found in the user's own holiday calendar, by name.
    case calendarHoliday(String)
    case time(DayPhase)

    enum Style {
        /// Soft backlight that breathes slowly.
        case glow
        /// Backlight with twinkling sparks below the notch.
        case sparkles
        /// A string of coloured bulbs hanging under the notch.
        case bulbs
    }

    var name: String {
        switch self {
        case .holiday(let holiday): holiday.name
        case .calendarHoliday(let title): title
        case .time(let phase): phase.name
        }
    }

    var style: Style {
        switch self {
        case .holiday(.christmas): .bulbs
        case .holiday(.valentines), .holiday(.easter), .holiday(.stPatricks), .holiday(.thanksgiving), .holiday(.halloween): .glow
        case .holiday, .calendarHoliday: .sparkles
        case .time: .glow
        }
    }

    /// Colours from the left edge of the notch to the right.
    var colors: [Color] {
        func rgb(_ hex: UInt32) -> Color {
            Color(.sRGB, red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
        }
        switch self {
        case .holiday(let holiday):
            switch holiday {
            case .newYear: return [0xFFD35C, 0xFFF3C4, 0x9FC8FF, 0xFFD35C].map(rgb)
            case .lunarNewYear: return [0xFF3B30, 0xFFC53D, 0xFF3B30].map(rgb)
            case .valentines: return [0xFF4F81, 0xFF9EB8, 0xFF2D55].map(rgb)
            case .stPatricks: return [0x2ECC71, 0xA8E063, 0x1FA35B].map(rgb)
            case .easter: return [0xFFC8DD, 0xFFF1A8, 0xBDE8C9, 0xC7B8FF].map(rgb)
            case .eidAlFitr, .eidAlAdha: return [0x2ED3A2, 0xFFE08A, 0x2ED3A2].map(rgb)
            case .halloween: return [0xFF7A1A, 0x8E44FF, 0xFF7A1A].map(rgb)
            case .diwali: return [0xFF9933, 0xFFD54A, 0xFF4F9A, 0xFF9933].map(rgb)
            case .thanksgiving: return [0xE07B39, 0xF2B84B, 0xB5522B].map(rgb)
            case .hanukkah: return [0x3D7BFF, 0xE8F1FF, 0x3D7BFF].map(rgb)
            case .christmas: return [0xFF453A, 0x32D74B, 0xFFD60A, 0x4DA3FF].map(rgb)
            }
        case .calendarHoliday: return [0xFFB84D, 0xFF6FA3, 0x8F9BFF].map(rgb)
        case .time(let phase):
            switch phase {
            case .morning: return [0xFF9E80, 0xFFC46B, 0xFF9DB0].map(rgb)
            case .day: return [0x8FD3FF, 0xDDF3FF, 0x8FD3FF].map(rgb)
            case .evening: return [0xFF8A4C, 0xFFB55A, 0xE0607E].map(rgb)
            case .night: return [0x4B4FC4, 0x7A6BE0, 0x3558B8].map(rgb)
            }
        }
    }

    /// Dimmer at night and by day, brighter for celebrations.
    var strength: Double {
        switch self {
        case .holiday, .calendarHoliday: 1
        case .time(.night): 0.75
        case .time: 0.95
        }
    }

    /// Seconds for one breath; about a calm breathing pace, slower at night.
    var breath: Double {
        if case .time(.night) = self { return 10 }
        return 7
    }

    /// Scenes offered in Settings and by the debug flag.
    static let previews: [AmbientScene] = Holiday.allCases.map(AmbientScene.holiday) + DayPhase.allCases.map(AmbientScene.time)

    var previewID: String {
        switch self {
        case .holiday(let holiday): holiday.rawValue
        case .calendarHoliday: "calendar"
        case .time(let phase): phase.rawValue
        }
    }
}
