import OurHoursCore
import SwiftUI
import UIKit

struct LogsView: View {
    var showsCloseButton: Bool = false

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var category: EventCategory?
    @State private var query = ""
    @State private var didCopySummary = false

    private var appVersionText: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = info?["CFBundleVersion"] as? String ?? "1"
        return "\(short) (\(build))"
    }

    var body: some View {
        let state = model.snapshot
        List {
            Section {
                statusRow(OHText("アプリ", "App"), value: appVersionText)
                statusRow("Bundle ID", value: Bundle.main.bundleIdentifier ?? OHText("不明", "未知"))
                if let pair = state.pairConfiguration {
                    statusRow(
                        OHText("ペア状態", "配對狀態"),
                        value: OHText("ペア済み（\(pair.localRole.shortCode)・世代 \(pair.keyEpoch)・ID \(String(pair.pairID.uuidString.prefix(8)))）", "已配對（\(pair.localRole.shortCode) · 第 \(pair.keyEpoch) 代 · ID \(String(pair.pairID.uuidString.prefix(8)))）")
                    )
                } else {
                    statusRow(OHText("ペア状態", "配對狀態"), value: OHText("未設定", "尚未設定"))
                }
                statusRow("Bluetooth", value: "C:\(state.centralState) / P:\(state.peripheralState)")
                statusRow(
                    OHText("探索 / 広告", "掃描 / 廣播"),
                    value: OHText("\(state.isScanning ? "探索中" : "停止") / \(state.isAdvertising ? "広告中" : "停止")（リンク \(state.activeLinkCount)）", "\(state.isScanning ? "掃描中" : "已停止") / \(state.isAdvertising ? "廣播中" : "已停止")（連線數 \(state.activeLinkCount)）")
                )
                statusRow(OHText("最終認証", "上次驗證"), value: state.lastAuthDate?.formatted(date: .numeric, time: .shortened) ?? OHText("未認証", "尚未驗證"))
                if let error = state.lastErrorMessage {
                    statusRow(OHText("直近エラー", "最近的錯誤"), value: error)
                }
                statusRow(OHText("CloudKit 保存先", "CloudKit 儲存位置"), value: model.pairSpaceStatusText.replacingOccurrences(of: "\n", with: " / "))
                statusRow(OHText("履歴同期", "歷史紀錄同步"), value: model.historySyncStatusText)
                statusRow(OHText("位置補完", "位置輔助記錄"), value: OHText("\(model.locationMonitor.statusDescription) / 一致 \(model.locationMatchedSessions.count)件", "\(model.locationMonitor.statusDescription) / 符合 \(model.locationMatchedSessions.count) 筆"))
                statusRow(OHText("位置同期", "位置同步"), value: model.locationSyncStatusText)
            } header: {
                Text(OHText("現在の状態", "目前狀態")).font(FoamFont.bold(13, relativeTo: .footnote))
            }

            Section {
                Button {
                    UIPasteboard.general.string = model.diagnosticSummaryText()
                    didCopySummary = true
                } label: {
                    HStack {
                        Label(
                            didCopySummary ? OHText("診断サマリーをコピーしました", "已複製診斷摘要") : OHText("診断サマリーをコピー", "複製診斷摘要"),
                            systemImage: didCopySummary ? "checkmark.circle.fill" : "doc.on.doc"
                        )
                        Spacer()
                    }
                }
                exportLink(OHText("すべてのログ（JSON）", "所有記錄檔（JSON）"), format: .json)
                exportLink(OHText("記録区間（CSV）", "記錄時段（CSV）"), format: .sessions)
                exportLink(OHText("イベント（CSV）", "事件（CSV）"), format: .events)
            } header: {
                Text(OHText("全件を書き出す", "全部匯出")).font(FoamFont.bold(13, relativeTo: .footnote))
            }

            Section {
                Picker(OHText("カテゴリ", "類別"), selection: $category) {
                    Text(OHText("すべて", "全部")).tag(nil as EventCategory?)
                    ForEach(EventCategory.allCases, id: \.self) { Text($0.rawValue).tag(Optional($0)) }
                }
                let events = state.recentEvents.filter {
                    (category == nil || $0.category == category)
                        && (query.isEmpty || $0.kind.localizedCaseInsensitiveContains(query)
                            || $0.message.localizedCaseInsensitiveContains(query))
                }.sorted { $0.timestamp > $1.timestamp }
                if events.isEmpty {
                    Text(OHText("該当するイベントはありません", "沒有符合條件的事件")).foregroundStyle(.secondary)
                }
                ForEach(events) { event in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(event.kind).font(FoamFont.bold(17, relativeTo: .headline))
                        Text(event.message).font(FoamFont.regular(15))
                        Text("\(event.category.rawValue) · \(event.timestamp.formatted(date: .numeric, time: .standard))")
                            .foregroundStyle(.secondary)
                            .font(FoamFont.regular(12, relativeTo: .caption))
                    }
                }
            } header: {
                Text(OHText("診断イベント", "診斷事件")).font(FoamFont.bold(13, relativeTo: .footnote))
            }
        }
        .font(FoamFont.medium(16))
        .searchable(text: $query, prompt: OHText("種類・メッセージで検索", "搜尋類型或訊息"))
        .navigationTitle(OHText("診断ログ", "診斷記錄"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbar {
            if showsCloseButton {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(OHText("閉じる", "關閉")) {
                        dismiss()
                    }
                }
            }
        }
    }

    private func statusRow(_ title: String, value: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(title)
                .font(FoamFont.medium(14, relativeTo: .subheadline))
            Spacer(minLength: 8)
            Text(value)
                .font(FoamFont.regular(13, relativeTo: .footnote))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.trailing)
                .textSelection(.enabled)
        }
    }

    private func exportLink(_ title: String, format: LogExport.Format) -> some View {
        ShareLink(item: model.export(format), preview: SharePreview(format.rawValue)) {
            Label(title, systemImage: "square.and.arrow.up")
        }
    }
}
