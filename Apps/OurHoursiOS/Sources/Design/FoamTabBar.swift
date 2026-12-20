import SwiftUI

enum FoamTab: CaseIterable { case home, calendar, gallery, map, couple }

struct FoamTabBar: View {
    @Binding var selected: FoamTab
    let isTogether: Bool
    let onBurst: (CGFloat) -> Void

    @State private var pressDateByTab: [FoamTab: Date] = [:]

    var body: some View {
        HStack(spacing: 0) {
            ForEach(FoamTab.allCases, id: \.self) { tab in
                let active = selected == tab
                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    pressDateByTab[tab] = .now
                    withAnimation(.spring(response: 0.34, dampingFraction: 0.76)) { selected = tab }
                    onBurst(burstOrigin(for: tab))
                } label: {
                    VStack(spacing: 1) {
                        tabIcon(for: tab, active: active)
                            .scaleEffect(0.80)
                        Text(tabTitle(for: tab))
                            .font(FoamFont.bold(10, relativeTo: .caption2))
                            .lineLimit(1)
                            .minimumScaleFactor(0.70)
                            .foregroundStyle(active ? FoamTheme.ink.opacity(0.90) : FoamTheme.ink.opacity(0.54))
                    }
                    .padding(.horizontal, 4)
                    .padding(.vertical, 6)
                    .frame(minWidth: 50, minHeight: 48)
                    .scaleEffect(active ? 0.95 : 1.0)
                    .offset(y: active ? 1.5 : 0)
                    .background {
                        OrganicFoamPressedHollow(
                            active: active,
                            isTogether: isTogether,
                            seed: tabSeed(for: tab),
                            pressDate: pressDateByTab[tab] ?? .distantPast
                        )
                    }
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .offset(x: 0, y: 0)
                    .contentShape(Rectangle())
                }
                .buttonStyle(FoamTabSquishButtonStyle())
                .accessibilityAddTraits(active ? .isSelected : [])
            }
        }
        .padding(.horizontal, 8)
        .padding(.bottom, 6)
    }

    @ViewBuilder
    private func tabIcon(for tab: FoamTab, active: Bool) -> some View {
        switch tab {
        case .home: FoamHomeIcon(active: active)
        case .calendar: FoamCalendarIcon(active: active)
        case .gallery: FoamGalleryIcon(active: active)
        case .map: FoamMapIcon(active: active)
        case .couple: FoamCoupleIcon(active: active)
        }
    }

    private func tabTitle(for tab: FoamTab) -> String {
        switch tab {
        case .home: OHText("ホーム", "首頁")
        case .calendar: OHText("カレンダー", "行事曆")
        case .gallery: OHText("アルバム", "相簿")
        case .map: OHText("マップ", "地圖")
        case .couple: OHText("ふたり", "兩人")
        }
    }

    private func burstOrigin(for tab: FoamTab) -> CGFloat {
        switch tab {
        case .home: 0.10
        case .calendar: 0.30
        case .gallery: 0.50
        case .map: 0.70
        case .couple: 0.90
        }
    }

    private func tabSeed(for tab: FoamTab) -> Double {
        switch tab {
        case .home: 0.0
        case .calendar: 1.7
        case .gallery: 2.6
        case .map: 3.4
        case .couple: 4.3
        }
    }
}

/// Wobbling translucent Style A soap-bubble capsule well backed by the unified bubble renderer.
private struct OrganicFoamPressedHollow: View {
    let active: Bool
    let isTogether: Bool
    let seed: Double
    let pressDate: Date

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: reduceMotion || !active)) { timeline in
            let metrics = animationMetrics(at: timeline.date)
            SoapBubbleSurface(
                cornerStyle: .capsule,
                prominence: .vivid,
                isTogether: isTogether,
                seed: seed,
                wobbleScale: metrics.ampScale,
                externalPhase: metrics.phase,
                squish: metrics.squish
            )
        }
        .animation(.easeInOut(duration: 0.8), value: isTogether)
        .opacity(active ? 1 : 0)
        .scaleEffect(active ? 1 : 0.86)
        .animation(.spring(response: 0.34, dampingFraction: 0.76), value: active)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func animationMetrics(at date: Date) -> (phase: Double, ampScale: Double, squish: Double) {
        guard !reduceMotion else { return (0, 1.0, 0) }
        let t = date.timeIntervalSinceReferenceDate
        let elapsed = max(0, date.timeIntervalSince(pressDate))
        let impulse = exp(-elapsed * 2.1)
        let phase = t * 1.55 + (1.0 - impulse) * 1.6
        let ampScale = 1.25 + impulse * 1.15
        let squish = sin(elapsed * 13.0) * impulse * 0.032
        return (phase, ampScale, squish)
    }
}

private struct FoamTabSquishButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.94 : 1.0)
            .offset(y: configuration.isPressed ? 1.5 : 0)
            .animation(.spring(response: 0.24, dampingFraction: 0.65), value: configuration.isPressed)
    }
}

private struct TabBarScrollMetrics: Equatable {
    let offsetY: CGFloat
    let contentHeight: CGFloat
    let visibleHeight: CGFloat
}

private struct TabBarScrollCollapseModifier: ViewModifier {
    @Binding var isCollapsed: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var scrollAnchorY: CGFloat = 0
    @State private var lastScrollDirectionDown: Bool? = nil

    func body(content: Content) -> some View {
        content
            .onScrollGeometryChange(for: TabBarScrollMetrics.self) { geo in
                TabBarScrollMetrics(
                    offsetY: geo.contentOffset.y + geo.contentInsets.top,
                    contentHeight: geo.contentSize.height,
                    visibleHeight: geo.containerSize.height
                )
            } action: { oldValue, newValue in
                handleScrollMetricsChange(oldValue, newValue)
            }
    }

    private func handleScrollMetricsChange(_ old: TabBarScrollMetrics, _ new: TabBarScrollMetrics) {
        if new.contentHeight <= new.visibleHeight + 60 || new.offsetY <= 16 {
            scrollAnchorY = new.offsetY
            lastScrollDirectionDown = nil
            setCollapsed(false)
            return
        }
        // Ignore bottom overscroll bounce so dragging back up at the bottom edge does not jitter.
        if new.offsetY + new.visibleHeight >= new.contentHeight - 8 {
            return
        }
        let delta = new.offsetY - old.offsetY
        guard abs(delta) >= 0.5 else { return }
        let movingDown = delta > 0
        if lastScrollDirectionDown != movingDown {
            lastScrollDirectionDown = movingDown
            scrollAnchorY = old.offsetY
        }
        if movingDown {
            if new.offsetY > 40 && (new.offsetY - scrollAnchorY) > 28 && !isCollapsed {
                setCollapsed(true)
            }
        } else if (scrollAnchorY - new.offsetY) > 18 && isCollapsed {
            setCollapsed(false)
        }
    }

    private func setCollapsed(_ collapsed: Bool) {
        guard isCollapsed != collapsed else { return }
        if reduceMotion {
            isCollapsed = collapsed
        } else {
            withAnimation(.spring(response: 0.34, dampingFraction: 0.84)) {
                isCollapsed = collapsed
            }
        }
    }
}

extension View {
    func tabBarScrollCollapse(isCollapsed: Binding<Bool>) -> some View {
        modifier(TabBarScrollCollapseModifier(isCollapsed: isCollapsed))
    }
}
