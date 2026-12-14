import SwiftUI

/// Root view hosted in the panel. Draws the black notch shape and, when open, the widgets.
struct NotchContentView: View {
    @ObservedObject var model: NotchViewModel

    private var topRadius: CGFloat { model.isExpanded ? 14 : 6 }
    private var bottomRadius: CGFloat { model.isExpanded ? 32 : 10 }

    private var size: CGSize {
        if model.isExpanded { return model.expandedSize }
        let alertWidth = model.activity == nil ? 0 : model.activitySideWidth * 2
        return CGSize(
            width: model.notchSize.width + alertWidth + topRadius * 2,
            height: model.notchSize.height
        )
    }

    var body: some View {
        let shape = NotchShape(topRadius: topRadius, bottomRadius: bottomRadius)

        shape
            .fill(.black)
            .frame(width: size.width, height: size.height)
            .overlay(alignment: .top) {
                if model.isExpanded {
                    ExpandedNotchView(model: model)
                        .padding(.horizontal, topRadius + 16)
                        .padding(.bottom, 16)
                        .transition(.asymmetric(
                            insertion: .opacity.animation(.easeOut(duration: 0.22).delay(0.08)),
                            removal: .opacity.animation(.easeIn(duration: 0.08))
                        ))
                } else if let activity = model.activity {
                    HStack(spacing: 0) {
                        ActivityLeadingView(activity: activity)
                            .frame(width: model.activitySideWidth)
                        Spacer(minLength: model.notchSize.width)
                        ActivityTrailingView(activity: activity)
                            .frame(width: model.activitySideWidth)
                    }
                    .frame(height: model.notchSize.height)
                    .padding(.horizontal, topRadius)
                    .transition(.opacity.animation(.easeOut(duration: 0.2)))
                }
            }
            .clipShape(shape)
            .shadow(color: .black.opacity(model.isExpanded ? 0.45 : 0), radius: 14, y: 6)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .environment(\.colorScheme, .dark)
    }
}

/// Header with tabs (left of the notch) and status (right of the notch), then the active tab.
struct ExpandedNotchView: View {
    @ObservedObject var model: NotchViewModel

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 0) {
                HStack(spacing: 4) {
                    ForEach(NotchViewModel.Tab.allCases) { tab in
                        TabButton(tab: tab, isSelected: model.tab == tab) {
                            withAnimation(.snappy(duration: 0.2)) { model.tab = tab }
                        }
                    }
                }
                // Keep header content clear of the physical camera housing.
                Spacer(minLength: model.notchSize.width + 24)
                BatteryBadge(battery: model.battery)
            }
            .frame(height: model.notchSize.height)

            Group {
                switch model.tab {
                case .home:
                    HomeView(calendar: model.calendar)
                case .media:
                    MediaView(media: model.media)
                case .tools:
                    ToolsView(timer: model.timer, clipboard: model.clipboard)
                case .shelf:
                    ShelfView(store: model.shelf)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

private struct TabButton: View {
    let tab: NotchViewModel.Tab
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: tab.symbol)
                .font(.system(size: 12, weight: .semibold))
                .frame(width: 30, height: 22)
                .background(Capsule().fill(.white.opacity(isSelected ? 0.18 : 0)))
                .foregroundStyle(isSelected ? .white : .white.opacity(0.55))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help(tab.title)
    }
}
