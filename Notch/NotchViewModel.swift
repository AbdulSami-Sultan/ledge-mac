import SwiftUI

@MainActor
final class NotchViewModel: ObservableObject {
    enum Tab: String, CaseIterable, Identifiable {
        case home
        case shelf

        var id: String { rawValue }

        var symbol: String {
            switch self {
            case .home: "house.fill"
            case .shelf: "tray.full.fill"
            }
        }

        var title: String {
            switch self {
            case .home: "Home"
            case .shelf: "Shelf"
            }
        }
    }

    @Published var isExpanded = false
    @Published var tab: Tab = .home
    @Published var notchSize = CGSize(width: 185, height: 32)

    /// Size of the opened panel (the black area), in points.
    let expandedSize = CGSize(width: 600, height: 200)

    let battery = BatteryMonitor()
    let shelf = ShelfStore()
}
