# OurHours Plus 課金実装ロードマップ（v1.3.0 以降）

> 最終更新: 2026-11-26  
> 対象アプリ: OurHours (`io.github.inazumimakoto.OurHours` / App Store Connect App ID: `6837734308`)

---

## 1. 確定方針サマリー（Phase 0 確定済み）

* **プラン名称**: `OurHours Plus`
* **モデル**: 完全広告なし・フリーミアム（**自動更新サブスクリプション［月額 / 年額］＋ 買い切り［非消耗型 IAP］** の併用）
* **決済基盤**: Apple 純正 **StoreKit 2** のみを使用
  * RevenueCat / Stripe 等の外部決済・外部 SDK は入れない（iOS 26.0+ かつ CloudKit Private DB 完結のプライバシー / サーバーレス強みを維持し、余計な手数料・App Privacy ラベル追加を避けるため）
* **価格・トライアル・共有ルール（確定）**:
  * **年間プラン（`io.github.inazumimakoto.OurHours.plus.yearly`）**: **`¥1,800 / 年`**（**7日間無料トライアル付き**・一番人気・`50% OFF`・デフォルト選択 / 月額換算 `¥150 / 月`・1人あたり `¥75 / 月`）
  * **買い切り（`io.github.inazumimakoto.OurHours.plus.lifetime`）**: **`¥3,500`**（1回払い・ずっと使える / 1人あたり `¥1,750` / Apple ファミリー共有 ON でプロモコード配布も柔軟に対応）
  * **月間プラン（`io.github.inazumimakoto.OurHours.plus.monthly`）**: **`¥300 / 月`**（無料トライアルなし・1人あたり `¥150 / 月`）
  * **トライアル終了前通知**: 入れない
* **ペア共有（Apple ファミリー共有不要）**:
  * **どちらか 1 人の購入で、ペア設定した 2 人とも `OurHours Plus` を利用可能**
  * CloudKit Private DB の E2EE `SyncedRoleProfile` に自身の Plus 付与状態（買い切り / サブスク有効期限）を載せて同期する
  * パートナー側ではサブスク有効期限終了後 **7 日間の猶予期間** を持たせ、購入者端末の更新同期待ちによる一瞬の切れを防ぐ
  * ペア連携を解除すると相手の同期プロフィールが消去され、共有状態も自動で終了する
  * パートナーがすでに Plus を共有中の場合は、Paywall / 設定画面に「共有中（追加購入不要）」を明示して二重課金を防止する
* **既存ユーザーの扱い（Free から開始）**:
  * 既存ユーザーへの早期永久 Plus 付与（`legacyGrandfather` / `AppTransaction` 判定）は行わず、既存ユーザーも Free から開始する（自動出会い記録・同期・カレンダー・マップ・23ミッションなどコア機能はすべて無料のまま維持）
* **身近な人向けの無料解放**:
  * **規約違反の隠しコマンド・課金バイパスは実装しない**（App Store 審査ガイドライン 3.1.1 / 2.3.1 対策）
  * **買い切り（非消耗型 IAP）** に対して App Store Connect から **プロモーションコード**（1 バージョン最大 100 枚）を発行し、App Store で入力してもらうことで永久・正規購入扱い・機種変更後も自動復元できるようにする

### 無料版と `OurHours Plus` の機能区分

| カテゴリ | 無料版 | OurHours Plus（ペア共有含む） |
|---|---|---|
| **自動記録・同期** | BLE 自動記録、位置情報補完、QR ペア設定、iCloud Private DB E2EE 同期 | 同左（コア機能は完全無料を維持） |
| **記録管理・予定・マップ** | カレンダー、24時間タイムライン編集・結合、メモ、予定/旅行プラン、やりたいことリスト、23ミッション＋報酬、思い出マップ、日本47都道府県・世界制覇マップ | 同左 |
| **メディア（写真 / 動画）** | **写真のみ・全体で 300 枚まで追加可能**（既存の動画・300枚超写真の閲覧・再生・削除は制限しない） | **写真 ＋ 動画の追加無制限** |
| **きせかえ＆ホーム飾り** | 既存の基本パーツ・23ミッション解放パーツ・ホーム飾り | **Plus 限定のプレミアムパーツ・ホーム飾り**（未解放時は試着なしのシルエット＋ロック表示、タップで Paywall） |
| **振り返り** | 日別・月別の合計時間確認 | **月間 / 年間ふたりレポート**（カレンダー導線 ＋ 振り返り出現時にホームへカード表示） |
| **ウィジェット** | ー | **ホーム画面 / ロック画面ウィジェット**（付き合って◯日・今月の合計時間・次の予定） |

