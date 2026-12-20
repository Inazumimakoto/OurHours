import CoreText
import Foundation
import OurHoursWidgetShared
import SwiftUI
import UIKit
import WidgetKit

private enum WidgetFont {
    static let regularName = OHText("ZenMaruGothic-Regular", "PingFangTC-Regular")
    static let mediumName = OHText("ZenMaruGothic-Medium", "PingFangTC-Medium")
    static let boldName = OHText("ZenMaruGothic-Bold", "PingFangTC-Semibold")

    static let registerOnce: Void = {
        for name in [regularName, mediumName, boldName] {
            if let url = Bundle.main.url(forResource: name, withExtension: "ttf") {
                CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
            }
        }
    }()

    static func regular(_ size: CGFloat, relativeTo style: Font.TextStyle = .body) -> Font {
        _ = registerOnce
        return .custom(regularName, size: size, relativeTo: style)
    }

    static func medium(_ size: CGFloat, relativeTo style: Font.TextStyle = .body) -> Font {
        _ = registerOnce
        return .custom(mediumName, size: size, relativeTo: style)
    }

    static func bold(_ size: CGFloat, relativeTo style: Font.TextStyle = .body) -> Font {
        _ = registerOnce
        return .custom(boldName, size: size, relativeTo: style)
    }
}

@main
struct OurHoursWidgetBundle: WidgetBundle {
    init() {
        _ = WidgetFont.registerOnce
    }

    var body: some Widget {
        OurHoursStatusWidget()
    }
}

struct OurHoursStatusWidget: Widget {
    let kind = "OurHoursStatusWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: StatusTimelineProvider()) { entry in
            StatusWidgetView(entry: entry)
        }
        .configurationDisplayName("OurHours")
        .description(OHText("ふたりで過ごした時間やカレンダーを表示します。", "顯示兩人的相處時間和行事曆。"))
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular, .accessoryInline])
        .contentMarginsDisabled()
    }
}

private struct StatusEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSharedSnapshot?
    let pairMascotImage: UIImage?
    let localMascotImage: UIImage?
    let partnerMascotImage: UIImage?

    static let placeholder = StatusEntry(
        date: WidgetSharedSnapshot.placeholder.generatedAt,
        snapshot: .placeholder,
        pairMascotImage: nil,
        localMascotImage: nil,
        partnerMascotImage: nil
    )

    static func load(date: Date, snapshot: WidgetSharedSnapshot?) -> StatusEntry {
        let pairData = WidgetSnapshotStore.loadPairMascotImage() ?? snapshot?.pairMascotPNG
        let containerImages: (local: Data?, partner: Data?) = pairData == nil
            ? WidgetSnapshotStore.loadMascotImages()
            : (local: nil, partner: nil)
        let localData = containerImages.local ?? snapshot?.localMascotPNG
        let partnerData = containerImages.partner ?? snapshot?.partnerMascotPNG
        return StatusEntry(
            date: date,
            snapshot: snapshot,
            pairMascotImage: pairData.flatMap(UIImage.init(data:)),
            localMascotImage: localData.flatMap(UIImage.init(data:)),
            partnerMascotImage: partnerData.flatMap(UIImage.init(data:))
        )
    }
}

private struct StatusTimelineProvider: TimelineProvider {
    func placeholder(in context: Context) -> StatusEntry { .placeholder }

    func getSnapshot(in context: Context, completion: @escaping (StatusEntry) -> Void) {
        if let snapshot = WidgetSnapshotStore.load() {
            completion(StatusEntry.load(date: .now, snapshot: snapshot))
        } else {
            completion(.placeholder)
        }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<StatusEntry>) -> Void) {
        let now = Date.now
        let snapshot = WidgetSnapshotStore.load()
        let nextRefresh: Date
        if snapshot?.isTogetherNow == true {
            nextRefresh = now.addingTimeInterval(15 * 60)
        } else {
            let hourFromNow = now.addingTimeInterval(60 * 60)
            let midnight = Calendar.autoupdatingCurrent.dateInterval(of: .day, for: now)?.end ?? hourFromNow
            nextRefresh = min(midnight, hourFromNow)
        }
        completion(Timeline(entries: [StatusEntry.load(date: now, snapshot: snapshot)], policy: .after(nextRefresh)))
    }
}

