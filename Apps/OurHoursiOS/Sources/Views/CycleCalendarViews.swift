import SwiftUI
import OurHoursCore

private let rose = Color(red: 0.88, green: 0.48, blue: 0.60)
private let lavender = Color(red: 0.68, green: 0.54, blue: 0.85)
private let pmsBlue = Color(red: 0.30, green: 0.58, blue: 0.92)
private let partnerPMSBlue = Color(red: 0.24, green: 0.66, blue: 0.82)

private extension CycleMark {
    var label: String {
        switch self {
        case .period: OHText("生理の記録", "經期紀錄")
        case .predictedPeriod: OHText("生理予定（目安）", "預估經期")
        case .manualPMS: OHText("ゆらぎの記録", "經前症狀紀錄")
        case .predictedPMS: OHText("ゆらぎ期（目安）", "預估出現經前症狀的期間")
        }
    }
}

extension AppModel {
    func cycleAccessibilityText(on date: Date) -> String? {
        let day = CalendarDateValue(date: date)
        let statuses = [(ownCycleForecast, OHText("あなた", "你")), (visiblePartnerCycleForecast, displayPartnerName)].compactMap { f, name -> String? in
            guard let f else { return nil }
            var labels = f.marks(on: day).map(\.label)
            if day == f.today && f.delayedDays > 0 { labels.append(OHText("予定より\(f.delayedDays)日経過", "比預計日期晚了 \(f.delayedDays) 天")) }
            guard !labels.isEmpty else { return nil }
            return (hasTwoCycleProfiles ? name + "、" : "") + labels.joined(separator: "、")
        }
        return statuses.isEmpty ? nil : statuses.joined(separator: "、")
    }

    var hasTwoCycleProfiles: Bool {
        ownCycleForecast?.hasRecords == true && visiblePartnerCycleForecast?.hasRecords == true
    }
}

private enum PeriodBandKind: Equatable {
    case recorded
    case predicted

    static func from(_ marks: [CycleMark]) -> Self? {
        if marks.contains(.period) { return .recorded }
        if marks.contains(.predictedPeriod) { return .predicted }
        return nil
    }
}

private enum PMSBandKind: Equatable {
    case manual
    case predicted

    static func from(_ marks: [CycleMark]) -> Self? {
        if marks.contains(.manualPMS) { return .manual }
        if marks.contains(.predictedPMS) { return .predicted }
        return nil
    }
}

private struct CycleRunMetrics {
    let span: Int
    let connectsLeading: Bool
    let connectsTrailing: Bool
    let extendsLeadingEdge: Bool
    let extendsTrailingEdge: Bool
}

struct CycleCalendarMark: View {
    @Environment(AppModel.self) private var model
    let day: CalendarDateValue
    let dayNumber: Int
    let col: Int
    let daysCount: Int
    let colWidth: CGFloat

    var body: some View {
        let own = model.ownCycleForecast
        let partner = model.visiblePartnerCycleForecast
        let twoProfiles = model.hasTwoCycleProfiles

        Color.clear
            .frame(maxWidth: .infinity)
            .frame(height: 52)
            .overlay {
                ZStack {
                    if let own {
                        periodRunView(for: own, color: rose, outer: false)
                        pmsRunView(for: own, color: pmsBlue, outer: false)
                    }
                    if let partner {
                        periodRunView(for: partner, color: twoProfiles ? lavender : rose, outer: twoProfiles)
                        pmsRunView(for: partner, color: twoProfiles ? partnerPMSBlue : pmsBlue, outer: twoProfiles)
                    }
                }
            }
            .accessibilityHidden(true)
    }

