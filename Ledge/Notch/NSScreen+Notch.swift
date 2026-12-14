import AppKit

extension NSScreen {
    /// True for built-in displays with a camera housing (MacBook Pro 2021+, MacBook Air M2+).
    var hasNotch: Bool {
        safeAreaInsets.top > 0
    }

    /// Size of the physical notch. On displays without one, returns a menu-bar-height pill
    /// so the app still has something to hover over.
    var notchSize: CGSize {
        if hasNotch,
           let left = auxiliaryTopLeftArea?.width,
           let right = auxiliaryTopRightArea?.width {
            return CGSize(width: frame.width - left - right, height: safeAreaInsets.top)
        }
        let menuBarHeight = max(frame.maxY - visibleFrame.maxY, 24)
        return CGSize(width: 180, height: menuBarHeight)
    }

    /// The screen the notch UI should live on: the notched one if present, otherwise the main screen.
    static var notchScreen: NSScreen? {
        screens.first(where: \.hasNotch) ?? main
    }
}