### Paywall 表示ルール

* インストール直後や無関係なタイミングでの押し売りポップアップは出さない。
* **有料機能を使おうとしたとき**（動画追加、写真 300 枚上限到達、Plus 限定きせかえ/ホーム飾りのタップ、振り返り詳細、ウィジェット案内）と **設定画面の「OurHours Plus」** からのみ表示する。

---

## 2. 現在の前提ステータス

* [x] App Store Connect 有料アプリ契約（Paid Apps）有効
* [x] 銀行口座（JPY）・米国税務フォーム（W-8BEN 等）・EU DSA コンプライアンス有効
* [x] App Store Small Business Program（手数料 30% → 15%）申請済み（課金版リリース前に承認確認）
* [x] 課金仕様・価格・共有ルール・機能ゲート詳細の確定（Phase 0 仕様決定完了）
* [x] App Store Connect への商品登録（月額・年額［7日間無料トライアル］・買い切り＋暫定審査用スクショ添付済み／全3商品 `READY_TO_SUBMIT`）

---

## 3. 課金完成までのフェーズ別手順

### Phase 0: 仕様確定 & App Store Connect 準備

1. [x] **価格・トライアル・ペア共有・ゲート仕様の確定**
   * サブスクリプション グループ名: `OurHours Plus`
   * 年額（Auto-Renewable）: `io.github.inazumimakoto.OurHours.plus.yearly`（`¥1,800 / 年`・7日間無料トライアル）
   * 買い切り（Non-Consumable）: `io.github.inazumimakoto.OurHours.plus.lifetime`（`¥3,500`・ファミリー共有 ON）
   * 月額（Auto-Renewable）: `io.github.inazumimakoto.OurHours.plus.monthly`（`¥300 / 月`・トライアルなし）
2. [x] **利用規約（EULA）URL・プライバシーポリシー方針**
   * Apple 標準利用規約（Standard EULA: `https://www.apple.com/legal/internet-services/itunes/dev/stdeula/`）を Paywall・設定画面に掲載
   * 既存の `https://inazumimakoto.github.io/OurHours/privacy.html`（[docs/privacy.html](privacy.html)）は StoreKit 2 のローカル／Apple 完結設計のため追加外部送信なし
3. [x] **App Store Connect 商品登録**（`asc` CLI にて登録済み）
   * [x] サブスクグループ `OurHours Plus`（`22624599`）作成 ＋ 月額（`6839615571`）・年額（`6839615153`）商品登録（ローカライズ `ja` / `en-US`・175地域配信・JPN基準均等価格・年額の 7 日間無料トライアル導入オファー設定）
   * [x] 非消耗型商品（`6839615805`）作成 ＋ ローカライズ `ja` / `en-US`・175地域配信・価格 `¥3,500`・ファミリー共有 ON 設定
   * [x] 各商品の審査用スクリーンショット（全 3 プラン表示済みの Paywall スクリーンショットを `1290x2796` で 3 商品すべてに添付済み）

---

### Phase 1: StoreKit 2 課金基盤・ペア共有同期・Paywall UI（実装済み）

1. [x] **純粋ロジック（`Packages/OurHoursCore`）**
   * [PlusEntitlement.swift](../Packages/OurHoursCore/Sources/OurHoursCore/Models/PlusEntitlement.swift) に `PlusProductID`, `PlusFeatureLimits`（`freePhotoLimit = 300`, 7日間猶予）, `SyncedPlusEntitlement`, `PlusEntitlementEvaluator` を実装
   * [ProfileModels.swift](../Packages/OurHoursCore/Sources/OurHoursCore/Models/ProfileModels.swift), [JournalStore.swift](../Packages/OurHoursCore/Sources/OurHoursCore/Persistence/JournalStore.swift), [JournalMerger.swift](../Packages/OurHoursCore/Sources/OurHoursCore/Sync/JournalMerger.swift) で後方互換を保ったまま Plus 状態のペア同期に対応
   * [PlusEntitlementTests.swift](../Packages/OurHoursCore/Tests/OurHoursCoreTests/PlusEntitlementTests.swift) に境界値・互換デコード・優先順位・猶予期間・デバッグ上書き・マージテストを追加
