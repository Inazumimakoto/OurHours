import OurHoursCore
import SwiftUI

extension PairPlanIcon {
    var accentColor: Color {
        switch self {
        case .trip: Color(red: 0.25, green: 0.56, blue: 0.92)
        case .date: Color(red: 0.92, green: 0.36, blue: 0.56)
        case .gourmet: Color(red: 0.92, green: 0.52, blue: 0.24)
        case .outing: Color(red: 0.32, green: 0.72, blue: 0.54)
        case .event: Color(red: 0.58, green: 0.42, blue: 0.90)
        case .stay: Color(red: 0.36, green: 0.44, blue: 0.84)
        case .anniversary: Color(red: 0.86, green: 0.34, blue: 0.62)
        case .photo: Color(red: 0.28, green: 0.68, blue: 0.82)
        }
    }

    var gradientColors: [Color] {
        switch self {
        case .trip:
            [Color(red: 0.56, green: 0.82, blue: 1.00), Color(red: 0.34, green: 0.58, blue: 0.94)]
        case .date:
            [Color(red: 1.00, green: 0.72, blue: 0.84), Color(red: 0.92, green: 0.42, blue: 0.62)]
        case .gourmet:
            [Color(red: 1.00, green: 0.80, blue: 0.54), Color(red: 0.94, green: 0.54, blue: 0.30)]
        case .outing:
            [Color(red: 0.60, green: 0.92, blue: 0.78), Color(red: 0.28, green: 0.70, blue: 0.56)]
        case .event:
            [Color(red: 0.78, green: 0.68, blue: 1.00), Color(red: 0.54, green: 0.42, blue: 0.88)]
        case .stay:
            [Color(red: 0.66, green: 0.74, blue: 1.00), Color(red: 0.36, green: 0.44, blue: 0.84)]
        case .anniversary:
            [Color(red: 1.00, green: 0.76, blue: 0.88), Color(red: 0.86, green: 0.42, blue: 0.68)]
        case .photo:
            [Color(red: 0.62, green: 0.88, blue: 0.98), Color(red: 0.30, green: 0.66, blue: 0.82)]
        }
    }
}

struct PlanEditorRoute: Identifiable, Equatable {
    let id = UUID()
    let existingPlan: PairPlanEvent?
    let initialDate: Date
}

