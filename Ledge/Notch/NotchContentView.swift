import SwiftUI

/// Root view hosted in the panel. Draws the black notch shape and, when open, the widgets.
struct NotchContentView: View {
    @ObservedObject var model: NotchViewModel

    private var topRadius: CGFloat { model.isExpanded ? 14 : 6 }
    private var bottomRadius: CGFloat { model.isExpanded ? 32 : 10 }

    private var size: CGSize {
        if model.isExpanded { return model.expandedSize }
        // Hover peek: swell a little wider and drop a few points below the housing.
        let peek: CGFloat = model.isPeeking ? 1 : 0
        return CGSize(
            width: model.closedWidth + topRadius * 2 + 16 * peek,
            height: model.notchSize.height + model.activityMessageHeight + 5 * peek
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
                    VStack(spacing: 0) {
                        sideContent {
                            ActivityLeadingView(activity: activity)
                        } trailing: {
                            ActivityTrailingView(activity: activity)
                        }
                        if let message = activity.message {
                            Text(message)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(.red)
                                .frame(height: model.activityMessageHeight, alignment: .top)
                                .transition(.opacity)
                        }
                    }
                    .id("alert")
                } else if let live = model.liveActivity {
                    sideContent {
                        LiveLeadingView(live: live, media: model.media, timer: model.timer, speed: model.speed)
                    } trailing: {
                        LiveTrailingView(live: live, timer: model.timer, speed: model.speed)
                    }
                    .id(live)
                }
            }
            .clipShape(shape)
            .background(alignment: .top) {
                AmbientLightLayer(model: model, ambient: model.ambient, notch: size)
            }
            .overlay(alignment: .bottom) {
                if model.showsChargingGlow && !model.isExpanded {
                    ChargingGlow(width: size.width)
                        .offset(y: 3)
                        .transition(.opacity)
                }
            }
            .shadow(color: .black.opacity(model.isExpanded ? 0.45 : 0), radius: 14, y: 6)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .environment(\.colorScheme, .dark)
    }

    /// Lays out content on either side of the camera housing in the closed notch.
    private func sideContent<Leading: View, Trailing: View>(
        @ViewBuilder leading: () -> Leading,
        @ViewBuilder trailing: () -> Trailing
    ) -> some View {
        HStack(spacing: 0) {
            leading()
                .frame(width: model.activitySideWidth)
            Spacer(minLength: model.notchSize.width)
            trailing()
                .frame(width: model.activitySideWidth)
        }
        .frame(height: model.notchSize.height)
        .padding(.horizontal, topRadius + (model.isPeeking ? 8 : 0))
        .transition(.asymmetric(
            insertion: .opacity.combined(with: .scale(scale: 0.6)).animation(.spring(response: 0.4, dampingFraction: 0.7).delay(0.05)),
            removal: .opacity.animation(.easeIn(duration: 0.12))
        ))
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
                Button {
                    SettingsWindowController.shared?.show()
                } label: {
                    Image(systemName: "gearshape.fill")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.55))
                        .frame(width: 26, height: 22)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Ledge Settings")
                .padding(.leading, 4)
            }
            .frame(height: model.notchSize.height)

            Group {
                if model.isChoosingDrop {
                    DropChooserView(model: model)
                } else {
                    switch model.tab {
                    case .home:
                        HomeView(calendar: model.calendar)
                    case .media:
                        MediaView(media: model.media)
                    case .tools:
                        ToolsView(timer: model.timer, clipboard: model.clipboard)
                    case .convert:
                        ConvertView(converter: model.converter)
                    case .storage:
                        StorageView(storage: model.storage)
                    case .speed:
                        SpeedTestView(speed: model.speed)
                    case .shelf:
                        ShelfView(store: model.shelf)
                    }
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