private struct StatusWidgetView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var renderingMode
    let entry: StatusEntry

    private var isHomeScreen: Bool { family == .systemSmall || family == .systemMedium }
    private var usesPastelColors: Bool { isHomeScreen && renderingMode == .fullColor }
    private var ink: Color { usesPastelColors ? Color(red: 0.14, green: 0.16, blue: 0.28) : .primary }
    private var muted: Color { usesPastelColors ? Color(red: 0.14, green: 0.16, blue: 0.28).opacity(0.68) : .secondary }
    private var accent: Color { usesPastelColors ? Color(red: 0.88, green: 0.38, blue: 0.54) : .accentColor }

    var body: some View {
        Group {
            if let snapshot = entry.snapshot, snapshot.isPlusActive {
                if snapshot.isPaired {
                    pairedContent(snapshot)
                } else {
                    unpairedContent(snapshot)
                }
            } else {
                lockedContent
            }
        }
        .padding(isHomeScreen ? EdgeInsets(top: 9, leading: 11, bottom: 9, trailing: 11) : EdgeInsets())
        .foregroundStyle(ink)
        .containerBackground(for: .widget) {
            if isHomeScreen {
                widgetSkyBackground
            } else {
                Color.clear
            }
        }
        .widgetURL(entry.snapshot?.isPlusActive == true ? WidgetDeepLink.homeURL : WidgetDeepLink.plusWidgetURL)
    }

    private var widgetSkyBackground: some View {
        let together = entry.snapshot?.isPlusActive == true && entry.snapshot?.isTogetherNow == true
        let colors = together
            ? [
                Color(red: 1.00, green: 0.894, blue: 0.812),
                Color(red: 0.988, green: 0.910, blue: 0.847),
                Color(red: 0.973, green: 0.910, blue: 0.949)
            ]
            : [
                Color(red: 0.729, green: 0.796, blue: 1.00),
                Color(red: 0.808, green: 0.843, blue: 0.980),
                Color(red: 0.875, green: 0.847, blue: 0.980)
            ]
        return ZStack {
            LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
            RadialGradient(
                colors: [Color.white.opacity(0.55), .clear],
                center: .topTrailing,
                startRadius: 0,
                endRadius: 155
            )
        }
    }

    @ViewBuilder
    private var lockedContent: some View {
        let localRaw = entry.snapshot?.localBubbleColorRaw ?? "skyBlue"
        let isPaired = entry.snapshot?.isPaired ?? true
        let partnerRaw = isPaired ? entry.snapshot?.partnerBubbleColorRaw : nil
        switch family {
        case .accessoryInline:
            Label("OurHours Plus", systemImage: "lock.fill")
                .font(WidgetFont.bold(13))
        case .accessoryCircular:
            circularBadge {
                Image(systemName: "lock.fill")
                    .font(.system(size: 16, weight: .semibold))
                Text("Plus")
                    .font(WidgetFont.bold(10))
            }
            .accessibilityLabel(OHText("OurHours Plus でウィジェットを有効化", "升級 OurHours Plus 即可使用小工具"))
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 3) {
                Label("OurHours Plus", systemImage: "lock.fill")
                    .font(WidgetFont.bold(14))
                Text(OHText("Plusで解放", "升級 Plus 解鎖"))
                    .font(WidgetFont.medium(11.5))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        case .systemMedium:
            HStack(spacing: 12) {
                teaserBubbles(local: localRaw, partner: partnerRaw, isPaired: isPaired, size: 78)
                    .frame(maxWidth: 152, maxHeight: 122)
                teaserMessage
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        default:
            VStack(alignment: .leading, spacing: 4) {
                teaserBubbles(local: localRaw, partner: partnerRaw, isPaired: isPaired, size: 72)
                    .frame(maxWidth: .infinity, maxHeight: 96, alignment: .center)
                teaserMessage
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
    }

    private func teaserBubbles(local: String, partner: String?, isPaired: Bool, size: CGFloat) -> some View {
        WidgetBubbleMascotPair(
            local: local,
            partner: partner,
            isPaired: isPaired,
            pairImage: entry.pairMascotImage,
            localImage: entry.localMascotImage,
            partnerImage: entry.partnerMascotImage,
            isTogether: true,
            size: size
        )
        .overlay(alignment: .topTrailing) {
            Image(systemName: "crown.fill")
                .font(.system(size: min(17, size * 0.23), weight: .bold))
                .foregroundStyle(usesPastelColors ? Color(red: 0.88, green: 0.56, blue: 0.12) : .primary)
                .padding(5)
                .background(Color.white.opacity(0.92), in: Circle())
                .shadow(color: ink.opacity(0.10), radius: 3, y: 1)
                .offset(x: 2, y: 2)
        }
        .accessibilityHidden(true)
    }

    private var teaserMessage: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(OHText("OurHours Plus で\nウィジェットを有効化", "升級 OurHours Plus\n即可使用小工具"))
                .font(WidgetFont.bold(family == .systemMedium ? 14.5 : 12.5))
                .lineLimit(2)
                .minimumScaleFactor(0.75)
            Text(family == .systemMedium ? OHText("タップしてPlusプランを見る", "點一下查看 Plus 方案") : OHText("タップして有効化", "點一下啟用"))
                .font(WidgetFont.bold(11))
                .foregroundStyle(accent)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
    }

    @ViewBuilder
    private func unpairedContent(_ snapshot: WidgetSharedSnapshot?) -> some View {
        let localRaw = snapshot?.localBubbleColorRaw ?? "skyBlue"
        switch family {
        case .accessoryInline:
            Label(OHText("ペアをつなぐと表示されます", "完成配對後即可顯示"), systemImage: "person.2")
                .font(WidgetFont.bold(13))
        case .accessoryCircular:
            circularBadge {
                Image(systemName: "person.2")
                    .font(.system(size: 20, weight: .semibold))
            }
            .accessibilityLabel(OHText("ペアをつなぐと表示されます", "完成配對後即可顯示"))
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 2) {
                Text("OurHours")
                    .font(WidgetFont.bold(14))
                Text(OHText("ペアをつなぐと表示されます", "完成配對後即可顯示"))
                    .font(WidgetFont.medium(11.5))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        case .systemMedium:
            HStack(spacing: 14) {
                WidgetBubbleMascotPair(
                    local: localRaw,
                    partner: nil,
                    isPaired: false,
                    pairImage: entry.pairMascotImage,
                    localImage: entry.localMascotImage,
                    partnerImage: nil,
                    isTogether: false,
                    size: 92
                )
                .frame(maxWidth: 132, maxHeight: 118)
                .accessibilityHidden(true)
                Text(OHText("ペアをつなぐと\nここにふたりが表示されます", "完成配對後\n兩人就會出現在這裡"))
                    .font(WidgetFont.bold(14.5))
                    .minimumScaleFactor(0.75)
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        default:
            VStack(alignment: .leading, spacing: 4) {
                WidgetBubbleMascotPair(
                    local: localRaw,
                    partner: nil,
                    isPaired: false,
                    pairImage: entry.pairMascotImage,
                    localImage: entry.localMascotImage,
                    partnerImage: nil,
                    isTogether: false,
                    size: 84
                )
                .frame(maxWidth: .infinity, maxHeight: 96, alignment: .center)
                .accessibilityHidden(true)
                Text(OHText("ペアをつなぐと\nここに表示されます", "完成配對後\n就會顯示在這裡"))
                    .font(WidgetFont.bold(12.5))
                    .minimumScaleFactor(0.75)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder
    private func pairedContent(_ snapshot: WidgetSharedSnapshot) -> some View {
        let status = StatusDisplay(snapshot: snapshot, date: entry.date)
        switch family {
        case .systemMedium:
            GeometryReader { geo in
                let leftWidth = max(136, geo.size.width * 0.48)
                let bubbleSize = min(84, max(62, leftWidth / 1.78))
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 1) {
                        WidgetBubbleMascotPair(
                            local: snapshot.localBubbleColorRaw,
                            partner: snapshot.partnerBubbleColorRaw,
                            isPaired: true,
                            pairImage: entry.pairMascotImage,
                            localImage: entry.localMascotImage,
                            partnerImage: entry.partnerMascotImage,
                            isTogether: snapshot.isTogetherNow,
                            size: bubbleSize
                        )
                        .frame(maxWidth: .infinity, maxHeight: max(92, geo.size.height - 34), alignment: .center)
                        .padding(.horizontal, -4)
                        .accessibilityHidden(true)

                        Spacer(minLength: 0)

                        HStack(spacing: 4) {
                            Text(status.partnerName)
                                .font(WidgetFont.bold(12.5))
                                .lineLimit(1)
                                .minimumScaleFactor(0.70)
                            Spacer(minLength: 0)
                            Text(OHText("今月 \(status.monthlyDuration)", "本月 \(status.monthlyDuration)"))
                                .font(WidgetFont.medium(10))
                                .foregroundStyle(muted)
                                .lineLimit(1)
                                .minimumScaleFactor(0.70)
                        }

                        togetherStatus(status, compact: false)
                            .font(WidgetFont.bold(10.5))
                    }
                    .frame(width: leftWidth)
                    .frame(maxHeight: .infinity, alignment: .leading)

                    Rectangle()
                        .fill(ink.opacity(0.12))
                        .frame(width: 1)
                        .padding(.vertical, 4)
                        .accessibilityHidden(true)

                    WidgetMonthlyCalendarView(
                        date: entry.date,
                        snapshot: snapshot,
                        ink: ink,
                        muted: muted,
                        usesPastelColors: usesPastelColors
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        case .accessoryCircular:
            circularBadge {
                if snapshot.isTogetherNow {
                    Image(systemName: "heart.fill")
                        .font(.system(size: 20, weight: .semibold))
                        .widgetAccentable()
                    Text(OHText("一緒", "在一起"))
                        .font(WidgetFont.bold(10))
                } else if let days = status.daysTogether {
                    Text(days.formatted())
                        .font(WidgetFont.bold(20))
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                    Text(OHText("日目", "天"))
                        .font(WidgetFont.bold(10))
                } else {
                    Image(systemName: "heart")
                        .font(.system(size: 19, weight: .semibold))
                    Text(status.monthlyHours)
                        .font(WidgetFont.bold(10))
                }
            }
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 2) {
                Text(status.partnerName)
                    .font(WidgetFont.bold(14.5))
                if snapshot.isTogetherNow || status.daysTogether != nil {
                    togetherStatus(status, compact: true)
                        .font(WidgetFont.bold(12))
                }
                if let plan = status.nextPlan {
                    Label(plan.title, systemImage: plan.symbolName)
                        .font(WidgetFont.medium(11))
                } else {
                    Text(OHText("今月 \(status.monthlyDuration)", "本月 \(status.monthlyDuration)"))
                        .font(WidgetFont.medium(11))
                }
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
        case .accessoryInline:
            if snapshot.isTogetherNow {
                Label(OHText("\(status.partnerName)と一緒にいます", "現在和\(status.partnerName)在一起"), systemImage: "heart.fill")
                    .font(WidgetFont.bold(13))
            } else if let days = status.daysTogether {
                Text(OHText("\(status.partnerName)と\(days)日目 · 今月\(status.monthlyHours)", "和\(status.partnerName)交往第 \(days) 天 · 本月 \(status.monthlyHours)"))
                    .font(WidgetFont.bold(13))
            } else {
                Text(OHText("今月 \(status.monthlyDuration)", "本月 \(status.monthlyDuration)"))
                    .font(WidgetFont.bold(13))
            }
        default:
            GeometryReader { geo in
                VStack(alignment: .leading, spacing: 1) {
                    WidgetBubbleMascotPair(
                        local: snapshot.localBubbleColorRaw,
                        partner: snapshot.partnerBubbleColorRaw,
                        isPaired: true,
                        pairImage: entry.pairMascotImage,
                        localImage: entry.localMascotImage,
                        partnerImage: entry.partnerMascotImage,
                        isTogether: snapshot.isTogetherNow,
                        size: 62
                    )
                    .frame(maxWidth: .infinity, maxHeight: max(96, geo.size.height - 35), alignment: .center)
                    .padding(.horizontal, -4)
                    .padding(.top, -2)
                    .accessibilityHidden(true)

                    Spacer(minLength: 0)

                    Text(status.partnerName)
                        .font(WidgetFont.bold(13.5))
                        .lineLimit(1)
                        .minimumScaleFactor(0.72)

                    HStack(spacing: 4) {
                        togetherStatus(status, compact: true)
                            .font(WidgetFont.bold(10.5))
                        Spacer(minLength: 2)
                        Text(OHText("今月 \(status.monthlyDuration)", "本月 \(status.monthlyDuration)"))
                            .font(WidgetFont.medium(9.5))
                            .foregroundStyle(muted)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            }
        }
    }

    @ViewBuilder
    private func togetherStatus(_ status: StatusDisplay, compact: Bool) -> some View {
        if status.snapshot.isTogetherNow {
            HStack(spacing: 4) {
                Image(systemName: "heart.fill")
                    .foregroundStyle(accent)
                    .widgetAccentable()
                    .accessibilityHidden(true)
                if let start = status.snapshot.activeSessionStartDate {
                    Text(start, style: .timer)
                        .monospacedDigit()
                        .lineLimit(1)
                        .accessibilityLabel(OHText("一緒に過ごしている時間", "目前的相處時間"))
                } else {
                    Text(OHText("一緒にいます", "現在在一起"))
                }
            }
            .padding(.vertical, isHomeScreen ? 3 : 0)
            .padding(.horizontal, isHomeScreen ? 8 : 0)
            .background {
                if isHomeScreen {
                    Capsule().fill(Color.white.opacity(usesPastelColors ? 0.80 : 0.16))
                }
            }
        } else if let days = status.daysTogether {
            Text(OHText("一緒に \(days)日目", "交往第 \(days) 天"))
                .lineLimit(OHTraditionalChinese ? 1 : nil)
                .minimumScaleFactor(OHTraditionalChinese ? 0.75 : 1)
                .foregroundStyle(compact ? muted : ink.opacity(0.84))
                .padding(.vertical, (!compact && isHomeScreen) ? 2.5 : 0)
                .padding(.horizontal, (!compact && isHomeScreen) ? 8 : 0)
                .background {
                    if !compact && isHomeScreen {
                        Capsule().fill(Color.white.opacity(usesPastelColors ? 0.72 : 0.14))
                    }
                }
        }
    }

    private func circularBadge<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        ZStack {
            AccessoryWidgetBackground()
            VStack(spacing: 2, content: content)
                .padding(5)
        }
    }
}

private struct WidgetMonthlyCalendarView: View {
    let date: Date
    let snapshot: WidgetSharedSnapshot
    let ink: Color
    let muted: Color
    let usesPastelColors: Bool

    private let weekdayHeaders = ["日", OHText("月", "一"), OHText("火", "二"), OHText("水", "三"), OHText("木", "四"), OHText("金", "五"), OHText("土", "六")]

    private var gregorian: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = .autoupdatingCurrent
        return cal
    }

    var body: some View {
        let cal = gregorian
        let comps = cal.dateComponents([.year, .month], from: date)
        let year = comps.year ?? 2026
        let month = comps.month ?? 1
        let firstDate = cal.date(from: DateComponents(year: year, month: month, day: 1)) ?? date
        let daysInMonth = cal.range(of: .day, in: .month, for: firstDate)?.count ?? 30
        let leadingBlanks = cal.component(.weekday, from: firstDate) - 1
        let totalSlots = leadingBlanks + daysInMonth
        let rowCount = max(5, Int(ceil(Double(totalSlots) / 7.0)))

        let isSnapshotMonth = (snapshot.calendarYear == year && snapshot.calendarMonth == month)
        let daysByNumber: [Int: WidgetCalendarDay] = isSnapshotMonth
            ? Dictionary(uniqueKeysWithValues: snapshot.monthlyCalendarDays.map { ($0.day, $0) })
            : [:]
        let metDaysCount = isSnapshotMonth ? snapshot.monthlyMetDays : 0

        VStack(spacing: 2.5) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(OHText("\(month)月", "\(month) 月"))
                    .font(WidgetFont.bold(11.5))
                    .foregroundStyle(ink)
                Spacer(minLength: 0)
                if metDaysCount > 0 {
                    Text(OHText("\(metDaysCount)日", "\(metDaysCount) 天"))
                        .font(WidgetFont.bold(10))
                        .foregroundStyle(muted)
                }
            }

            HStack(spacing: 0) {
                ForEach(weekdayHeaders, id: \.self) { label in
                    Text(label)
                        .font(WidgetFont.bold(8))
                        .foregroundStyle(ink.opacity(0.62))
                        .frame(maxWidth: .infinity)
                }
            }

            GeometryReader { geo in
                let colWidth = max(14, geo.size.width / 7.0)
                let rowHeight = max(14, geo.size.height / CGFloat(rowCount))
                VStack(spacing: 0) {
                    ForEach(0..<rowCount, id: \.self) { row in
                        weekRow(
                            row: row,
                            leadingBlanks: leadingBlanks,
                            daysInMonth: daysInMonth,
                            colWidth: colWidth,
                            rowHeight: rowHeight,
                            daysByNumber: daysByNumber
                        )
                        .frame(height: rowHeight)
                    }
                }
            }
        }
    }

    private func weekRow(
        row: Int,
        leadingBlanks: Int,
        daysInMonth: Int,
        colWidth: CGFloat,
        rowHeight: CGFloat,
        daysByNumber: [Int: WidgetCalendarDay]
    ) -> some View {
        let baseBubbleSize = min(colWidth, rowHeight)
        return ZStack {
            // Layer 1: Soap bubbles ONLY on days we met
            HStack(spacing: 0) {
                ForEach(0..<7, id: \.self) { col in
                    let slot = row * 7 + col
                    let day = slot - leadingBlanks + 1
                    if (1...daysInMonth).contains(day), let info = daysByNumber[day] {
                        let connectedPrev = col > 0 && isConnected(day - 1, to: day, daysByNumber: daysByNumber)
                        let connectedNext = col < 6 && isConnected(day, to: day + 1, daysByNumber: daysByNumber)
                        let hasLeadingWrap = info.continuesFromPreviousDay && (col == 0 || day == 1)
                        let hasTrailingWrap = info.continuesToNextDay && (col == 6 || day == daysInMonth)

                        ZStack {
                            if !connectedPrev {
                                if connectedNext {
                                    let span: Int = {
                                        var count = 1
                                        var cursor = day
                                        while (col + count) < 7 && isConnected(cursor, to: cursor + 1, daysByNumber: daysByNumber) {
                                            count += 1
                                            cursor += 1
                                        }
                                        return count
                                    }()
                                    let pillHeight = max(14.5, baseBubbleSize * 0.94)
                                    let pillWidth = colWidth * CGFloat(span - 1) + pillHeight
                                    WidgetSoapBubbleBadge(
                                        isTogether: snapshot.isTogetherNow,
                                        usesPastelColors: usesPastelColors,
                                        isCapsule: true,
                                        seed: Double(day) * 0.61 + Double(snapshot.calendarMonth),
                                        wobbleScale: 1.05
                                    )
                                    .frame(width: pillWidth, height: pillHeight)
                                    .offset(x: colWidth * CGFloat(span - 1) * 0.5)
                                } else {
                                    let scale: CGFloat = switch info.intensityRaw {
                                    case 3: 1.06
                                    case 2: 0.94
                                    default: 0.82
                                    }
                                    let diameter = max(13.5, baseBubbleSize * scale)
                                    WidgetSoapBubbleBadge(
                                        isTogether: snapshot.isTogetherNow,
                                        usesPastelColors: usesPastelColors,
                                        isCapsule: false,
                                        seed: Double(day) * 0.73 + Double(snapshot.calendarMonth),
                                        wobbleScale: info.intensityRaw == 3 ? 1.15 : 0.95
                                    )
                                    .frame(width: diameter, height: diameter)
                                }
                            }

                            if hasLeadingWrap {
                                WidgetSoapBubbleBadge(
                                    isTogether: snapshot.isTogetherNow,
                                    usesPastelColors: usesPastelColors,
                                    isCapsule: false,
                                    seed: Double(day),
                                    wobbleScale: 0.45
                                )
                                .frame(width: 5.5, height: 5.5)
                                .offset(x: -colWidth * 0.44, y: -1)
                            }
                            if hasTrailingWrap {
                                WidgetSoapBubbleBadge(
                                    isTogether: snapshot.isTogetherNow,
                                    usesPastelColors: usesPastelColors,
                                    isCapsule: false,
                                    seed: Double(day) + 0.5,
                                    wobbleScale: 0.45
                                )
                                .frame(width: 5.5, height: 5.5)
                                .offset(x: colWidth * 0.44, y: -1)
                            }
                        }
                        .frame(width: colWidth, height: rowHeight)
                    } else {
                        Color.clear.frame(width: colWidth, height: rowHeight)
                    }
                }
            }
            .allowsHitTesting(false)

            // Layer 2: Date numerals (non-met days stay very subtle and clean)
            HStack(spacing: 0) {
                ForEach(0..<7, id: \.self) { col in
                    let slot = row * 7 + col
                    let day = slot - leadingBlanks + 1
                    if (1...daysInMonth).contains(day) {
                        let met = daysByNumber[day] != nil
                        Text("\(day)")
                            .font(met ? WidgetFont.bold(9.5) : WidgetFont.regular(8.5))
                            .foregroundStyle(met ? ink : (usesPastelColors ? ink.opacity(0.15) : Color.secondary.opacity(0.32)))
                            .monospacedDigit()
                            .frame(width: colWidth, height: rowHeight)
                    } else {
                        Color.clear.frame(width: colWidth, height: rowHeight)
                    }
                }
            }
        }
    }

    private func isConnected(_ lhsDay: Int, to rhsDay: Int, daysByNumber: [Int: WidgetCalendarDay]) -> Bool {
        guard let lhs = daysByNumber[lhsDay], let rhs = daysByNumber[rhsDay] else { return false }
        return lhs.continuesToNextDay && rhs.continuesFromPreviousDay
    }
}

private struct WidgetOrganicBubbleShape: Shape {
    let isCapsule: Bool
    let seed: Double
    let ampScale: Double

    func path(in rect: CGRect) -> Path {
        let minDim = min(rect.width, rect.height)
        guard minDim > 3 else { return Path() }

        let inset = min(1.8, minDim * 0.11)
        let rRect = rect.insetBy(dx: inset, dy: inset)
        guard rRect.width > 1.5, rRect.height > 1.5 else { return Path() }

        let r = min(rRect.width, rRect.height) * 0.5
        let topBottomStraight = isCapsule ? max(0, rRect.width - 2.0 * r) : 0
        let leftRightStraight = isCapsule ? max(0, rRect.height - 2.0 * r) : 0
        let quarterArc = 0.5 * .pi * r

        let s1 = topBottomStraight
        let s2 = s1 + quarterArc
        let s3 = s2 + leftRightStraight
        let s4 = s3 + quarterArc
        let s5 = s4 + topBottomStraight
        let s6 = s5 + quarterArc
        let s7 = s6 + leftRightStraight
        let totalLen = max(1.0, s7 + quarterArc)

        let steps = 36
        var points: [CGPoint] = []
        points.reserveCapacity(steps)

        for i in 0..<steps {
            let s = (Double(i) / Double(steps)) * totalLen
            let base: CGPoint
            let normal: CGVector

            if s < s1 {
                let t = s / max(1e-6, topBottomStraight)
                base = CGPoint(x: rRect.minX + r + CGFloat(t) * topBottomStraight, y: rRect.minY)
                normal = CGVector(dx: 0, dy: -1)
            } else if s < s2 {
                let t = (s - s1) / max(1e-6, quarterArc)
                let angle = -Double.pi * 0.5 + t * (Double.pi * 0.5)
                base = CGPoint(
                    x: rRect.maxX - r + CGFloat(cos(angle)) * r,
                    y: rRect.minY + r + CGFloat(sin(angle)) * r
                )
                normal = CGVector(dx: cos(angle), dy: sin(angle))
            } else if s < s3 {
                let t = (s - s2) / max(1e-6, leftRightStraight)
                base = CGPoint(x: rRect.maxX, y: rRect.minY + r + CGFloat(t) * leftRightStraight)
                normal = CGVector(dx: 1, dy: 0)
            } else if s < s4 {
                let t = (s - s3) / max(1e-6, quarterArc)
                let angle = t * (Double.pi * 0.5)
                base = CGPoint(
                    x: rRect.maxX - r + CGFloat(cos(angle)) * r,
                    y: rRect.maxY - r + CGFloat(sin(angle)) * r
                )
                normal = CGVector(dx: cos(angle), dy: sin(angle))
            } else if s < s5 {
                let t = (s - s4) / max(1e-6, topBottomStraight)
                base = CGPoint(x: rRect.maxX - r - CGFloat(t) * topBottomStraight, y: rRect.maxY)
                normal = CGVector(dx: 0, dy: 1)
            } else if s < s6 {
                let t = (s - s5) / max(1e-6, quarterArc)
                let angle = Double.pi * 0.5 + t * (Double.pi * 0.5)
                base = CGPoint(
                    x: rRect.minX + r + CGFloat(cos(angle)) * r,
                    y: rRect.maxY - r + CGFloat(sin(angle)) * r
                )
                normal = CGVector(dx: cos(angle), dy: sin(angle))
            } else if s < s7 {
                let t = (s - s6) / max(1e-6, leftRightStraight)
                base = CGPoint(x: rRect.minX, y: rRect.maxY - r - CGFloat(t) * leftRightStraight)
                normal = CGVector(dx: -1, dy: 0)
            } else {
                let t = (s - s7) / max(1e-6, quarterArc)
                let angle = Double.pi + t * (Double.pi * 0.5)
                base = CGPoint(
                    x: rRect.minX + r + CGFloat(cos(angle)) * r,
                    y: rRect.minY + r + CGFloat(sin(angle)) * r
                )
                normal = CGVector(dx: cos(angle), dy: sin(angle))
            }

            let theta = (Double(i) / Double(steps)) * 2.0 * .pi
            let wave = 1.15 * sin(3.0 * theta + seed)
                + 0.78 * cos(5.0 * theta - seed * 1.3)
                + 0.45 * sin(7.0 * theta + seed * 0.7)
            let maxAmp = min(2.3 * ampScale, Double(minDim) * 0.145)
            let amp = maxAmp * (wave / 2.38)

            points.append(CGPoint(
                x: base.x + normal.dx * CGFloat(amp),
                y: base.y + normal.dy * CGFloat(amp)
            ))
        }

        var path = Path()
        guard let last = points.last, let first = points.first else { return path }
        path.move(to: CGPoint(x: (last.x + first.x) * 0.5, y: (last.y + first.y) * 0.5))
        for i in points.indices {
            let cur = points[i]
            let next = points[(i + 1) % points.count]
            let mid = CGPoint(x: (cur.x + next.x) * 0.5, y: (cur.y + next.y) * 0.5)
            path.addQuadCurve(to: mid, control: cur)
        }
        path.closeSubpath()
        return path
    }
}

private struct WidgetSoapBubbleBadge: View {
    let isTogether: Bool
    let usesPastelColors: Bool
    let isCapsule: Bool
    var seed: Double = 1.0
    var wobbleScale: Double = 1.0

    var body: some View {
        Canvas { context, size in
            let minDim = min(size.width, size.height)
            guard minDim > 3 else { return }

            let shapePath = WidgetOrganicBubbleShape(
                isCapsule: isCapsule,
                seed: seed,
                ampScale: wobbleScale
            )
            .path(in: CGRect(origin: .zero, size: size))

            let shadowInk = usesPastelColors ? Color(red: 0.14, green: 0.16, blue: 0.28) : Color.primary
            var shadowCtx = context
            shadowCtx.translateBy(x: 0, y: 1.2)
            shadowCtx.stroke(
                shapePath,
                with: .color(shadowInk.opacity(0.055)),
                style: StrokeStyle(lineWidth: 1.8, lineJoin: .round)
            )

            let pastelTint = isTogether
                ? Color(red: 1.0, green: 0.86, blue: 0.94)
                : Color(red: 0.80, green: 0.90, blue: 1.0)
            let fillShading: GraphicsContext.Shading = .linearGradient(
                Gradient(colors: usesPastelColors
                    ? [
                        Color.white.opacity(0.56),
                        Color.white.opacity(0.24),
                        pastelTint.opacity(0.40)
                    ]
                    : [
                        Color.primary.opacity(0.20),
                        Color.primary.opacity(0.10)
                    ]
                ),
                startPoint: .zero,
                endPoint: CGPoint(x: size.width, y: size.height)
            )
            context.fill(shapePath, with: fillShading)

            let drift = sin(seed * 0.65) * 0.08
            let iridescentShading: GraphicsContext.Shading = .linearGradient(
                Gradient(colors: usesPastelColors
                    ? [
                        Color.white.opacity(0.95),
                        Color(red: 0.56, green: 0.90, blue: 1.0, opacity: 0.88),
                        Color(red: 1.0, green: 0.72, blue: 0.90, opacity: 0.88),
                        Color(red: 0.76, green: 0.82, blue: 1.0, opacity: 0.88),
                        Color(red: 1.0, green: 0.92, blue: 0.74, opacity: 0.85),
                        Color.white.opacity(0.94)
                    ]
                    : [
                        Color.primary.opacity(0.68),
                        Color.primary.opacity(0.36)
                    ]
                ),
                startPoint: CGPoint(x: size.width * (0.05 + drift), y: size.height * 0.05),
                endPoint: CGPoint(x: size.width * (0.95 - drift), y: size.height * 0.95)
            )

            var inner = context
            inner.clip(to: shapePath)
            inner.opacity = 0.18
            inner.stroke(shapePath, with: iridescentShading, style: StrokeStyle(lineWidth: 3.2, lineJoin: .round))
            inner.opacity = 0.28
            inner.stroke(shapePath, with: iridescentShading, style: StrokeStyle(lineWidth: 1.9, lineJoin: .round))
            inner.opacity = 1.0

            drawSpeculars(in: &inner, size: size)

            var rimHalo = context
            rimHalo.opacity = 0.18
            rimHalo.stroke(shapePath, with: iridescentShading, style: StrokeStyle(lineWidth: 3.6, lineJoin: .round))
            rimHalo.opacity = 0.32
            rimHalo.stroke(shapePath, with: iridescentShading, style: StrokeStyle(lineWidth: 2.2, lineJoin: .round))

            context.stroke(
                shapePath,
                with: iridescentShading,
                style: StrokeStyle(lineWidth: 1.35, lineJoin: .round)
            )

            let whiteKiss: GraphicsContext.Shading = .linearGradient(
                Gradient(colors: [Color.white.opacity(usesPastelColors ? 0.88 : 0.45), .clear]),
                startPoint: .zero,
                endPoint: CGPoint(x: size.width * 0.55, y: size.height * 0.55)
            )
            context.stroke(shapePath, with: whiteKiss, style: StrokeStyle(lineWidth: 0.85, lineJoin: .round))
        }
        .shadow(
            color: usesPastelColors ? Color(red: 1.0, green: 0.93, blue: 0.75).opacity(0.65) : .clear,
            radius: 2
        )
    }

    private func drawSpeculars(in context: inout GraphicsContext, size: CGSize) {
        let minDim = min(size.width, size.height)
        guard minDim >= 9 else { return }

        let inset = min(1.8, minDim * 0.11)
        let innerW = max(2, size.width - inset * 2)
        let innerH = max(2, size.height - inset * 2)
        let r = min(innerW, innerH) * 0.5
        let hr = max(1.5, r - min(3.2, minDim * 0.17))

        if !isCapsule || size.width <= size.height * 1.25 {
            let center = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
            let primaryArc = arcPath(center: center, radius: hr, startDeg: 206, endDeg: 262)
            let coreWidth = max(0.85, min(1.6, r * 0.12))
            context.stroke(primaryArc, with: .color(.white.opacity(0.32)), style: StrokeStyle(lineWidth: coreWidth * 2.2, lineCap: .round))
            context.stroke(primaryArc, with: .color(.white.opacity(0.88)), style: StrokeStyle(lineWidth: coreWidth, lineCap: .round))

            let dotRad = 184.0 * .pi / 180.0
            let dotD = max(1.5, min(2.6, r * 0.15))
            let dotPos = CGPoint(x: center.x + CGFloat(cos(dotRad)) * hr, y: center.y + CGFloat(sin(dotRad)) * hr)
            context.fill(
                Path(ellipseIn: CGRect(x: dotPos.x - dotD * 0.5, y: dotPos.y - dotD * 0.5, width: dotD, height: dotD)),
                with: .color(.white.opacity(0.88))
            )

            let bounceArc = arcPath(center: center, radius: hr, startDeg: 24, endDeg: 68)
            context.stroke(bounceArc, with: .color(.white.opacity(0.34)), style: StrokeStyle(lineWidth: coreWidth, lineCap: .round))
        } else {
            let tlCenter = CGPoint(x: inset + r, y: inset + r)
            let straightTail = min(size.width * 0.28, max(8, r * 1.15))
            var topPath = arcPath(center: tlCenter, radius: hr, startDeg: 196, endDeg: 270)
            topPath.addLine(to: CGPoint(x: tlCenter.x + straightTail, y: tlCenter.y - hr))
            context.stroke(topPath, with: .color(.white.opacity(0.30)), style: StrokeStyle(lineWidth: 2.4, lineCap: .round))
            context.stroke(topPath, with: .color(.white.opacity(0.88)), style: StrokeStyle(lineWidth: 1.25, lineCap: .round))

            let brCenter = CGPoint(x: size.width - inset - r, y: size.height - inset - r)
            let brArc = arcPath(center: brCenter, radius: hr, startDeg: 14, endDeg: 82)
            context.stroke(brArc, with: .color(.white.opacity(0.32)), style: StrokeStyle(lineWidth: 1.15, lineCap: .round))
        }
    }

    private func arcPath(center: CGPoint, radius: CGFloat, startDeg: Double, endDeg: Double) -> Path {
        var path = Path()
        path.addArc(
            center: center,
            radius: radius,
            startAngle: .degrees(startDeg),
            endAngle: .degrees(endDeg),
            clockwise: false
        )
        return path
    }
}

private struct StatusDisplay {
    let snapshot: WidgetSharedSnapshot
    let date: Date

    private var localPlanCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .autoupdatingCurrent
        return calendar
    }

    var partnerName: String { snapshot.partnerName.isEmpty ? OHText("パートナー", "另一半") : snapshot.partnerName }

    var daysTogether: Int? {
        let calendar = localPlanCalendar
        let daysElapsed = calendar.dateComponents(
            [.day], from: calendar.startOfDay(for: snapshot.generatedAt), to: calendar.startOfDay(for: date)
        ).day ?? 0
        return snapshot.daysTogether.map { $0 + max(0, daysElapsed) }
    }

    private var isSnapshotMonth: Bool {
        Calendar.autoupdatingCurrent.isDate(date, equalTo: snapshot.generatedAt, toGranularity: .month)
    }

    var monthlyMetDays: Int { isSnapshotMonth ? snapshot.monthlyMetDays : 0 }
    private var monthlySeconds: TimeInterval { isSnapshotMonth ? snapshot.monthlySeconds : 0 }
    var monthlyHours: String { "\(wholeMinutes(monthlySeconds) / 60)h" }
    var lifetimeDuration: String { durationText(snapshot.lifetimeSeconds) }
    var monthlyDuration: String { durationText(monthlySeconds) }

    var nextPlan: (title: String, symbolName: String, countdown: String)? {
        guard let plan = snapshot.nextPlan else { return nil }
        let calendar = localPlanCalendar
        let today = calendar.startOfDay(for: date)
        guard let start = day(from: plan.startDayKey, calendar: calendar),
              let end = day(from: plan.endDayKey, calendar: calendar), end >= today else { return nil }
        let days = calendar.dateComponents([.day], from: today, to: start).day ?? 0
        return (plan.title, plan.symbolName, days <= 0 ? OHText("今日", "今天") : OHText("あと\(days)日", "還有 \(days) 天"))
    }

    private func day(from key: String, calendar: Calendar) -> Date? {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3,
              let date = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])) else {
            return nil
        }
        return calendar.startOfDay(for: date)
    }

    private func wholeMinutes(_ seconds: TimeInterval) -> Int {
        Int(max(0, seconds) / 60)
    }

    private func durationText(_ seconds: TimeInterval) -> String {
        let minutes = wholeMinutes(seconds)
        let (hours, remainder) = minutes.quotientAndRemainder(dividingBy: 60)
        if hours == 0 { return "\(remainder)m" }
        if remainder == 0 { return "\(hours)h" }
        return "\(hours)h \(remainder)m"
    }
}