2. [x] **StoreKit 2 マネージャー & AppModel 統合（`Apps/OurHoursiOS/Sources`）**
   * [StoreKitEntitlementManager.swift](../Apps/OurHoursiOS/Sources/StoreKitEntitlementManager.swift) を実装（`Product.products(for:)`, `Transaction.updates`, `Transaction.currentEntitlements`, `AppStore.sync()`, `AppStore.showManageSubscriptions`, オフラインキャッシュ、`÷ 2` 1人あたり料金計算、`#if DEBUG` 上書き）
   * [AppModel.swift](../Apps/OurHoursiOS/Sources/AppModel.swift) で Plus 状態評価・自動ペア同期（ループ防止付き）・Paywall トリガー管理を統合
3. [x] **Xcode StoreKit Configuration 整備**
   * [OurHoursPlus.storekit](../Apps/OurHoursiOS/OurHoursPlus.storekit) を作成し、[OurHoursiOS.xcscheme](../OurHours.xcodeproj/xcshareddata/xcschemes/OurHoursiOS.xcscheme) の LaunchAction に設定（アプリバンドルには同梱しない）
4. [x] **Paywall UI & 設定画面導線**
   * [PlusPaywallView.swift](../Apps/OurHoursiOS/Sources/Views/PlusPaywallView.swift): Duolingo Super 風の 3 ステップフロー（Step 1: フック＆5つの特典 → Step 2: Free vs Plus 2 列比較表 → Step 3: 年額 `一番人気` / `7日間無料`・買い切り `ずっと使える`・月額のプラン選択カード）、ペア共有の二重課金防止表示、復元・EULA・プライバシーリンクを実装
   * [SettingsView.swift](../Apps/OurHoursiOS/Sources/Views/SettingsView.swift): 「OurHours Plus」ステータスカード、EULA リンク、`#if DEBUG` 課金切替＆Paywall テスト UI を追加
   * [PlusPaywallView.swift](../Apps/OurHoursiOS/Sources/Views/PlusPaywallView.swift) (`View.plusPaywallCover`): `.fullScreenCover` で設定画面や各種モーダルシートを閉じずにそのまま全面 Paywall を表示できるように統合
5. [x] **Phase 1 多視点レビュー & 修正（17件の妥当指摘を反映済み ＋ 既存ユーザー特典削除）**
   * `CURRENT_PROJECT_VERSION = 6` / `MARKETING_VERSION = 1.3.0` に更新し、既存ユーザーも Free から開始するよう `legacyGrandfather` / `AppTransaction` 判定を撤廃
   * StoreKit 2 の直列リフレッシュ、`finish()` 順序修正、`.inGracePeriod` 対応、トライアル対象外時の文言適正化、`willAutoRenew` の真実性表示、年額請求額の主強調表示（Guideline 3.1.2 対応）を反映
   * 片側ペア解除時の相手 Plus キャッシュ失効（`CloudKitHistorySync` + `JournalStore.revokeRolePlusEntitlement`）および購入者側通常満了時 7 日猶予維持に対応

---

### Phase 2: 機能ゲート（動画追加 ＆ 写真 300 枚上限 ＆ Plus 限定きせかえ / ホーム飾り）（実装済み）