    @ViewBuilder
    private func periodRunView(for forecast: CycleForecastSnapshot, color: Color, outer: Bool) -> some View {
        if let kind = PeriodBandKind.from(forecast.marks(on: day)),
           let run = computeRun(matching: { d in PeriodBandKind.from(forecast.marks(on: d)) == kind }) {
            let height: CGFloat = outer ? 34 : 28
            let shape = continuousBandShape(run: run, height: height)
            let layout = bandLayout(run: run, height: height)

            Group {
                switch kind {
                case .recorded:
                    shape
                        .stroke(color.opacity(0.80), lineWidth: 1.7)
                case .predicted:
                    shape
                        .stroke(
                            color.opacity(0.72),
                            style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [4, 3])
                        )
                }
            }
            .frame(width: layout.width, height: height)
            .offset(x: layout.offsetX)
        }
    }

    @ViewBuilder
    private func pmsRunView(for forecast: CycleForecastSnapshot, color: Color, outer: Bool) -> some View {
        if PMSBandKind.from(forecast.marks(on: day)) != nil,
           let run = computeRun(matching: { d in PMSBandKind.from(forecast.marks(on: d)) != nil }) {
            let runDays = (0..<run.span).map { day.addingCycleDays($0) }
            let hasManual = runDays.contains { forecast.marks(on: $0).contains(.manualPMS) }
            let overlapsPeriod = runDays.contains { PeriodBandKind.from(forecast.marks(on: $0)) != nil }
            let height: CGFloat = outer ? (overlapsPeriod ? 38 : 34) : (overlapsPeriod ? 33 : 28)
            let shape = continuousBandShape(run: run, height: height)
            let layout = bandLayout(run: run, height: height)

            shape
                .stroke(
                    color.opacity(hasManual ? 0.84 : 0.62),
                    style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [3.2, 3.0])
                )
                .frame(width: layout.width, height: height)
                .offset(x: layout.offsetX)
        }
    }

    private func computeRun(matching predicate: (CalendarDateValue) -> Bool) -> CycleRunMetrics? {
        guard predicate(day) else { return nil }
        let prevDay = day.addingCycleDays(-1)
        let prevMatches = predicate(prevDay)
        // If the previous day in the same row already matches, the run's start cell draws the whole continuous band.
        if dayNumber > 1 && col > 0 && prevMatches {
            return nil
        }

        var span = 1
        while col + span < 7 && dayNumber + span <= daysCount && predicate(day.addingCycleDays(span)) {
            span += 1
        }

        let afterRunDay = day.addingCycleDays(span)
        let nextMatches = predicate(afterRunDay)
        let atRowStartBoundary = (col == 0 || dayNumber == 1)
        let atRowEndBoundary = (col + span - 1 == 6 || dayNumber + span - 1 == daysCount)

        return CycleRunMetrics(
            span: span,
            connectsLeading: prevMatches,
            connectsTrailing: nextMatches,
            extendsLeadingEdge: prevMatches && atRowStartBoundary,
            extendsTrailingEdge: nextMatches && atRowEndBoundary
        )
    }

    private func continuousBandShape(run: CycleRunMetrics, height: CGFloat) -> UnevenRoundedRectangle {
        let capRadius = height / 2
        let joinRadius: CGFloat = 4
        let left = run.connectsLeading ? joinRadius : capRadius
        let right = run.connectsTrailing ? joinRadius : capRadius
        return UnevenRoundedRectangle(
            topLeadingRadius: left,
            bottomLeadingRadius: left,
            bottomTrailingRadius: right,
            topTrailingRadius: right,
            style: .continuous
        )
    }

    private func bandLayout(run: CycleRunMetrics, height: CGFloat) -> (width: CGFloat, offsetX: CGFloat) {
        let baseWidth = colWidth * CGFloat(run.span - 1) + height
        let edgeExtend: CGFloat = min(5, max(2, (colWidth - height) * 0.28))
        let leadExtend: CGFloat = run.extendsLeadingEdge ? edgeExtend : 0
        let trailExtend: CGFloat = run.extendsTrailingEdge ? edgeExtend : 0
        let width = baseWidth + leadExtend + trailExtend
        let offsetX = colWidth * CGFloat(run.span - 1) * 0.5 + (trailExtend - leadExtend) * 0.5
        return (width, offsetX)
    }
}