private struct WidgetBubbleMascotPair: View {
    let local: String
    let partner: String?
    var isPaired: Bool = true
    var pairImage: UIImage? = nil
    var localImage: UIImage? = nil
    var partnerImage: UIImage? = nil
    var isTogether: Bool = true
    let size: CGFloat

    private var extentSize: CGFloat { size * 1.44 }

    var body: some View {
        Group {
            if let pairImage {
                Image(uiImage: pairImage)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
            } else {
                fallbackScene
            }
        }
        .widgetAccentable()
    }

    @ViewBuilder
    private var fallbackScene: some View {
        let unit = size / 128.0
        ZStack {
            Circle()
                .fill(
                    RadialGradient(
                        colors: [Color(red: 1.0, green: 0.965, blue: 0.90), .clear],
                        center: .center,
                        startRadius: 18 * unit,
                        endRadius: 122 * unit
                    )
                )
                .frame(width: 244 * unit, height: 244 * unit)
                .opacity((isPaired && isTogether) ? 0.85 : 0)
                .frame(width: size, height: size)

            if isPaired {
                singleMascot(image: localImage, colorRaw: local, happyEyes: false)
                    .rotationEffect(.degrees(isTogether ? -9 : 7))
                    .offset(x: -(isTogether ? 32 : 56) * unit, y: -(isTogether ? 9 : 40) * unit)

                singleMascot(image: partnerImage, colorRaw: partner, happyEyes: true)
                    .rotationEffect(.degrees(isTogether ? 9 : -7))
                    .offset(x: (isTogether ? 32 : 56) * unit, y: (isTogether ? 9 : 40) * unit)
            } else {
                singleMascot(image: localImage, colorRaw: local, happyEyes: false)
            }
        }
    }