struct PlanEventEditorSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    let existingPlan: PairPlanEvent?
    let initialDate: Date
    var onSaved: ((PairPlanEvent) -> Void)? = nil
    var onDeleted: (() -> Void)? = nil

    @State private var title: String
    @State private var startDate: Date
    @State private var endDate: Date
    @State private var isMultiDay: Bool
    @State private var icon: PairPlanIcon
    @State private var memo: String
    @State private var checklist: [PairPlanChecklistItem]
    @State private var newItemKind: PairPlanChecklistKind = .todo
    @State private var newChecklistTitle = ""
    @State private var checklistFocusRequest = 0
    @State private var showRapidComposer = false
    @State private var showDeleteConfirm = false

    init(
        existingPlan: PairPlanEvent? = nil,
        initialDate: Date = .now,
        onSaved: ((PairPlanEvent) -> Void)? = nil,
        onDeleted: (() -> Void)? = nil
    ) {
        self.existingPlan = existingPlan
        self.initialDate = initialDate
        self.onSaved = onSaved
        self.onDeleted = onDeleted

        let cal = CalendarDateValue.gregorianCurrent
        if let plan = existingPlan {
            _title = State(initialValue: plan.title)
            _startDate = State(initialValue: plan.startDate(calendar: cal))
            _endDate = State(initialValue: plan.endDate(calendar: cal))
            _isMultiDay = State(initialValue: !plan.isSingleDay)
            _icon = State(initialValue: plan.icon)
            _memo = State(initialValue: plan.memo ?? "")
            _checklist = State(initialValue: plan.checklist)
        } else {
            let dayMid = CalendarDateValue(date: initialDate, calendar: cal).toDate(calendar: cal)
            _title = State(initialValue: "")
            _startDate = State(initialValue: dayMid)
            _endDate = State(initialValue: dayMid)
            _isMultiDay = State(initialValue: false)
            _icon = State(initialValue: .trip)
            _memo = State(initialValue: "")
            _checklist = State(initialValue: [])
        }
    }

    private var trimmedTitle: String {
        title.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        NavigationStack {
            ZStack {
                FoamTheme.sky(together: model.isTogetherNow)
                    .ignoresSafeArea()
                FoamAmbientBackgroundView(isTogether: model.isTogetherNow, softened: true)
                    .ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 14) {
                        editorCard {
                            VStack(alignment: .leading, spacing: 10) {
                                Text(OHText("タイトル", "標題"))
                                    .font(FoamFont.bold(13, relativeTo: .caption))
                                    .foregroundStyle(FoamTheme.ink.opacity(0.68))

                                TextField(OHText("例：箱根温泉旅行、ディズニーデート", "例如：箱根溫泉之旅、迪士尼約會"), text: $title)
                                    .font(FoamFont.bold(17, relativeTo: .headline))
                                    .foregroundStyle(FoamTheme.ink)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 10)
                                    .background(Color.white.opacity(0.84), in: RoundedRectangle(cornerRadius: 14, style: .continuous))

                                Text(OHText("アイコン", "圖示"))
                                    .font(FoamFont.bold(13, relativeTo: .caption))
                                    .foregroundStyle(FoamTheme.ink.opacity(0.68))
                                    .padding(.top, 4)

                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: 8) {
                                        ForEach(PairPlanIcon.allCases) { candidate in
                                            let selected = icon == candidate
                                            Button {
                                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                                icon = candidate
                                            } label: {
                                                VStack(spacing: 5) {
                                                    ZStack {
                                                        Circle()
                                                            .fill(
                                                                selected
                                                                    ? LinearGradient(colors: candidate.gradientColors, startPoint: .topLeading, endPoint: .bottomTrailing)
                                                                    : LinearGradient(colors: [Color.white.opacity(0.88), Color.white.opacity(0.76)], startPoint: .topLeading, endPoint: .bottomTrailing)
                                                            )
                                                            .frame(width: 42, height: 42)
                                                        Image(systemName: candidate.symbolName)
                                                            .font(.system(size: 16, weight: .bold))
                                                            .foregroundStyle(selected ? Color.white : candidate.accentColor)
                                                    }
                                                    .overlay {
                                                        if selected {
                                                            Circle().strokeBorder(Color.white, lineWidth: 2)
                                                        }
                                                    }
                                                    Text(candidate.displayName)
                                                        .font(FoamFont.bold(11, relativeTo: .caption2))
                                                        .foregroundStyle(selected ? FoamTheme.ink : FoamTheme.ink.opacity(0.72))
                                                }
                                                .frame(width: 58, height: 66)
                                                .contentShape(Rectangle())
                                            }
                                            .buttonStyle(.plain)
                                        }
                                    }
                                    .padding(.vertical, 2)
                                }
                            }
                        }

                        editorCard {
                            VStack(alignment: .leading, spacing: 10) {
                                Toggle(isOn: $isMultiDay) {
                                    Text(OHText("複数日（旅行・お泊まり）", "跨日行程（旅行、過夜）"))
                                        .font(FoamFont.bold(14.5, relativeTo: .subheadline))
                                        .foregroundStyle(FoamTheme.ink)
                                }
                                .tint(FoamTheme.warmAccent)

                                Divider()
                                    .overlay(FoamTheme.ink.opacity(0.08))

                                DatePicker(
                                    isMultiDay ? OHText("はじまり", "開始日期") : OHText("日付", "日期"),
                                    selection: $startDate,
                                    displayedComponents: .date
                                )
                                .environment(\.locale, Locale(identifier: OHText("ja_JP", "zh_Hant_TW")))
                                .font(FoamFont.bold(14.5, relativeTo: .subheadline))

                                if isMultiDay {
                                    DatePicker(
                                        OHText("おわり", "結束日期"),
                                        selection: $endDate,
                                        in: startDate...,
                                        displayedComponents: .date
                                    )
                                    .environment(\.locale, Locale(identifier: OHText("ja_JP", "zh_Hant_TW")))
                                    .font(FoamFont.bold(14.5, relativeTo: .subheadline))
                                }
                            }
                        }

                        CyclePlanHint(start: startDate, end: isMultiDay ? endDate : startDate)

                        editorCard {
                            VStack(alignment: .leading, spacing: 8) {
                                Text(OHText("計画メモ・行きたいところ", "行程筆記與想去的地方"))
                                    .font(FoamFont.bold(13, relativeTo: .caption))
                                    .foregroundStyle(FoamTheme.ink.opacity(0.68))

                                TextField(
                                    OHText("行きたい場所や宿のメモ、当日のおもいでなど…", "記下想去的地方、住宿資訊或當天的回憶⋯"),
                                    text: $memo,
                                    axis: .vertical
                                )
                                .font(FoamFont.medium(14.5, relativeTo: .body))
                                .foregroundStyle(FoamTheme.ink)
                                .lineLimit(3...6)
                                .padding(12)
                                .background(Color.white.opacity(0.84), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            }
                        }

                        editorCard {
                            VStack(alignment: .leading, spacing: 12) {
                                HStack {
                                    Text(OHText("やりたいこと・持ち物リスト", "想做的事與攜帶物品清單"))
                                        .font(FoamFont.bold(13, relativeTo: .caption))
                                        .foregroundStyle(FoamTheme.ink.opacity(0.68))
                                    Spacer()
                                    Button {
                                        showRapidComposer = true
                                    } label: {
                                        HStack(spacing: 4) {
                                            Image(systemName: "plus.circle.fill")
                                                .font(.system(size: 11, weight: .bold))
                                            Text(OHText("まとめて追加", "批次新增"))
                                                .font(FoamFont.bold(11.5, relativeTo: .caption2))
                                        }
                                        .foregroundStyle(FoamTheme.warmAccent)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 5)
                                        .background(Color.white.opacity(0.86), in: Capsule())
                                    }
                                    .buttonStyle(.plain)
                                }

                                checklistSubsetSection(kind: .todo)
                                Divider().overlay(FoamTheme.ink.opacity(0.08))
                                checklistSubsetSection(kind: .packing)
                                Divider().overlay(FoamTheme.ink.opacity(0.08))

                                VStack(alignment: .leading, spacing: 8) {
                                    HStack(spacing: 6) {
                                        ForEach(PairPlanChecklistKind.allCases) { kind in
                                            let selected = newItemKind == kind
                                            let tint: Color = kind == .todo
                                                ? FoamTheme.warmAccent
                                                : Color(red: 0.24, green: 0.56, blue: 0.92)
                                            Button {
                                                newItemKind = kind
                                            } label: {
                                                HStack(spacing: 4) {
                                                    Image(systemName: selected ? "checkmark" : kind.symbolName)
                                                        .font(.system(size: 10, weight: .bold))
                                                    Text(kind.displayName)
                                                        .font(FoamFont.bold(11.5, relativeTo: .caption2))
                                                }
                                                .foregroundStyle(selected ? .white : FoamTheme.ink.opacity(0.78))
                                                .padding(.horizontal, 10)
                                                .padding(.vertical, 5)
                                                .background(selected ? tint : Color.white.opacity(0.84), in: Capsule())
                                            }
                                            .buttonStyle(.plain)
                                        }
                                        Spacer(minLength: 0)
                                    }

                                    HStack(spacing: 8) {
                                        PlanRapidEntryField(
                                            text: $newChecklistTitle,
                                            placeholder: newItemKind == .todo ? OHText("やりたいことを入力…", "輸入想做的事⋯") : OHText("持ち物を入力…", "輸入要帶的物品⋯"),
                                            isEnabled: true,
                                            autoFocusOnAppear: false,
                                            focusRequest: checklistFocusRequest,
                                            onSubmit: appendChecklistDraftFromKeyboard
                                        )
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 9)
                                        .frame(minHeight: 40)
                                        .background(Color.white.opacity(0.90), in: Capsule())

                                        Button {
                                            appendChecklistDraftFromKeyboard()
                                        } label: {
                                            Text(OHText("追加", "新增"))
                                                .font(FoamFont.bold(12.5, relativeTo: .caption))
                                                .foregroundStyle(.white)
                                                .padding(.horizontal, 13)
                                                .padding(.vertical, 9)
                                                .background(
                                                    newItemKind == .todo
                                                        ? FoamTheme.warmAccent
                                                        : Color(red: 0.24, green: 0.56, blue: 0.92),
                                                    in: Capsule()
                                                )
                                        }
                                        .buttonStyle(.plain)
                                        .disabled(newChecklistTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                                    }
                                }
                            }
                        }

                        if existingPlan != nil {
                            Button(role: .destructive) {
                                showDeleteConfirm = true
                            } label: {
                                Text(OHText("この予定・アルバムを削除", "刪除此行程與相簿"))
                                    .font(FoamFont.bold(14, relativeTo: .subheadline))
                                    .foregroundStyle(.red)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 12)
                                    .background(Color.white.opacity(0.78), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                            }
                            .buttonStyle(.plain)
                            .padding(.top, 4)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 14)
                }
                .scrollDismissesKeyboard(.interactively)
            }
            .navigationTitle(existingPlan == nil ? OHText("予定・アルバムを追加", "新增行程與相簿") : OHText("予定・アルバムを編集", "編輯行程與相簿"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(OHText("キャンセル", "取消")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(OHText("保存", "儲存")) {
                        commitAndDismiss()
                    }
                    .fontWeight(.bold)
                    .disabled(trimmedTitle.isEmpty)
                }
            }
            .onChange(of: startDate) { _, newStart in
                if endDate < newStart {
                    endDate = newStart
                }
            }
            .sheet(isPresented: $showRapidComposer) {
                PlanChecklistComposerSheet(
                    planTitle: trimmedTitle.isEmpty ? OHText("予定リスト", "行程清單") : trimmedTitle,
                    target: .draft($checklist),
                    initialKind: newItemKind
                )
            }
            .confirmationDialog(
                OHText("この予定・アルバムを削除しますか？\n（写真や日別メモ自体は消えません）", "要刪除此行程與相簿嗎？\n（照片和每日筆記都會保留）"),
                isPresented: $showDeleteConfirm,
                titleVisibility: .visible
            ) {
                Button(OHText("削除する", "刪除"), role: .destructive) {
                    if let existingPlan {
                        model.deletePlanEvent(id: existingPlan.id)
                    }
                    dismiss()
                    onDeleted?()
                }
            }
        }
        .preferredColorScheme(.light)
        .font(FoamFont.medium(16))
        .foregroundStyle(FoamTheme.ink)
    }

    @ViewBuilder
    private func checklistSubsetSection(kind: PairPlanChecklistKind) -> some View {
        let tint: Color = kind == .todo ? FoamTheme.warmAccent : Color(red: 0.24, green: 0.56, blue: 0.92)
        let matchingIndices = checklist.indices.filter { checklist[$0].kind == kind }

        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                Image(systemName: kind.symbolName)
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(tint)
                Text(kind == .todo ? OHText("やりたいこと", "想做的事") : OHText("持ち物", "攜帶物品"))
                    .font(FoamFont.bold(13, relativeTo: .caption))
                    .foregroundStyle(FoamTheme.ink)
                Spacer()
                Text(OHText("\(matchingIndices.count)件", "\(matchingIndices.count) 項"))
                    .font(FoamFont.bold(11, relativeTo: .caption2))
                    .foregroundStyle(FoamTheme.ink.opacity(0.52))
            }

            if matchingIndices.isEmpty {
                Text(OHText("なし", "無"))
                    .font(FoamFont.regular(12.5, relativeTo: .caption))
                    .foregroundStyle(FoamTheme.ink.opacity(0.45))
            } else {
                ForEach(matchingIndices, id: \.self) { index in
                    let item = checklist[index]
                    HStack(spacing: 10) {
                        Button {
                            checklist[index].isDone.toggle()
                        } label: {
                            Image(systemName: item.isDone ? "checkmark.circle.fill" : "circle")
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundStyle(item.isDone ? tint : FoamTheme.ink.opacity(0.35))
                        }
                        .buttonStyle(.plain)

                        TextField("項目", text: $checklist[index].title)
                            .font(FoamFont.medium(14.5, relativeTo: .body))
                            .foregroundStyle(item.isDone ? FoamTheme.ink.opacity(0.50) : FoamTheme.ink)
                            .strikethrough(item.isDone)

                        Button {
                            checklist.remove(at: index)
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 16))
                                .foregroundStyle(FoamTheme.ink.opacity(0.32))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(OHText("削除", "刪除"))
                    }
                    .padding(.vertical, 2)
                }
            }
        }
    }

    @ViewBuilder
    private func editorCard<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        content()
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                SoapBubbleSurface(
                    cornerStyle: .roundedRect(22),
                    prominence: .standard,
                    isTogether: model.isTogetherNow,
                    seed: 2.8,
                    wobbleScale: 0.25,
                    animated: false,
                    milkyFillOpacity: 0.78
                )
            }
    }

    private func appendChecklistDraftFromKeyboard() {
        let trimmed = newChecklistTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            checklistFocusRequest += 1
            return
        }
        checklist.append(PairPlanChecklistItem(title: trimmed, isDone: false, kind: newItemKind))
        newChecklistTitle = ""
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        checklistFocusRequest += 1
    }

    private func commitAndDismiss() {
        guard !trimmedTitle.isEmpty else { return }
        let pendingTrimmed = newChecklistTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        if !pendingTrimmed.isEmpty {
            checklist.append(PairPlanChecklistItem(title: pendingTrimmed, isDone: false, kind: newItemKind))
            newChecklistTitle = ""
        }
        let cal = CalendarDateValue.gregorianCurrent
        let startKey = EncounterCalendarAggregator.dayKey(for: startDate, calendar: cal)
        let resolvedEnd = isMultiDay ? max(startDate, endDate) : startDate
        let endKey = EncounterCalendarAggregator.dayKey(for: resolvedEnd, calendar: cal)

        let finalTitle: String
        let finalStartKey: String
        let finalEndKey: String
        let finalIcon: PairPlanIcon
        let finalMemo: String?
        let finalChecklist: [PairPlanChecklistItem]

        if let original = existingPlan, let latest = model.planEvent(id: original.id) {
            let trimmedMemo = memo.trimmingCharacters(in: .whitespacesAndNewlines)
            let origMemo = (original.memo ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let datesChanged = startKey != original.startDayKey || endKey != original.endDayKey

            finalTitle = trimmedTitle != original.title ? trimmedTitle : latest.title
            finalStartKey = datesChanged ? startKey : latest.startDayKey
            finalEndKey = datesChanged ? endKey : latest.endDayKey
            finalIcon = icon != original.icon ? icon : latest.icon
            finalMemo = trimmedMemo != origMemo ? memo : latest.memo

            let origByID = Dictionary(uniqueKeysWithValues: original.checklist.map { ($0.id, $0) })
            let draftByID = Dictionary(uniqueKeysWithValues: checklist.map { ($0.id, $0) })
            var mergedChecklist: [PairPlanChecklistItem] = []
            var emittedIDs = Set<UUID>()
            for remoteItem in latest.checklist {
                if let origItem = origByID[remoteItem.id] {
                    if let draftItem = draftByID[remoteItem.id] {
                        let chosen = draftItem.hasSameContent(as: origItem) ? remoteItem : draftItem
                        mergedChecklist.append(chosen)
                        emittedIDs.insert(chosen.id)
                    }
                    // Otherwise the user explicitly deleted this item from the editor.
                } else {
                    // Added remotely while the editor sheet was open — preserve it.
                    mergedChecklist.append(remoteItem)
                    emittedIDs.insert(remoteItem.id)
                }
            }
            for draftItem in checklist where !emittedIDs.contains(draftItem.id) && origByID[draftItem.id] == nil {
                mergedChecklist.append(draftItem)
                emittedIDs.insert(draftItem.id)
            }
            finalChecklist = mergedChecklist
        } else {
            finalTitle = trimmedTitle
            finalStartKey = startKey
            finalEndKey = endKey
            finalIcon = icon
            finalMemo = memo
            finalChecklist = checklist
        }

        if let saved = model.savePlanEvent(
            existingID: existingPlan?.id,
            title: finalTitle,
            startDayKey: finalStartKey,
            endDayKey: finalEndKey,
            icon: finalIcon,
            memo: finalMemo,
            checklist: finalChecklist
        ) {
            onSaved?(saved)
        }
        dismiss()
    }
}