1. [x] **メディア追加のゲート（既存写真・動画の閲覧・削除・場所編集は常に無料）**
   * [AppModel.swift](../Apps/OurHoursiOS/Sources/AppModel.swift) に `canAddVideo` / `remainingFreePhotoSlots` / `canAddMorePhotos(additionalCount:)` ガードを追加し、`addDayPhoto` / `addAlbumPhoto` / `addDayVideo` / `addAlbumVideo` にも二重防衛を実装
   * **動画のみガード**: [DayMemoryComponents.swift](../Apps/OurHoursiOS/Sources/Views/DayMemoryComponents.swift) の `importPickedMediaItems` で動画取り込みを Plus 未加入時にブロックし、全ピッカー導線（`DayPhotosSection`, `DayPlaceTagsSection`, `TripAlbumGallerySheet`, `PlanEventDetailSheet`, `WishItemDetailSheet`, `MemoriesGalleryView`）から `PlusPaywallView(.videoUpload)` を全面表示
   * **写真の 300 枚上限ゲート**: 無料ユーザーはアルバム全体の写真（`mediaKind == .photo`）が `300` 枚を超えないよう制御し、到達時は `PlusPaywallView(.photoLimit)` を表示。[MemoriesGalleryView.swift](../Apps/OurHoursiOS/Sources/Views/MemoriesGalleryView.swift) ヘッダーにタップ可能な `写真 X/300` クォータ表示を追加
2. [x] **きせかえ & ホーム飾りの Plus 拡張（シルエットロック）**
   * [ProfileModels.swift](../Packages/OurHoursCore/Sources/OurHoursCore/Models/ProfileModels.swift)・[BubbleCustomization.swift](../Packages/OurHoursCore/Sources/OurHoursCore/Models/BubbleCustomization.swift) に `BubbleUnlockRequirement.plus`, `hasPlus` および Plus 限定カラー・アクセサリー（`roseQuartz`, `midnightGalaxy`, `pearlIridescent`, `angelHalo`, `royalCrownGem`, `angelWings`, `velvetCape`, `crystalMonocle`, `diamondDust`）を追加
   * [HomeDecorModels.swift](../Packages/OurHoursCore/Sources/OurHoursCore/Models/HomeDecorModels.swift) および描画側（`BubbleColorPalette`, `BubbleDecorationRenderer`, `HomeDecorCanvasViews`, `SpecialDayStyles`）に Plus 限定ホーム飾り（`celestialHalo`, `shootingStarArc`, `diamondSparkles`）を追加
   * [BubbleCustomizerView.swift](../Apps/OurHoursiOS/Sources/Views/BubbleCustomizerView.swift) で未加入時の `.plus` アイテムを**試着不可のシルエット＋鍵アイコン＋Plus バッジ**で表示し、タップで即 `PlusPaywallView(.customization)` を表示

---

### Phase 3: 振り返り機能（月間・年間ふたりレポート）（実装済み）

1. [x] **集計ロジック（`Packages/OurHoursCore`）**
   * [CoupleRecapModels.swift](../Packages/OurHoursCore/Sources/OurHoursCore/Models/CoupleRecapModels.swift) に `CoupleRecapPeriod`（月間・年間）・`CoupleRecapReport`・`CoupleRecapPlaceSpot`・`CoupleRecapAggregator` を実装（合計時間、会えた日数、最長／平均セッション、曜日別・時間帯別・月別グラフ、150m クラスタリング場所集計、写真・動画・メモ・叶えた願い・完了した予定、月初／年初の到着判定）
   * [CoupleRecapTests.swift](../Packages/OurHoursCore/Tests/OurHoursCoreTests/CoupleRecapTests.swift) に単体テストを追加
2. [x] **UI（スライドショー ＋ 全データ一覧 ＋ カレンダー／ホーム導線）**
   * [AppModel+Recap.swift](../Apps/OurHoursiOS/Sources/AppModel+Recap.swift) と [CoupleRecapView.swift](../Apps/OurHoursiOS/Sources/Views/CoupleRecapView.swift) を新設し、5 枚のストーリー形式スライドショー（MapKit の行った場所マップ、Swift Charts グラフ、写真・達成項目、3x `ImageRenderer` シェアポスター）と全データ一覧モードを切替可能に実装
   * [CalendarView.swift](../Apps/OurHoursiOS/Sources/Views/CalendarView.swift) のヘッダーに「レポート」ボタンを追加、[HomeView.swift](../Apps/OurHoursiOS/Sources/Views/HomeView.swift) に閉じられる到着バナーを追加（Plus 未加入時は `PlusPaywallView(.recap)` を表示）

---