struct CycleDayCard: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let day: CalendarDateValue
    @State private var isExpanded = false
    @State private var deleteID: UUID?

    var body: some View {
        let ownStatus = description(model.ownCycleForecast)
        let partnerStatus = description(model.visiblePartnerCycleForecast)
        if model.ownCycleForecast != nil || !partnerStatus.isEmpty {
            let summaryPreview = [ownStatus, partnerStatus].filter { !$0.isEmpty }.joined(separator: " / ")

            VStack(alignment: .leading, spacing: 0) {
                Button {
                    if reduceMotion {
                        isExpanded.toggle()
                    } else {
                        withAnimation(.spring(response: 0.32, dampingFraction: 0.82)) {
                            isExpanded.toggle()
                        }
                    }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "drop.circle")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(rose.opacity(0.82))
                        Text(OHText("周期メモ", "週期筆記"))
                            .font(FoamFont.bold(13.5, relativeTo: .subheadline))
                            .foregroundStyle(FoamTheme.ink.opacity(0.76))
                        if !isExpanded, !summaryPreview.isEmpty {
                            Text(summaryPreview)
                                .font(FoamFont.regular(12, relativeTo: .caption))
                                .foregroundStyle(FoamTheme.ink.opacity(0.54))
                                .lineLimit(1)
                        }
                        Spacer(minLength: 4)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 11.5, weight: .bold))
                            .foregroundStyle(FoamTheme.ink.opacity(0.45))
                            .rotationEffect(.degrees(isExpanded ? 180 : 0))
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 13)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(isExpanded ? OHText("周期メモを閉じる", "關閉週期筆記") : OHText("周期メモを開く", "開啟週期筆記"))

                if isExpanded {
                    VStack(spacing: 12) {
                        if let f = model.ownCycleForecast {
                            VStack(spacing: 10) {
                                if model.hasTwoCycleProfiles {
                                    Text(OHText("あなた", "你"))
                                        .font(FoamFont.bold(12, relativeTo: .caption))
                                        .foregroundStyle(FoamTheme.ink.opacity(0.68))
                                }
                                if !ownStatus.isEmpty {
                                    Text(ownStatus)
                                        .font(FoamFont.medium(13.5))
                                        .foregroundStyle(FoamTheme.ink.opacity(0.84))
                                        .multilineTextAlignment(.center)
                                }
                                if day <= f.today {
                                    actions(f)
                                }
                            }
                            .frame(maxWidth: .infinity)
                        }
                        if !partnerStatus.isEmpty {
                            VStack(spacing: 4) {
                                if model.hasTwoCycleProfiles {
                                    Text(model.displayPartnerName)
                                        .font(FoamFont.bold(12, relativeTo: .caption))
                                        .foregroundStyle(FoamTheme.ink.opacity(0.68))
                                }
                                Text(partnerStatus)
                                    .font(FoamFont.medium(13.5))
                                    .foregroundStyle(FoamTheme.ink.opacity(0.84))
                                    .multilineTextAlignment(.center)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.top, model.ownCycleForecast != nil ? 4 : 0)
                        }
                    }
                    .font(FoamFont.medium(14))
                    .foregroundStyle(FoamTheme.ink)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 16)
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }
            }
            .background {
                SoapBubbleSurface(
                    cornerStyle: .roundedRect(22),
                    prominence: .standard,
                    isTogether: model.isTogetherNow,
                    seed: 4.1,
                    animated: false
                )
                .opacity(isExpanded ? 1.0 : 0.86)
            }
            .confirmationDialog(OHText("この期間の記録を削除しますか？", "要刪除這段期間的紀錄嗎？"), isPresented: Binding(get: { deleteID != nil },
                set: { if !$0 { deleteID = nil } }), presenting: deleteID) { id in
                Button(OHText("削除する", "刪除"), role: .destructive) { model.updateCycle { $0.profile.deletePeriod(id: id) } }
            }
        }
    }

    private func description(_ f: CycleForecastSnapshot?) -> String {
        guard let f else { return "" }
        var parts = f.marks(on: day).map(\.label)
        if day == f.today && f.delayedDays > 0 { parts.append(OHText("予定より\(f.delayedDays)日経過", "比預計日期晚了 \(f.delayedDays) 天")) }
        return parts.joined(separator: OHText("・", "、"))
    }

    @ViewBuilder private func actions(_ forecast: CycleForecastSnapshot) -> some View {
        let previous = model.cycle.profile.periods.filter { $0.startDate <= day }.max { $0.startDate < $1.startDate }
        let onStart = previous?.startDate == day
        let within = previous.map { day <= ($0.endDate ?? $0.startDate.addingCycleDays(forecast.periodDays - 1)) } ?? false

        VStack(alignment: .center, spacing: 10) {
            if !onStart && !within {
                Button(OHText("この日から生理開始", "設為經期開始日")) {
                    model.updateCycle { $0.profile.startPeriod(on: day) }
                }
                .buttonStyle(FoamCardActionStyle(fullWidth: false))
            }
            if let previous {
                let nearStart = day >= previous.startDate
                    && day < previous.startDate.addingCycleDays(max(forecast.periodDays, 10))
                let canClose = previous.endDate == nil && forecast.ongoingStart == previous.startDate && nearStart
                let canCorrect = previous.endDate != day
                    && (nearStart || (previous.endDate != nil && within))
                if canClose || canCorrect {
                    Button(canClose ? OHText("この日で生理終了", "設為經期結束日") : OHText("この日で終了に変更", "將結束日改為這天")) {
                        model.updateCycle { $0.profile.setPeriodEnd(id: previous.id, endDate: day) }
                    }
                    .buttonStyle(FoamCardActionStyle(fullWidth: false))
                }
                if previous.endDate == day {
                    Button(OHText("終了日を取り消す", "取消設定結束日")) {
                        model.updateCycle { $0.profile.setPeriodEnd(id: previous.id, endDate: nil) }
                    }
                    .buttonStyle(FoamCardActionStyle(fullWidth: false))
                }
                if within || (previous.endDate == nil && nearStart) {
                    Button(onStart ? OHText("生理開始を取り消す", "取消設定經期開始日") : OHText("この期間の記録を削除", "刪除這段期間的紀錄")) { deleteID = previous.id }
                        .font(FoamFont.medium(12.5, relativeTo: .footnote))
                        .foregroundStyle(FoamTheme.ink.opacity(0.68))
                        .padding(.top, 2)
                }
            }

            Toggle(OHText("ゆらぎ（PMS）", "經前症候群（PMS）"), isOn: Binding(get: { model.cycle.profile.pmsDays.contains(day) },
                set: { _ in model.updateCycle { $0.profile.togglePMS(on: day) } }))
                .tint(pmsBlue)
                .padding(.top, 2)
        }
        .frame(maxWidth: .infinity)
    }
}

struct CyclePlanHint: View {
    @Environment(AppModel.self) private var model
    let start: Date
    let end: Date

    var body: some View {
        let range = CalendarDateValue(date: start)...CalendarDateValue(date: max(start, end))
        let rows = [(model.ownCycleForecast, OHText("あなた", "你")), (model.visiblePartnerCycleForecast, model.displayPartnerName)].compactMap { f, name -> String? in
            guard let marks = f?.marks(in: range), !marks.isEmpty else { return nil }
            let labels = marks.map(\.label)
            let owner = model.hasTwoCycleProfiles ? name + "：" : ""
            return OHText(
                (model.hasTwoCycleProfiles ? owner : "この日程は") + labels.joined(separator: "・") + "と重なります",
                owner + "這段行程與" + labels.joined(separator: "、") + "重疊"
            )
        }
        if !rows.isEmpty {
            Text(rows.joined(separator: "\n"))
                .font(FoamFont.medium(13)).foregroundStyle(FoamTheme.ink.opacity(0.78))
                .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                .background(rose.opacity(0.10), in: RoundedRectangle(cornerRadius: 18))
        }
    }
}