    @ViewBuilder
    private func singleMascot(image: UIImage?, colorRaw: String?, happyEyes: Bool) -> some View {
        if let image {
            Image(uiImage: image)
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .frame(width: extentSize, height: extentSize)
        } else {
            fallbackMascot(tint: colorRaw.map { color(for: $0) }, happyEyes: happyEyes)
                .frame(width: extentSize, height: extentSize)
        }
    }

    private static let bundledMascotImage: UIImage? = {
        guard let url = Bundle.main.url(forResource: "bubble_mascot", withExtension: "png") else {
            return nil
        }
        return UIImage(contentsOfFile: url.path)
    }()

    private func fallbackMascot(tint: Color?, happyEyes: Bool) -> some View {
        ZStack {
            if let tint {
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [.white.opacity(0.90), tint.opacity(0.84), tint.opacity(0.62)],
                            center: UnitPoint(x: 0.30, y: 0.28),
                            startRadius: 0,
                            endRadius: size * 0.72
                        )
                    )
                    .overlay {
                        Circle().strokeBorder(Color.white.opacity(0.90), lineWidth: max(1.4, size * 0.032))
                    }
                    .padding(size * 0.09)
            }

            if let base = Self.bundledMascotImage {
                Image(uiImage: base)
                    .resizable()
                    .scaledToFit()
                    .opacity(tint == nil ? 1.0 : 0.56)
            }