### Phase 4: ウィジェット（WidgetKit Extension）（実装済み）

1. [x] **App Group ＆ URL スキーム設定**
   * [OurHoursiOS.entitlements](../Apps/OurHoursiOS/OurHoursiOS.entitlements) と [OurHoursWidget.entitlements](../Apps/OurHoursWidget/OurHoursWidget.entitlements) に `group.io.github.inazumimakoto.OurHours` を追加（実機署名前に Apple Developer Portal 側で App Group と Widget App ID を有効化）
   * [Info.plist](../Apps/OurHoursiOS/Info.plist) に `ourhours` URL スキームを登録
2. [x] **共有スナップショット基盤（`OurHoursWidgetShared`）**
   * App Extension 制約（`UIApplication.shared` 不可）を回避するため [Package.swift](../Packages/OurHoursCore/Package.swift) に Foundation 専用ライブラリ `OurHoursWidgetShared`（[WidgetSnapshotModels.swift](../Packages/OurHoursCore/Sources/OurHoursWidgetShared/WidgetSnapshotModels.swift)）と [WidgetSnapshotTests.swift](../Packages/OurHoursCore/Tests/OurHoursCoreTests/WidgetSnapshotTests.swift) を追加
   * [AppModel.swift](../Apps/OurHoursiOS/Sources/AppModel.swift) から差分検出付きで App Group にスナップショットを書き出し `WidgetCenter.shared.reloadAllTimelines()` で更新、[OurHoursiOSApp.swift](../Apps/OurHoursiOS/Sources/OurHoursiOSApp.swift) で `.onOpenURL` ディープリンクを接続
3. [x] **WidgetKit Extension ターゲット（`OurHoursWidget`）追加**
   * [OurHoursWidget.swift](../Apps/OurHoursWidget/Sources/OurHoursWidget.swift) にホーム画面小・中、ロック画面（円形・長方形・インライン）の 5 ファミリーを実装し、[project.pbxproj](../OurHours.xcodeproj/project.pbxproj) へ `OurHoursWidget.appex` 埋め込みを構成
   * 非 Plus ユーザーには「OurHours Plus でウィジェットを有効化」カードを表示し、`ourhours://plus/widget` で `PlusPaywallView(.widget)` へ遷移

---

### Phase 5: 検証・メタデータ更新・初回同時提出（v1.3.0 — 提出済み `WAITING_FOR_REVIEW`）

1. [x] **テスト & ビルド**
   * `swift test`（Core 全テスト: 互換デコード・ペア共有・Plus 解放・振り返り集計 — 173 テスト全件パス）
   * v1.3.0 (Build `6`) アーカイブ作成・TestFlight 内部配信・Paywall 表示確認
2. [x] **App Store Connect / 審査提出（2026-11-26 `WAITING_FOR_REVIEW`）**
   * `AppStoreAssets/metadata/version/1.3.0/{ja,en-US}.json` に What's New・OurHours Plus 説明・Apple 標準 EULA / プライバシーポリシーリンクを追加し反映
   * App Review メモへ StoreKit 2 課金導線・ウィジェット・省電力バックグラウンド処理の審査ガイドを追記
   * 単一 Review Submission（`e108c893-e83b-46da-87d2-d1f08a9cea78`）へ `1.3.0` (Build `6`) ＋ サブスクグループ（`22624599`）＋ 年額（`6839615153`）・月額（`6839615571`）・買い切り（`6839615805`）を同時添付して提出済み
3. [ ] **承認後: 身近な人へプロモーションコード配布**
   * v1.3.0 が承認されたら App Store Connect から **買い切り（`plus.lifetime`）のプロモーションコード** を発行し、家族・パートナー・友人へ配布

---

## 4. 今後の改善バックログ（課金フェーズと並行／別枠で対応予定）

* **写真・動画の一括インポート高速化 & 進捗バー修正**
  * 複数枚の写真／動画をまとめて選択した際に順次直列で読み込み・変換している処理（`importPickedMediaItems` 等）を並列化・最適化して待ち時間を短縮する
  * 一括追加時に進捗バーの割合表示や遷移が乱れる既存の不具合を修正し、分かりやすい進捗 UI に改善する
