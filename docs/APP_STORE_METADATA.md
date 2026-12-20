# App Store Connect 提出用メタデータ（OurHours）

> GitHub Pages（`main` ブランチ `/docs` フォルダ）を有効にすると、以下の URL がそのまま使えます。

## 繁体字版の提出情報（1.4.0・ビルド8）

日本語版の画像・紹介文・キーワードは現行版を維持し、更新内容を[日本語](../AppStoreAssets/metadata/version/1.4.0/ja.json)、[英語](../AppStoreAssets/metadata/version/1.4.0/en-US.json)、[繁体字](../AppStoreAssets/metadata/version/1.4.0/zh-Hant.json)で登録。審査通過後に自動公開（AFTER_APPROVAL）。

- 台湾と香港で共通の [繁体字のアプリ情報](../AppStoreAssets/metadata/app-info/zh-Hant.json) と [説明文・検索キーワード・更新情報](../AppStoreAssets/metadata/version/1.4.0/zh-Hant.json) を使用する。アプリ名では「情侶」「相處時間」、サブタイトルでは「交往天數」「紀念日」「行事曆」を扱い、キーワードに香港の「拍拖」などを入れた。[Apple のキーワード上限](https://developer.apple.com/help/app-store-connect/reference/app-information/platform-version-information)に合わせ、半角カンマを含めて UTF-8 で 100 バイトに収めている。
- [Plus の繁体字商品名・説明文](../AppStoreAssets/plus/zh-Hant.json) は App Store Connect の既存の各サブスクリプション、サブスクリプショングループ、買い切り商品のローカリゼーション欄に個別に反映する。メタデータ同期スクリプトは課金商品を更新しない。Xcode 用の `OurHoursPlus.storekit` はローカルテスト用で、価格・購入条件は従来どおり。
- [繁体字サイト](zh-Hant/index.html) と [サポート](zh-Hant/support.html)、[プライバシーポリシー](zh-Hant/privacy.html) を GitHub Pages に公開し、2026年12月15日に配信内容を照合済み。
- 繁体字のスクリーンショットは [1320×2868](../AppStoreAssets/zh-Hant/screenshots/) と [1206×2622](../AppStoreAssets/zh-Hant/screenshots_1206x2622/) の各10枚。日本語の既存フォルダと分ける。英語（米国）は従来の日本語画像のまま。

### 繁体字スクリーンショットを再作成する場合

iPhone 17 Pro Max のシミュレータランタイム、Pillow、PingFang TC Semibold を使用する。撮影スクリプトが一時シミュレータを作成し、終了時にそのシミュレータだけを削除する。プレビューは提出画像のフォルダに含めない。

```sh
work=$(mktemp -d)
xcodebuild -project OurHours.xcodeproj -scheme OurHoursiOS -configuration Debug \
  -destination 'generic/platform=iOS Simulator' -derivedDataPath "$work/dd" build
scripts/capture_app_store_screenshots.sh \
  "$work/dd/Build/Products/Debug-iphonesimulator/OurHoursiOS.app" zh-Hant "$work/raw"
python3 scripts/render_app_store_screenshots.py --locale zh-Hant --raw-dir "$work/raw" \
  --out-dir AppStoreAssets/zh-Hant/screenshots \
  --also-1206-dir AppStoreAssets/zh-Hant/screenshots_1206x2622 --preview-dir "$work/preview"
asc metadata validate --dir AppStoreAssets/metadata --version 1.4.0 --subscription-app
asc screenshots validate --path AppStoreAssets/zh-Hant/screenshots --device-type APP_IPHONE_67
asc screenshots validate --path AppStoreAssets/zh-Hant/screenshots_1206x2622 --device-type APP_IPHONE_61
```

再撮影後は端末内の文字、地図の読み込み、デモ画像を目視確認する。App Store Connect の繁体字だけを差分確認するには、公開 URL の準備後に `bash scripts/asc_sync_metadata.sh --version 1.4.0 --locale zh-Hant --include-61 --dry-run` を使う。`--dry-run` を外すと実際にアップロードされ、対象言語のスクリーンショットが置き換わる。

---

## 1. 基本情報 & URL
- **App Name**: `OurHours：カップル記念日・一緒にいる時間を自動記録`（29 / 30文字）
- **Primary Language**: 日本語（Japanese）
- **Bundle ID**: `io.github.inazumimakoto.OurHours`
- **App ID**: `6837734308`
- **Version**: `1.3.0` (Build `6`)
- **Primary Category**: ライフスタイル（Lifestyle）
- **Secondary Category**: ユーティリティ（Utilities）
- **Age Rating**: `4+`（提出時のアンケート回答に基づき確認）
- **Support URL**: `https://inazumimakoto.github.io/OurHours/support.html`
- **Marketing URL**: `https://inazumimakoto.github.io/OurHours/`
- **Privacy Policy URL**: `https://inazumimakoto.github.io/OurHours/privacy.html`

---

## 2. このバージョンの最新情報（What's New in 1.3.0）

### 日本語（App Store Connect「このバージョンの最新情報」）

```text
■ OurHours Plus・ふたりレポート・ウィジェット・省電力改善（v1.3.0）
・月間／年間「ふたりレポート」を新搭載：過ごした合計時間、会えた日数、曜日・時間帯の傾向、よく行った場所マップ、写真・達成項目をスライドショーとシェアポスターで振り返れます。
・ホーム画面／ロック画面ウィジェットに対応：付き合って◯日、今月の合計時間、次の予定をホーム画面やロック画面で確認できます。
・任意のアップグレード「OurHours Plus」（年間・月間・買い切り）を追加しました。1人の購入でペアのふたりとも利用でき、動画追加・写真無制限・限定きせかえ＆ホーム飾り・ふたりレポート・ウィジェットが解放されます。
・バックグラウンドでのBluetooth自動記録と位置補完・iCloud同期の省電力性と安定性を大幅に改善しました。
```

### English（Optional Localization）

```text
- Monthly & Annual Couple Recaps: Relive your time together with story slides and shareable posters featuring total hours, days together, activity charts, favorite places map, photos, and milestones.
- Home & Lock Screen Widgets: See your days together, monthly hours, and upcoming plans right on your Home Screen and Lock Screen.
- Introducing OurHours Plus (optional Yearly, Monthly, or Lifetime upgrade): One purchase unlocks unlimited photos & videos, Couple Recaps, Widgets, and exclusive Plus bubble themes & home decorations for both paired partners.
- Major background battery efficiency and sync reliability improvements for BLE encounter recording, optional location assistance, and iCloud sharing.
```

---

## 3. App Store テキスト（日本語 — ASOフル最適化）

### アプリ名（30文字以内：29文字）

`OurHours：カップル記念日・一緒にいる時間を自動記録`

### サブタイトル（30文字以内：29文字）

`ふたりカレンダー・アルバム・思い出マップ・やりたいこと共有`

※「彼氏・彼女」をサブタイトル側にも見せたい場合の代替案（29文字）：
`彼氏彼女とカレンダー・アルバム・思い出マップ・やりたいこと`

### キーワード（100文字以内：100文字・タイトル／サブタイトル重複なし）

`彼氏,彼女,恋人,ペア,同棲,遠距離,デート,付き合って,何日目,カウント,タイマー,お泊まり,写真,動画,日記,メモ,旅行,予定,47都道府県,日本,世界,地図,制覇,バケットリスト,きせかえ,ログ`

### プロモーション用テキスト（170文字以内：85文字）

`彼氏・彼女と一緒にいる時間を自動記録！記念日カウント・共有カレンダー・アルバム・やりたいことリスト・日本＆世界制覇マップまで、ふたりの思い出を丸ごと残せるカップルアプリ。`

### Description（説明文）

```text
デートの帰りに「今日は何時間一緒にいた？」をひと目で振り返れる。OurHoursは、ペア設定した彼氏・彼女のiPhoneが近くにいる時間をBluetoothで自動記録し、ふたりの思い出を丸ごと残せるカップル専用アプリです。

■ 一緒にいる時間を自動記録＆シャボン玉きせかえ・ホーム飾り
近くにいる間はタイマーが自動で進み、ホームのシャボン玉が少しずつ大きくなります。記念日を登録すれば「付き合って何日目」かもすぐわかります。
累計時間や23の季節イベント・記念日・ミッション達成で、色・表情・メイク・帽子などのシャボン玉パーツや、ホーム画面を彩る「ホーム飾り」（オーラ・空の飾り・パーティクル・称号バッジ）が次々解放されます。

■ ふたりカレンダー・24時間タイムライン＆旅行プラン
カレンダーには日ごとの合計時間、連泊のつながり、記念日・誕生日のマークが並びます。日付をタップすれば24時間タイムラインで1分単位の編集・結合・ひとことメモの共有が可能。デートや旅行の予定、持ち物リストも一緒に管理できます。

■ 共有アルバム＆思い出マップ（日本47都道府県・世界制覇マップ）
ふたりで追加した写真・動画は旅行やイベント期間ごとに自動整理されます。位置情報付きの写真や場所タグを残せば、思い出マップで行った場所を振り返れるほか、日本47都道府県と世界地図の制覇状況もひと目でわかります。

■ やりたいことリスト＆23種の自動達成ミッション
行きたいお店や叶えたい約束をふたりで共有し、達成した日や感想、複数の写真・動画と一緒に記録できます。普段の記録に合わせて23種類のミッションが自動で達成され、通知や限定報酬でふたりの毎日がもっと楽しくなります。

■ ふたりだけの安心プライバシー設計
QRコードでペア設定すると、すべての時間記録・予定・メモ・やりたいこと・写真・動画は端末で暗号化され、iCloud経由で相手とだけ同期します。
位置情報による記録補完は任意です。現在地のリアルタイム共有や、記録補完用の位置ログを地図に表示することは一切ありません（思い出マップに表示するのは、自分で追加した写真・場所タグのみです）。広告や第三者によるトラッキングもありません。

■ OurHours Plus（任意アップグレード・1人の購入でふたりとも使える）
自動出会い記録・カレンダー・タイムライン・思い出マップ・日本＆世界制覇マップ・やりたいことリスト・23種のミッションなど基本機能はすべて無料でご利用いただけます。
OurHours Plus に加入すると、写真・動画の無制限保存、月間・年間ふたりレポート、ホーム画面／ロック画面ウィジェット、Plus限定のシャボン玉パーツ・ホーム飾りが解放され、ペア設定した相手にも追加料金なしで自動共有されます。
・年間プラン（7日間無料トライアル付き）／月間プラン：更新日の24時間前までに解約しない限り自動更新されます。管理・解約はiPhoneの「設定」→「Apple Account」→「サブスクリプション」から行えます。
・買い切りプラン：1回のお支払いで期限なく利用できます。

利用規約（Apple 標準 EULA）: https://www.apple.com/legal/internet-services/itunes/dev/stdeula/
プライバシーポリシー: https://inazumimakoto.github.io/OurHours/privacy.html
```

---

## 4. App Store テキスト（English (U.S.) — クロスローカライズ）

### App Name (30 characters max: 30 chars)

`OurHours: Couple Time & Memory`

### Subtitle (30 characters max: 27 chars)

`Anniversary, Calendar & Map`

### Keywords (100 characters max: 100 chars)

`boyfriend,girlfriend,partner,love,dday,tracker,timer,shared,album,photo,bucket list,travel,date,note`

### Promotional Text (170 characters max: 158 chars)

`Automatically track time spent together with Bluetooth. Enjoy shared calendars, encrypted albums, couple bucket lists, missions, and a Japan & World travel map.`

### Description

```text
OurHours uses Bluetooth to record how long you spend together when your paired iPhones are nearby. While you’re together, your bubbles grow alongside a live timer, showing how many days you’ve been together.

- Dress Up Your Bubbles & Home Screen: Unlock new colors, expressions (including custom rotation), makeup, ears, headwear, outfits, eyewear, and multi-moles—plus 4 combinable Home Decoration slots (auras, sky motifs, particles, and milestone/mission badges).
- Couple Tab — Bucket List & 23 Auto Missions: Share a bucket list with built-in ideas, reflect on completed dates with linked photos/videos, and automatically clear 23 missions with optional achievement notifications.
- Calendar, 24h Timeline & Trip Plans: View daily totals and multi-day streaks, adjust sessions to the minute, share daily notes, and plan dates or trips with separate to-do and packing checklists.
- Encrypted Album & Japan/World Conquest Map: Add photos, videos, and place tags—automatically organized into trip & event albums and viewable on your Memory Map along with Japan 47 prefectures and World country conquest tracking.
- Private by Design: Pair by QR code to sync all records and media end-to-end encrypted through your iCloud Private Database. Optional background location assistance helps fill Bluetooth gaps and is never displayed on the map or shared live. No ads, no third-party tracking.

- OurHours Plus (Optional Upgrade — One Purchase Covers Both Partners): Core features including automatic Bluetooth encounter recording, calendar, timeline, Memory & Conquest Maps, bucket list, and 23 missions remain completely free. Upgrade to OurHours Plus for unlimited photos and videos, Monthly & Annual Couple Recaps, Home & Lock Screen Widgets, and exclusive Plus bubble themes and home decorations—automatically shared with your paired partner at no extra cost. Yearly (with a 7-day free trial) and Monthly plans auto-renew unless canceled at least 24 hours before renewal in iPhone Settings > Apple Account > Subscriptions. A one-time Lifetime option is also available.

Terms of Use (Standard EULA): https://www.apple.com/legal/internet-services/itunes/dev/stdeula/
Privacy Policy: https://inazumimakoto.github.io/OurHours/privacy.html
```

---

## 5. App Store Privacy（App プライバシーアンケート回答ガイド）

現行版のプライバシーマニフェストでは、収集するデータは「なし」、トラッキングは「なし」です。[PrivacyInfo.xcprivacy](../Apps/OurHoursiOS/Sources/PrivacyInfo.xcprivacy)
写真・動画・場所タグ・予定・やりたいことデータもすべて端末内で AES-GCM 暗号化してからペアの iCloud Private Database（`CKShare` 共有ゾーン）および暗号化アセット領域へ同期し、開発者サーバーでの収集・閲覧は行いません。

提出時には、Appleの最新基準に基づきメタデータを含めて「データの収集」と「トラッキング」の内容を確認してください。[AppleのAppプライバシー回答ガイド](https://developer.apple.com/app-store/app-privacy-details/)

---

## 6. スクリーンショット一覧（10枚）

生成スクリプト [render_app_store_screenshots.py](../scripts/render_app_store_screenshots.py) により出力されます：
- 6.9インチ（`1320×2868`）: `AppStoreAssets/screenshots/01_hero.png` 〜 `10_pairing.png`
- 6.3インチ（`1206×2622`）: `AppStoreAssets/screenshots_1206x2622/01_hero.png` 〜 `10_pairing.png`

1. `01_hero.png`: パノラマヒーロー（「2人の時間を 自動で記録」）
2. `02_home.png`: ホーム画面（タイマー・付き合って日数・シャボン玉・ホーム飾り）
3. `03_calendar.png`: カレンダー（日別・連泊表示・予定カード）
4. `04_couple.png`: ふたりタブ（「やりたいことも 思い出もふたりで」）
5. `05_conquest.png`: 制覇マップ（「日本47都道府県も ふたりで制覇マップ」）
6. `06_map.png`: 思い出マップ（「行った場所が 思い出マップに」）
7. `07_album.png`: アルバム（「旅行アルバムと 写真・動画を共有」）
8. `08_customizer.png`: きせかえ＆ホーム飾り（「シャボン玉も ホームもきせかえ」）
9. `09_timeline.png`: 日別タイムライン（「1分単位で編集 写真もメモも1日に」）
10. `10_pairing.png`: QRコードペア設定（「QRコードで かんたんペア設定」）

---

## 7. App Review Notes（審査メモ：日英併記）

App Store Connect の **App Review の情報 → メモ** にそのまま貼り付けてください：

```text
Thank you for reviewing OurHours v1.3.0!

1. Single-Device Review Walkthrough (No Second Phone Required):
- After launching the app, step through onboarding or tap "スキップ" (Skip), OR on the pairing step tap "今はひとりで始める" (Start alone for now).
- Home tab: View the live bubble scene and tap the top-left customizer button to inspect Bubble Customization and 4-slot Home Decorations (Plus-exclusive items display a lock badge and open the OurHours Plus paywall on tap).
- Calendar tab: Add or view manual sessions, tap "+" to add a trip/date plan with separate to-do & packing lists, tap any day to view/edit its 24h timeline/memo/place tags/photos, and tap "レポート" in the header to inspect the Monthly/Annual Couple Recap entry point.
- Album tab: Import photos from the photo picker (video upload and >300 photos prompt OurHours Plus), view automatic Trip/Event albums, and filter by media type or date.
- Map tab: View pins created strictly from user-added photos and place tags, and tap the conquest pill to view Japan 47 Prefectures and World Conquest Maps.
- Couple ("ふたり") tab: Manage shared Bucket List ("やりたいこと") items and inspect the 23 automatic Missions.
- Widget Extension (OurHoursWidget): Supports Home Screen Small/Medium and Lock Screen Circular/Rectangular/Inline families via App Group `group.io.github.inazumimakoto.OurHours`.

2. OurHours Plus (StoreKit 2 IAP & Auto-Renewable Subscriptions):
- Access the paywall from Settings -> "OurHours Plus を見る", or by tapping any Plus feature (video upload, >300 photos, locked Plus cosmetics, Couple Recap, or locked Widget deep link `ourhours://plus/widget`).
- Uses Apple StoreKit 2 exclusively (no external payment SDK):
  * `io.github.inazumimakoto.OurHours.plus.yearly` (Auto-Renewable, 1 Year, 7-day free trial)
  * `io.github.inazumimakoto.OurHours.plus.monthly` (Auto-Renewable, 1 Month)
  * `io.github.inazumimakoto.OurHours.plus.lifetime` (Non-Consumable, Family Sharing enabled)
- The paywall clearly shows localized StoreKit prices, auto-renewal & cancellation terms, "購入を復元" (Restore Purchases), Manage Subscriptions, Apple Standard EULA (`https://www.apple.com/legal/internet-services/itunes/dev/stdeula/`), and Privacy Policy (`https://inazumimakoto.github.io/OurHours/privacy.html`).
- Partner Sharing: When paired via QR code, one partner's active Plus entitlement is synced end-to-end encrypted inside CloudKit Private DB (`SyncedRoleProfile`) so the paired partner also receives Plus without double billing.

3. Two-Device Pairing Walkthrough (Optional):
- On Device A (Settings -> "ペアを設定する" or Onboarding Pairing), generate an invite QR containing the 256-bit E2EE key and iCloud share URL; scan on Device B for mutual BLE authentication and E2EE CloudKit sync.

4. Background Modes & Encryption Compliance:
- `bluetooth-central` / `bluetooth-peripheral`: Mutual auth and automatic shared duration recording while backgrounded.
- `location`: Optional BLE fallback (can be disabled in Settings); never shared live and never plotted on the Memory Map.
- `fetch` / `processing` / `remote-notification`: Silent CloudKit pushes (`CKDatabaseSubscription`), lightweight background refresh, and charging-only (`requiresExternalPower = true`) full sync (`io.github.inazumimakoto.OurHours.processing`).
- Encryption: Uses only Apple CryptoKit (AES-GCM / HKDF) and system Keychain/CloudKit; exempt (`ITSAppUsesNonExemptEncryption = NO`).

---
【日本語補足】
・1台のみでもオンボーディング「今はひとりで始める」から全タブおよび「設定 → OurHours Plus を見る」（StoreKit 2 課金画面・利用規約・プライバシーポリシー・購入を復元）を確認できます。
・思い出マップに表示されるのはユーザーが明示的に追加した写真と場所タグのみです。記録補完用の位置ログを地図に出したり、現在地をリアルタイム共有したりすることはありません。
```

---

## 8. 提出前チェックリスト
1. **GitHub Pages 更新確認**:
   - `/docs` 配下の `index.html`, `privacy.html`, `support.html` の最新内容が `main` に反映されていること
2. **CloudKit Dashboard 本番スキーマ（Production）確認**:
   - CloudKit Console (`iCloud.io.github.inazumimakoto.OurHours`) に以下 4 レコードタイプが Production へデプロイ済みであること:
     - `PairSpaceBootstrap`
     - `PairSharedJournal`
     - `PairDayPresence`
     - `PairEncryptedAsset`
3. **Xcode Archive & App Store Connect 提出 / `asc` CLI 同期**:
   - `scripts/asc_sync_metadata.sh`（または Xcode Organizer → Archive → Distribute App）で `1.2.1` (Build `4`) と10枚のスクリーンショット・日本語/英語(US)テキストを同期して提出。