            if tint != nil {
                Circle()
                    .trim(from: 0.57, to: 0.72)
                    .stroke(
                        Color.white.opacity(0.76),
                        style: StrokeStyle(lineWidth: max(1.4, size * 0.030), lineCap: .round)
                    )
                    .padding(size * 0.145)
            }

            Canvas { context, canvasSize in
                let scale = min(canvasSize.width, canvasSize.height) / 128.0
                context.scaleBy(x: scale, y: scale)
                let faceInk = Color(red: 0.14, green: 0.16, blue: 0.28)
                for cx in [37.0, 91.0] {
                    let blush = Path(ellipseIn: CGRect(x: cx - 12, y: 64, width: 24, height: 15))
                    context.fill(
                        blush,
                        with: .radialGradient(
                            Gradient(colors: [.pink.opacity(0.34), .clear]),
                            center: CGPoint(x: cx, y: 71),
                            startRadius: 0,
                            endRadius: 12
                        )
                    )
                }
                if happyEyes {
                    for x in [46.0, 81.0] {
                        var arc = Path()
                        arc.move(to: CGPoint(x: x - 6, y: 61))
                        arc.addQuadCurve(to: CGPoint(x: x + 6, y: 61), control: CGPoint(x: x, y: 53))
                        context.stroke(arc, with: .color(faceInk), style: StrokeStyle(lineWidth: 2.8, lineCap: .round))
                    }
                } else {
                    for x in [46.0, 81.0] {
                        let eye = Path(roundedRect: CGRect(x: x - 4.4, y: 59 - 5.5, width: 8.8, height: 11.2), cornerSize: CGSize(width: 4.4, height: 4.4))
                        context.fill(eye, with: .color(faceInk))
                        context.fill(Path(ellipseIn: CGRect(x: x - 2.3, y: 59 - 3.7, width: 3.2, height: 3.2)), with: .color(.white.opacity(0.95)))
                        context.fill(Path(ellipseIn: CGRect(x: x + 0.6, y: 59 + 1.0, width: 1.7, height: 1.7)), with: .color(.white.opacity(0.85)))
                    }
                }
                var mouth = Path()
                mouth.move(to: CGPoint(x: 57.5, y: 72.5))
                mouth.addQuadCurve(to: CGPoint(x: 70.5, y: 72.5), control: CGPoint(x: 64, y: 79.5))
                context.stroke(mouth, with: .color(faceInk), style: StrokeStyle(lineWidth: 2.8, lineCap: .round))
            }
        }
        .frame(width: size, height: size)
        .shadow(color: (tint ?? Color(red: 0.56, green: 0.76, blue: 0.96)).opacity(0.26), radius: size * 0.12, y: size * 0.04)
    }

    private func color(for rawValue: String) -> Color {
        switch rawValue {
        case "clear": Color(red: 0.74, green: 0.86, blue: 0.99)
        case "skyBlue": Color(red: 0.42, green: 0.76, blue: 1.00)
        case "sakuraPink": Color(red: 1.00, green: 0.66, blue: 0.82)
        case "lavender": Color(red: 0.72, green: 0.60, blue: 0.98)
        case "mint": Color(red: 0.38, green: 0.88, blue: 0.74)
        case "honeyYellow": Color(red: 1.00, green: 0.82, blue: 0.38)
        case "coral": Color(red: 1.00, green: 0.58, blue: 0.50)
        case "peachCream": Color(red: 1.00, green: 0.74, blue: 0.60)
        case "matcha": Color(red: 0.54, green: 0.78, blue: 0.42)
        case "sodaPop": Color(red: 0.34, green: 0.86, blue: 0.98)
        case "berryRose": Color(red: 0.92, green: 0.38, blue: 0.64)
        case "sunsetGlow": Color(red: 1.00, green: 0.58, blue: 0.54)
        case "oceanDeep": Color(red: 0.28, green: 0.64, blue: 0.94)
        case "moonlight": Color(red: 0.48, green: 0.54, blue: 0.92)
        case "champagneGold": Color(red: 0.96, green: 0.80, blue: 0.40)
        case "auroraPrism": Color(red: 0.54, green: 0.88, blue: 1.00)
        case "snowCrystal": Color(red: 0.86, green: 0.93, blue: 1.00)
        case "santaRuby": Color(red: 0.92, green: 0.34, blue: 0.42)
        case "chocoMocha": Color(red: 0.72, green: 0.52, blue: 0.40)
        case "crimsonDawn": Color(red: 0.96, green: 0.42, blue: 0.48)
        case "easterPastel": Color(red: 0.98, green: 0.76, blue: 0.90)
        case "milkyWay": Color(red: 0.40, green: 0.50, blue: 0.88)
        case "passportBlue": Color(red: 0.34, green: 0.58, blue: 0.90)
        case "dreamyAurora": Color(red: 0.64, green: 0.80, blue: 0.99)
        case "roseQuartz": Color(red: 0.99, green: 0.70, blue: 0.80)
        case "midnightGalaxy": Color(red: 0.40, green: 0.36, blue: 0.74)
        case "pearlIridescent": Color(red: 0.88, green: 0.90, blue: 0.98)
        default: Color(red: 0.42, green: 0.76, blue: 1.00)
        }
    }
}
