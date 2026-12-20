# OurHours バックグラウンド電力設計 全面見直し仕様書（案1：軽量サイレントプッシュ採用）

- 作成日: 2026-11-26
- 対象診断ログ: `OurHours.json`（11/22〜11/26、4,229件のイベント・25セッション）
- 設計方針: **案1（軽量サイレントプッシュ採用）** — 移動中のバックグラウンド通信・GPS・BLE再起動をゼロにし、フォアグラウンドおよび節目イベント時のアップロードからのみ軽量サイレントプッシュを1回発火して事後補完の突き合わせを行う。

---

## 1. 背景と実測データに基づく根本原因（Why この再設計が必要か）

実機診断ログ `OurHours.json` の解析から、バッテリー急減は単一バグではなく **「同席中のBLE再認証ループ」** と **「屋外・離席中の位置イベント〜CloudKit〜GPS〜BLE再探索連鎖」** という2つの構造的問題が独立して発生していたことが判明した。

### 1.1 実測された2つの消費パターン

1. **パターンA：屋外移動中（BLE認証 0回でも激減）**
   - `11/26 10:09–12:10 JST`：**85% → 30%（27.3 pt/hr）**。
   - この間 BLE認証成功は **0回**。代わりに位置イベント起因の `backgroundWake` が 18件（SLC 8 / geofenceExit 4 / visitArrival 3 / visitDeparture 3）記録された。
   - ログ全体でも `backgroundWake` 143件中 142件が位置起点（SLC 107、250mジオフェンス退出 17、Visit到着/出発 各9）で、分あたり最大 12件集中し、143件中 141件が `recovered=false`（何も壊れていないのに毎回無線再起動・ログ書き込みだけを実行）だった。
2. **パターンB：同席中のバックグラウンド（17秒周期のBLE再認証＋同期ディスク書き込みループ）**
   - `11/25 17:21–21:00 JST`：**100% → 25%（20.6 pt/hr）**（BG認証成功 751件 / 838件中814件がBG）。
   - `11/25 21:35–22:35 JST`：**35% → 10%（25.0 pt/hr）**（BG認証成功 212/212件がBG）。
   - 同一ピアの `peripheral/restoredConnection` だけで 2,780件（総イベントの 65.7%）、中央値 **17秒**（`authTimeout 6s + cooldown 10s + 再接続 ~1s = 17s`）。
   - 前夜 `11/24` には同一ピアで `peripheralAuthFailed (expired)` が約2時間にわたり **415回連続**（430件が17秒間隔）発生。

### 1.2 コード上の5つの根本欠陥

1. **Peripheral 側 `0x00` Hello 再要求の無防備（17秒ループの核）**
   - `OurHoursBLEEngine.swift` の `didReceiveWrite`（`Data([0x00])`）が、進行中ハンドシェイクの有無・既認証状態・直前タイムアウト履歴を一切見ず、`peripheralPeers[id] = nil` で即座に上書きして `startPeripheralAuth` を開始していた。
   - Peripheral 側にピア単位の失敗バックオフが無かったため、電波減衰や相手側古いビルドからの再試行を 17 秒周期で無限に受け付け続けた。
2. **Central クールダウン中の `BLEBackgroundTask` 保持と Wake によるバックオフ破壊**
   - `enterCooldown` が `duration <= 15` のとき毎回 `BLEBackgroundTask`（`UIBackgroundTask`）を取得して最大 15秒CPUを起床させたままにしていた。
   - せっかく Central 側に `10s -> 30s -> 90s -> 300s` の指数バックオフがあっても、位置コールバックが `handleBackgroundWake` を呼ぶたびに `clearCooldown(for: knownID)` が走り、バックオフが即リセットされていた。
   - さらに `handleBackgroundWake` は健全にスキャン継続中でも毎回 `centralManager?.stopScan()` + `refreshRadios()` + 同期ファイル追記（`EncounterLogStore.appendEvent`）を行っていた。
3. **250m 動的ジオフェンス + バックグラウンド GPS (`requestLocation`) の濫発**
   - `LocationPresenceMonitor` が `SLC` + `CLVisit` に加えて 250m の `CLCircularRegion` を移動のたびに張り替え、退出（`didExitRegion`）や粗精度受信のたびに `requestFreshFix`（バックグラウンド `UIBackgroundTask` 付き GPS 測位）を起動していた。
   - BLE セッションの開始/終了時にも `refreshLocationOnBLETransitionIfNeeded` が `requestFreshFix` を呼び、`handleRemoteCloudKitPush`（3秒GPS）・`handleBackgroundAppRefresh`（5秒GPS・最早30分間隔）もGPSを動かしていた。
4. **移動毎のバックグラウンド CloudKit 全件同期 + 42レコード取得バグ**
   - `handleCapturedVisit` / `handleCapturedPoint` が毎回 `recomputeMatches` と `scheduleLocationSync`（バックグラウンド時は **250ms 遅延** + `UIBackgroundTask`）を呼び、歩行や電車移動のたびにセルラー通信で iCloud へ書き込んでいた。
   - `CloudKitLocationSync.sync` は毎回 14日×2＝28レコードを取得し、さらに `if remoteOwnBuckets.count < uploadKeys.count` のバグ（利用開始14日未満や欠測日がある限り常に true）により publicDB レガシー 14レコードまで毎回追加フェッチしていた（計42レコード/回）。
5. **サイレントプッシュのピンポン増幅**
   - 自分のバックグラウンド移動が CloudKit へアップロードされると相手へサイレントプッシュが飛び、起きた相手が `handleBackgroundWake`（BLE再起動）＋ 3秒GPS測位 ＋ `syncLocationNow`（42レコード取得＆更新）を実行し、双方向のバックグラウンド連鎖を引き起こしていた。

---

## 2. 設計目標と4つの実生活シナリオ（Why こう設計するのか）

OurHours は「ふたりが同じ場所に一緒にいた時間」を記録するアプリであり、移動中の位置をリアルタイムに相手に送り続けるアプリではない。バックグラウンドでの内部状態は **Together（BLE アクティブリンクあり）** と **Apart（BLE アクティブリンクなし）** の2状態のみとし、4シナリオすべてを破綻なく最小電力でカバーする。

### シナリオ①：お互いが同じ家にいる（Together）
- **BLE**: Central/Peripheral 間で **1本のアクティブリンクを維持** し、認証は接続あたり1回だけ行う。`activeLinks` が存在する間はスキャン停止・無用な再広告抑止・リンク中の位置由来 wake を完全無視する。同じ接続上で万一重複 `0x00` や再認証要求が連発しても、1回目の正当な復帰救済を除きバックオフで即遮断する。
- **位置**: `CLVisit` と `SLC` の登録自体は維持し（iOS がシステムレベルで保持する滞在/移動イベントを ~1ms でローカル保存するだけ）、GPS `requestLocation`・CloudKit同期・`recomputeMatches`・BLE再探索は **一切動かさない**。

### シナリオ②：片方が外出している（One away）
- **BLE（正常切断とクールダウンなし待機）**: 相手が外に出て BLE が切れるのは正常な物理的離脱でありエラーではない。`isReconnecting == true` なら `CBConnectPeripheralOptionEnableAutoReconnect` により OS の Bluetooth コントローラ側で超低電力のハードウェア待機に入り、完全に切れた場合もスキャンは Bluetooth コントローラにオフロードされてアプリプロセス自体はディープスリープできる。
- **なぜ「帰宅時」にクールダウン待ちで遅れないのか**:
  - 外出中の単純切断は失敗ではないため、クールダウン（指数バックオフ）にはそもそも入らない。
  - **真の失敗（タイムアウト/接続失敗）に対するバックオフ**：玄関やエレベーター等の一時的な電波途絶・トイレ離席はまず **10秒** でリトライし、本当に離れて連続失敗する場合のみ `10s -> 30s -> 90s -> 300s`（最大5分）へ伸ばす。
  - **アプリ（iOS BLE）が起床するトリガの多層構え**: 帰宅して相手のペリフェラル広告が見える・または相手側 Central がこちらに `didSubscribeTo` してきた瞬間、あるいは `AutoReconnect` による物理リンク確立、もしくはフォアグラウンド起動時には安全に再接続が成立する。加えて本設計では「外出中の無関係な位置イベントが Central の正当なバックオフを破壊しない」「Bluetoothが本当に死んでいない限り位置イベントでスキャンを再起動しない」ことで電力を守りつつ、必要な時（接続成功・フォアグラウンド復帰・期限切れ自然経過）には即復帰する。
- **位置**: 外出側の端末は `CLVisit` + `SLC` で自分のローカル `LocationTimelineStore` にのみ保存する。移動中に GPS を叩かず、iCloud にも一切アップロードしないため、相手側の端末にもサイレントプッシュが飛ばない。

### シナリオ③：お互いが外出して離れている（Both outdoors apart）
- 両端末とも位置監視は OS 管理のパッシブな `CLVisit` + `SLC` ローカル追記のみ、CloudKit 通信ゼロ、バックグラウンド GPS ゼロ、`BGAppRefresh` は4時間間隔、250mジオフェンス撤廃。
- **街での偶然の再会**: 両端末の CoreBluetooth 状態復元 + サービスUUIDフィルタ付きスキャンは継続しているため、近づけば BLE コントローラが自動検出しバックグラウンドのまま接続・認証してセッションを開始する。

### シナリオ④：お互いが一緒に外出している（Both outdoors together）
- **主記録は BLE**：電車や徒歩で移動しても、互いの距離が近く BLE が維持されている限りセッションは切れずに継続する。
- **途切れた場合の事後補完**: 地下・人混み・OS によるバックグラウンドプロセス終了などで BLE が途切れても、両端末がオフラインで（通信も GPS も使わず）ローカル保存していた `CLVisit` + `SLC` の到着・出発時刻を、以下のタイミングで持ち寄り `LocationProximityMatcher` が事後補完する：
  1. どちらかがアプリをフォアグラウンドで開いたとき（`handleForegroundActivation`）
  2. BLE セッションが完了し未送信差分があるとき（10分クールダウン付き）
  3. 充電中の夜間メンテナンス（`BGProcessingTask`, `requiresExternalPower = true`）
  4. **案1：軽量サイレントプッシュ** — 上記 1〜3 でパートナー A が iCloud へアップロードしたタイミングでのみパートナー B へ 1 回サイレントプッシュが届き、B のローカル未送信バケットと突合して完結する。

### 案1（軽量サイレントプッシュ）の収束保証とピンポン防止
- 移動中のアップロードを撤廃したため、**誰もアプリを開かず外を歩いている間はサイレントプッシュは 1 回も発生しない**。
- パートナー A がフォアグラウンドでアプリを開いた等により `CloudKitLocationSync` が `didUploadLocalChanges = true` で書き込んだときのみ、CloudKit サブスクリプション経由で B にサイレントプッシュが 1 通届く。
- 起きた B の `handleRemoteCloudKitPush()` は：
  - **BLE を起こさない**（`handleBackgroundWake` を呼ばない）。
  - **GPS を叩かない**（`requestFreshFixAndWait` を呼ばない）。
  - **5分クールダウン（300秒）** のチェック後、`.incremental` モードで **未送信のローカル差分日 + 直近2日分の相手日** だけを同期する。
  - B にローカル未送信がなければ B は 0件保存（書き込みゼロ）で終了するためプッシュは跳ね返らない。B にローカル未送信があった場合も、1回書き込んで A 側で既に同じ内容になった時点で次回の保存は 0 件となり、**最大1往復で確実に停止** する。

---

## 3. モジュール別 詳細設計と実装境界

ファイル所有権を **完全に排他的** に分離する：
- **Astra (`Packages/OurHoursCore/`)**: BLE エンジン・定数・コアユニットテストのみを編集。`Apps/` は触らない。
- **Sol (`Apps/OurHoursiOS/`)**: 位置監視・CloudKit位置同期・`AppModel`・`OurHoursiOSApp`・`Info.plist` のみを編集。`Packages/OurHoursCore/` は触らない。

---

### 3.1 Astra 担当：`Packages/OurHoursCore/`（BLE層の完全安定化）

#### 対象ファイル
- `Packages/OurHoursCore/Sources/OurHoursCore/BLE/BLEConstants.swift`
- `Packages/OurHoursCore/Sources/OurHoursCore/BLE/OurHoursBLEEngine.swift`
- `Packages/OurHoursCore/Tests/OurHoursCoreTests/OurHoursBLEEngineTests.swift`

#### 互換性・不変条件（絶対に壊さないこと）
1. 既存の `BLEConstants` 定数（`authTimeoutSeconds = 6`, `launchReconnectGraceSeconds = 25`, `activeSessionHeartbeatSeconds = 180`, `terminatedSessionResumeWindowSeconds = 600`, `failedPeerCooldownSeconds = 300`, `knownPeerConnectionFailureCooldownSeconds = 10`, `knownPeerAuthFailureCooldownSeconds = 10`, `invalidHandleRediscoveryDelaySeconds = 0.6`）の値は **変更禁止**（`OurHoursBLEEngineTests` が直接アサートしているため）。
2. `OurHoursBLEEngine` の公開API（`handleForegroundActivation()`, `handleBackgroundWake(source:)`, `start()` 等）のシグネチャを維持する。
3. `Packages/OurHoursCore/Sources/OurHoursCore/Location/LocationPresenceModels.swift`（特に `LocationSampleSource.geofenceExit`）は既存 JSON 互換性のため触らない。
4. `OurHoursMacPeer`（macOS ビルド）を壊さないよう、UIKit / バックグラウンドタスク依存は `#if os(iOS)` で保護する。

#### 詳細仕様

1. **`BLEConstants.swift` への新定数追加**
   - `public static let backgroundWakeMinimumIntervalSeconds: TimeInterval = 60`（異なる source をまたぐバックグラウンド起床の最小間隔）
   - `public static let peripheralReauthBurstWindowSeconds: TimeInterval = 60`（同一ピアの認証済みアクティブリンク上でバーストと判定する時間窓）
   - `public static let peripheralReauthCooldownBaseSeconds: TimeInterval = 30`（アクティブリンク上での過剰再認証バーストに対する初回クールダウン秒数）

2. **Peripheral 側 `0x00` Hello Solicitation の重複抑制と再認証バックオフ (`OurHoursBLEEngine.swift`)**
   - 保持状態を追加：
     - `private var peripheralConsecutiveFailureCount: [UUID: Int] = [:]`
     - `private var peripheralFailureCooldowns: [UUID: Date] = [:]`
     - `private var peripheralLastAuthAt: [UUID: Date] = [:]`
     - `private var peripheralActiveReauthCount: [UUID: Int] = [:]`
     - `private var peripheralReauthLoggedCooldowns: Set<UUID> = []`（または同様のログスパム抑止フラグ）
   - **Pure helper 関数**（テスト用に `static` で定義）：
     - `static func peripheralFailureCooldown(error: any Error, consecutiveFailures: Int = 1) -> TimeInterval`
       - `error` が `AuthError` かつ `!= .expired`（暗号鍵不一致・エポック不正・ロール不正・長さ不正等）の場合は即 `BLEConstants.failedPeerCooldownSeconds`（300s）。
       - それ以外（`.expired` や転送エラー等）は `backoffCooldown(base: BLEConstants.knownPeerAuthFailureCooldownSeconds, consecutiveFailures: consecutiveFailures)`（`10s -> 30s -> 90s -> 300s`）。
     - `static func peripheralActiveReauthCooldown(consecutiveReauths: Int) -> TimeInterval`
       - アクティブリンク上の1回目は呼び出し側で許可し、バースト2回目以降（引数 `consecutiveReauths >= 1` またはバースト超過カウントで指定、実装とテストを明確に揃えること：例 `burstFailures = max(1, count - 1)` に対し `backoffCooldown(base: BLEConstants.peripheralReauthCooldownBaseSeconds, consecutiveFailures: burstFailures)` で `30s -> 90s -> 300s`）。
   - `startPeripheralAuth(_ central: CBCentral, path: ConnectionPath)` へのガード：
     - 冒頭で `purgeExpiredPeripheralCooldowns(now:)` または `isPeripheralInCooldown(id, now:)` をチェックし、クールダウン中なら何もしない。
   - `peripheralManager(_:didSubscribeTo:)`：
     - クールダウン中（`isPeripheralInCooldown(central.identifier)`）なら `startPeripheralAuth` を呼ばない。
   - `peripheralManager(_:didReceiveWrite:)` の `Data([0x00])` 分岐（最重要）：
     1. `!canRecord` -> `.insufficientAuthentication` を返して終了。
     2. **進行中ハンドシェイクの重複吸収**: `if let existing = peripheralPeers[id], existing.handshake != nil, let startedAt = existing.authStartedAt, now.timeIntervalSince(startedAt) < BLEConstants.authTimeoutSeconds` の場合：
        - 既存状態を **絶対に破棄せず**、`peripheral.respond(to: request, withResult: .success)` のみ返して早期リターンする（Central や iOS GATT スタックの二重書き込み・同時接続による状態リセットを防止）。
     3. **Peripheral 失敗/バーストクールダウン中**: `if isPeripheralInCooldown(id, now: now)` の場合：
        - `peripheral.respond(to: request, withResult: .insufficientAuthentication)` を返して終了（クールダウン突入時のみ1回エラー/制御ログを出し、クールダウン中の後続リトライではログ追記すら行わない）。
     4. **認証済みアクティブリンクでのバースト再認証抑止**:
        - `coordinator.activeLinks.contains(.peripheral(id))` かつ `launchReconciled == true` のとき：
          - 前回 `peripheralLastAuthAt[id]` から `BLEConstants.peripheralReauthBurstWindowSeconds`（60秒）以内であれば `let burst = (peripheralActiveReauthCount[id] ?? 0) + 1; peripheralActiveReauthCount[id] = burst` とする。
          - `burst == 1`（窓内の初回）：正当な相手側アプリ再起動/復元ケースを遅延ゼロで救済するため `.success` を返し、`peripheralPeers[id] = nil` の上 `startPeripheralAuth(request.central, path: .restoredConnection)` を許可する。
          - `burst >= 2`（60秒以内に連続して再認証要求が来た＝17秒ループ徴候）：`Self.peripheralActiveReauthCooldown(...)`（30s -> 90s -> 300s）で `peripheralFailureCooldowns[id]` を設定し、`peripheralPeers[id] = nil`、`peripheral.respond(to: request, withResult: .insufficientAuthentication)` を返して `startPeripheralAuth` をブロックする（`record(.auth, "peripheralReauthThrottled", ...)` をクールダウン開始時に記録）。
        - 60秒より前（または未記録）なら `peripheralActiveReauthCount[id] = 0` として通常通り許可する。
   - `failPeripheralAuth(_ id: UUID, error: any Error)`:
     - `let failures = (peripheralConsecutiveFailureCount[id] ?? 0) + 1`
     - `peripheralConsecutiveFailureCount[id] = failures`
     - `let cooldown = Self.peripheralFailureCooldown(error: error, consecutiveFailures: failures)`
     - `peripheralFailureCooldowns[id] = Date().addingTimeInterval(cooldown)`
     - `recordError(.auth, "peripheralAuthFailed", error, metadata: ["peerID": id.uuidString, "cooldownSeconds": String(Int(cooldown)), "failures": String(failures)])`
   - クリア規則：
     - `authenticated(.peripheral(id), path:)` 成功時：`peripheralConsecutiveFailureCount[id] = nil`, `peripheralFailureCooldowns[id] = nil`, `peripheralLastAuthAt[id] = now`, `peripheralReauthLoggedCooldowns.remove(id)`。また 60秒窓外（`lastAuth` 更新前の判定またはタイマーで）`peripheralActiveReauthCount` が暴走しないよう管理（※注意：`authenticated` 成功時に毎回 `peripheralActiveReauthCount[id] = nil` にしてしまうと、`didReceiveWrite` -> `startPeripheralAuth` -> `authenticated` が毎回通る場合＝古い相手ビルドが成功後に17秒ごとに再要求してくるパターンB（11/25の2,780件すべて成功！）を止められなくなるため、**`peripheralActiveReauthCount[id]` は「最後に 60 秒以上空いて落ち着いた時」「アンペア時」「ログ消去時」「フォアグラウンド活性化時」にリセットし、`authenticated` 成功ではリセットしない** こと！これこそパターンB（11/25の成功ループ）を止める最重要設計である）。
     - `didUnsubscribeFrom` では `peripheralFailureCooldowns` / `peripheralConsecutiveFailureCount` / `peripheralActiveReauthCount` を消さない（再購読ループ対策）。
     - `clearAllCooldowns()`・`clearLogs()`・`tearDownLinks()` で関連 dictionary/set を適切にリセットする（注意：`tearDownLinks()` は停止/アンペア時に呼ばれるのでクリア可、`refreshOnActivation(isForegroundCheck: true)` は `clearAllCooldowns()` 経由で全クリアする）。

3. **Central 側バックグラウンド電力改善 (`OurHoursBLEEngine.swift`)**
   - `enterCooldown(_ id: UUID, duration:)`:
     - `cooldownBackgroundTasks` フィールド、`deinit`/`clearCooldown`/`purgeExpiredCooldowns`/`clearAllCooldowns`/`enterCooldown` 内の `BLEBackgroundTask(name: "OurHoursBLECooldownRetry")` 生成・保持を **完全削除** する。
     - Why: クールダウン待ちの 10〜15秒間 `UIBackgroundTask` でアプリを起こし続けると、iOS がプロセスをサスペンドできず電池が削られるため。`queue.asyncAfter` はプロセスが起きている間だけ動き、サスペンドされた場合は次回起床時（スキャン発見・AutoReconnect・フォアグラウンド等）に `isInCooldown` / `purgeExpiredCooldowns` の `Date()` 比較で自動的に解除される。
   - **`helloSolicited` の発行理由メタデータ追加**:
     - `didDiscoverCharacteristicsFor` 内の `helloSolicited`: `metadata: ["peerID": peerID.uuidString, "reason": "existingSubscription"]`
     - `didUpdateNotificationStateFor` 内の `helloSolicited`: `metadata: ["peerID": id.uuidString, "reason": "subscribeSilence"]`

4. **`handleBackgroundWake(source:)` の非破壊化・バックオフ保護・クロスソース間引き (`OurHoursBLEEngine.swift`)**
   - `private var lastBackgroundWakeAt: Date?` を追加（`clearLogs`・`unpair`・`handleForegroundActivation` でリセットしてもよいし、フォアグラウンド復帰時は `isForegroundCheck == true` が別分岐なので邪魔しない）。
   - `refreshOnActivation(kind:message:source:extraMetadata:)` の挙動を厳格化：
     - `let isForegroundCheck = (source == "foregroundCheck")`
     - **バックグラウンド起床時のクロスソース間引き**:
       - `!isForegroundCheck && source != "launchLocation"` の場合、直近 `lastBackgroundWakeAt` から `BLEConstants.backgroundWakeMinimumIntervalSeconds`（60秒）未満なら即リターン（何もせず、ログも書かない）。
       - ※ `launchLocation` はOSコールドブート復旧なので間引かず、かつ既存の単体テスト `handleBackgroundWake(source: "locationVisit")` 1回目も即通過する（2回目以降の別ソース連打は60秒以内で吸収）。
       - バックグラウンド実行を通過したら `lastBackgroundWakeAt = now`。
     - **Together 状態（`!coordinator.activeLinks.isEmpty`）のバックグラウンド保護**:
       - `!isForegroundCheck && !coordinator.activeLinks.isEmpty` なら、タイムアウト済み孤立ハンドシェイクの後始末以外はラジオ操作・スキャン停止/再開・`backgroundWake` ログ書き込みを一切せず早期リターンする。
     - **クールダウンの保護（絶対ルール）**:
       - `if isForegroundCheck` のときのみ `clearAllCooldowns()`（Central + Peripheral 両方の失敗回数・クールダウン・バースト再認証カウンタ・再購読フラグすべて）をクリアする。
       - **`else`（バックグラウンド起床時）の `clearCooldown(for: knownID)` を完全削除する！** 代わりに既に実行済みの `purgeExpiredCooldowns(now: now)` と新規 `purgeExpiredPeripheralCooldowns(now: now)` により、時刻が過ぎた期限切れクールダウンだけを自然に回収する。
     - **健全スキャンの非破壊と no-op ログ抑制**:
       - `!coordinator.activeLinks.isEmpty` でなく、`canRecord && coordinator.activeLinks.isEmpty` のとき：
         - `isForegroundCheck == true`: 従来通り `if centralManager?.isScanning == true { centralManager?.stopScan() }` の上 `refreshRadios()`・`foregroundRefresh` ログ記録（既存通りフォアグラウンドの明示リフレッシュは維持）。
         - `isForegroundCheck == false`（バックグラウンド起床）：
           - **健全な `centralManager?.isScanning == true` を絶対に `stopScan()` しない！**（`recoveredSomething` が true でクールダウン解除後の再発見が必要な場合だけ例外的にスキャン再開してもよいが、通常 `isScanning == true` なら維持する）。
           - 起動・再開が本当に必要かを判定：
             - `let managersNotStarted = (centralManager == nil || peripheralManager == nil)`
             - `let centralNeedsStart = centralManager?.state == .poweredOn && scanningOverrideEnabled && centralManager?.isScanning != true`
             - `let peripheralNeedsStart = peripheralManager?.state == .poweredOn && advertisingOverrideEnabled && (!servicePublished || (!advertisingStarting && peripheralManager?.isAdvertising != true))`
             - `if recoveredSomething || centralNeedsStart || peripheralNeedsStart`: `refreshRadios()` を呼ぶ。
             - `if recoveredSomething || centralNeedsStart || peripheralNeedsStart || managersNotStarted`: `record(.lifecycle, kind, message, metadata: metadata)` を記録し、`reconcileLaunchIfReady()` と `publish()` を呼ぶ。
             - **上記すべて false（＝何も異常がなく、スキャンも広告も普通に生きている健全状態）**：`backgroundWake (recovered=false)` をログにも書かず、ディスクI/Oゼロで何もしない！
             - ※注意：`managersNotStarted` を含めることで、`engine.start()` を呼ばないユニットテスト（`OurHoursBLEEngineTests.foregroundActivationRunsSafelyForUnpairedAndPairedEngines` 等）での `handleBackgroundWake(source: "locationVisit")` 期待値（`events` に `backgroundWake` が入ること）も完全に互換維持される。

5. **ユニットテスト追加 (`OurHoursBLEEngineTests.swift`)**
   - 既存テストをすべて通した上で、以下を追加検証する：
     - `peripheralFailureCooldown`: known/unknown/error種別別の `10 -> 30 -> 90 -> 300` と暗号エラー即 `300`。
     - `peripheralActiveReauthCooldown`: `30 -> 90 -> 300` 上限。
     - `backgroundWakeDoesNotClearCooldownAndThrottlesAcrossSources`: 2回目の別sourceバックグラウンドwakeが60秒窓で抑止されること、`handleBackgroundWake` 後に既知/失敗状態が変わらないこと、かつ `handleForegroundActivation` は `foregroundRefresh` を行い安全に動作すること。
     - `swift test --package-path Packages/OurHoursCore` で全テスト通過を必須とする。

---

### 3.2 Sol 担当：`Apps/OurHoursiOS/`（位置・CloudKit・サイレントプッシュ案1・BGTask）

#### 対象ファイル
- `Apps/OurHoursiOS/Info.plist`
- `Apps/OurHoursiOS/Sources/LocationPresenceMonitor.swift`
- `Apps/OurHoursiOS/Sources/CloudKitLocationSync.swift`
- `Apps/OurHoursiOS/Sources/AppModel.swift`
- `Apps/OurHoursiOS/Sources/OurHoursiOSApp.swift`

#### 互換性・不変条件（絶対に壊さないこと）
1. `Packages/OurHoursCore/` 配下は一切編集しない。
2. StoreKit 2 / Plus 課金 / Entitlement 共有 / CoupleHub / Mission / HomeDecor / Paywall など Phase 1 & 2 のコードには手を触れない。
3. `LogsView.swift`・`SettingsView.swift`・`OnboardingView.swift`・`ScreenshotDemo.swift` の呼び出す `LocationMonitoring` プロトコルおよび `AppModel.syncLocationNow(requestFreshFix:)` の既存呼び出し（`requestFreshFix: true` を明示するフォアグラウンドUI操作）が壊れないよう互換性を保つ（デフォルト引数 `mode: LocationSyncMode = .full` 等を活用）。

#### 詳細仕様

1. **`LocationPresenceMonitor.swift`（250mジオフェンス撤廃・残留解除・BG GPS撤廃・15分横断間引き）**
   - **削除する要素**:
     - `anchorRadiusMeters`, `anchorRecenterThresholdMeters`, `geofenceExitFixCooldownSeconds`, `lastAnchorCoordinate`, `lastGeofenceExitFixAt`, `lastWakeAtBySource`, `updateAnchorRegionIfNeeded(...)`, `locationManager(_:didExitRegion:)`.
     - `didUpdateLocations` 内の粗精度リトライ（`else if self.accuracyAuthorization == .fullAccuracy ... requestFreshFix(...)`）— バックグラウンドで精度不足だからといって追加GPSを起こさない。
   - **残留ジオフェンスの強制掃除（重要）**:
     - `private static let legacyAnchorRegionID = "ourhours.anchor"` を残し、`clearLegacyAnchorRegion()` メソッド（`manager.monitoredRegions.filter { $0.identifier == Self.legacyAnchorRegionID }` をすべて `manager.stopMonitoring(for:)` する）を **`startMonitoring()` と `stopMonitoring()` の両方で実行する**。
     - Why: 実機に旧バージョンで登録された 250m `CLCircularRegion` が iOS の `locationd` に永続残存しているため、コードを消しただけでは OS が永遠にアプリを起動し続けてしまう。
   - **バックグラウンド GPS 完全禁止の構造的ガード**:
     - `requestFreshFix(source:preserveSource:)` および `requestFreshFixAndWait(source:timeoutSeconds:)` で `UIApplication.shared.applicationState == .background` を検査し、バックグラウンド中は `manager.requestLocation()` を **絶対に呼ばず** 即 `finishPendingFixRequest()` して return する。
     - `private var hasPendingExplicitFixRequest = false` を導入し、明示的 `requestFreshFix` 発行時に `true`、`didUpdateLocations` / `didFailWithError` / `finishPendingFixRequest` 時に `false` とすることで、パッシブ SLC 配信時に古い `pendingFixSource` が誤適用されないようにする（パッシブ時は `.significantChange`）。
   - **15分（900秒）横断ウェイク間引きと Together 時スキップ**:
     - `shouldSkipBackgroundFix` の代わりに（またはリネームして）`shouldSkipBackgroundWake: @escaping @MainActor () -> Bool = { false }` をイニシャライザに持つ（`AppModel` で `{ shouldSkipWake?() ?? false }` -> `{ self?.snapshot.activeSession != nil }` を渡す）。
     - `private static let minimumCrossSourceWakeIntervalSeconds: TimeInterval = 15 * 60`（900秒）。
     - `private var lastWakeAt = Date.distantPast`。
     - `emitWake(_ source: String)`：
       - `guard !shouldSkipBackgroundWake() else { return }`（BLEアクティブリンクあり＝Together 中は位置から BLE を一切起こさない）
       - `let now = Date.now`
       - `guard now.timeIntervalSince(lastWakeAt) >= Self.minimumCrossSourceWakeIntervalSeconds else { return }`
       - `lastWakeAt = now`
       - `onWake(source)`
   - **登録維持ポリシー**:
     - `startMonitoring()` は従来通り `startMonitoringSignificantLocationChanges()` + `startMonitoringVisits()` のみを登録し、BLE接続中も登録自体は維持して到着・出発をローカル記録する（事後補完の保険）。

2. **`CloudKitLocationSync.swift`（SHA-256 Dirty 判定 + Incremental/Full 分離 + 42レコードバグ修正）**
   - `import CryptoKit` を追加。
   - 新型定義：
     ```swift
     enum LocationSyncMode: Sendable, Equatable {
         case incremental
         case full
     }
     ```
   - `LocationSyncOutcome` に `let didUploadLocalChanges: Bool`（デフォルト `false`）を追加。
   - **SHA-256 アップロード済みダイジェスト管理**：
     - `private static func uploadedDigestsKey(for config: PairConfiguration) -> String`: `"ourhours.locationUploadedDigests.\(config.pairID.uuidString).\(config.localRole.shortCode)"`
     - `private static func legacyCheckedKey(for config: PairConfiguration) -> String`: `"ourhours.locationOwnLegacyChecked.\(PairSpaceCrypto.zoneName(for: config))"`
     - `private static func contentDigest(for bucket: DayLocationBucket) throws -> String`: `JSONEncoder`（`dateEncodingStrategy = .secondsSince1970`, `outputFormatting = [.sortedKeys]`）でエンコードしたデータの `SHA256.hash(data:)` 16進文字列。
     - `func dirtyLocalDayKeys(config: PairConfiguration, store: LocationTimelineStore, now: Date = .now) async -> [String]`：
       - 直近 `LocationTimelineStore.retentionDays`（14日）の日キーのうち、`snapshot.localBuckets[day]` が存在・非空・`role == config.localRole` であり、かつ `UserDefaults` 保存済みダイジェストと一致しない日の配列を返す。
     - `func hasPendingLocalUploads(config: PairConfiguration, store: LocationTimelineStore) async -> Bool`：`!dirtyLocalDayKeys(...) .isEmpty`
     - `static func clearLocalSyncState(for config: PairConfiguration)`：`uploadedDigestsKey`、`legacyCheckedKey`、`observationKey` を `UserDefaults` から削除する（`purgeOwnRecords` や `AppModel.clearLogs`/`unpair` から呼ぶ）。
   - **レガシー publicDB 毎回14件フェッチバグ修正**:
     - 旧コードの `if remoteOwnBuckets.count < uploadKeys.count` を削除する。
     - レガシー fallback（own/peer）は **`mode == .full` かつ `!UserDefaults.standard.bool(forKey: legacyCheckedKey)`（peer は `!observationKey`）のときのみ** 実行し、own レガシーチェックを通過したら例外なく `UserDefaults.standard.set(true, forKey: legacyCheckedKey)` を保存する。これにより二度と通常同期で publicDB を叩かない。
   - **`sync(..., mode: LocationSyncMode = .full, isPairActive: ...)` の動作**：
     - **`mode == .incremental`**：
       - `let recentRetentionKeys = LocationDayKey.recentUTCDayKeys(endingAt: now, days: LocationTimelineStore.retentionDays)`
       - `let dirtyKeys = await dirtyLocalDayKeys(config: config, store: store, now: now)`
       - `let recentPeerKeys = LocationDayKey.recentUTCDayKeys(endingAt: now, days: 2)`（今日と昨日UTCの2日分）
       - `let fetchOwnKeys = dirtyKeys`（未送信のローカル差分がなければ own レコード取得 **0件**）
       - `let fetchPeerKeys = recentRetentionKeys.filter { Set(recentPeerKeys).contains($0) || Set(dirtyKeys).contains($0) }`（最大2〜数日分）
       - `let fetchIDs = ownIDs + peerIDs`（もし `fetchIDs.isEmpty` ならネットワーク呼び出し自体スキップ可能だが、`fetchPeerKeys` に直近2日が入るので相手の新着取得は2レコードだけで済む）。
       - `didApplyRemoteChanges` が true（リモートから自分の他端末分や相手バケットに差分あり）**または `needsMatchRecompute`**（`!dirtyKeys.isEmpty`）のときだけ `store.recomputeMatches` を呼ぶ。
       - アップロード：`dirtyKeys` に含まれるバケットで `try !Self.hasSameContent(existingOwnBuckets[day], as: bucket)` のものだけ保存する。**保存成功件数 > 0 のとき `didUploadLocalChanges = true`**。
       - 保存に成功した日、および `Self.hasSameContent(existingOwnBuckets[day], as: bucket) == true` で既にサーバー反映済みと確認できた日のダイジェストを `UserDefaults` に更新し、`Set(recentRetentionKeys)` に無い古いキーを掃除する。
     - **`mode == .full`**：
       - 直近14日分の `uploadKeys` すべてを対象に own + peer をフェッチ・マージ・`recomputeMatches`・未反映日アップロード・ダイジェスト更新（14日全キー）を実行する。

3. **`AppModel.swift`（移動中クラウド同期ゼロ・案1軽量プッシュ・BGTask連携・GPS全撤去）**
   - 追加状態・定数：
     - `private static let pushLocationSyncCooldownSeconds: TimeInterval = 5 * 60`（300秒、アンチピンポンガード）
     - `private static let bleEndedLocationSyncCooldownSeconds: TimeInterval = 10 * 60`（600秒、短時間瞬断連発ガード）
     - `private static let foregroundFullLocationSyncIntervalSeconds: TimeInterval = 60 * 60`（3600秒、アプリを開くたび毎回フル42件同期しない）
     - `@ObservationIgnored private var lastPushLocationSyncAt = Date.distantPast`
     - `@ObservationIgnored private var lastBLEEndedLocationSyncAt = Date.distantPast`
     - `@ObservationIgnored private var lastFullLocationSyncAt = Date.distantPast`
     - `lastBLELocationRefreshAt`・`bleLocationRefreshCooldownSeconds`・`lastPushLocationFixAt` は不要になったため削除。
   - `LocationPresenceMonitor` 生成時：
     - `shouldSkipBackgroundWake: { shouldSkipWake?() ?? false }`（`shouldSkipWake = { [weak self] in self?.snapshot.activeSession != nil }`）を接続。
   - **各イベントハンドラの変更**：
     1. **`handleCapturedVisit` / `handleCapturedPoint`**:
        - `locationInputRevision += 1` + `locationStore.recordVisit` / `recordPoint` でローカル保存。
        - `if UIApplication.shared.applicationState == .active` のときのみ `recomputeMatches` して `locationMatchedSessions` を更新し、`scheduleLocationSync(delay: .seconds(2), mode: .incremental)` を呼ぶ。
        - **バックグラウンド (`applicationState != .active`) では `recomputeMatches` も `scheduleLocationSync` も一切呼ばない！**
     2. **`refreshLocationOnBLETransitionIfNeeded`（旧 GPS トリガを完全置換）**:
        - 名前・内容を明確化（例：`handleBLETransitionForLocationSyncIfNeeded(sessionEndedOrReconciled:isPaired:)`）。
        - **`requestFreshFix` の呼び出しを完全削除。**
        - `sessionEndedOrReconciled == true && isPaired && locationMonitor.isEnabled && isAutoRecordingEnabled` のときだけ、非同期 `Task` で「前回 `lastBLEEndedLocationSyncAt` から 10分（600秒）経過 AND `await locationSync.hasPendingLocalUploads(config: config, store: locationStore) == true`」を確認した上で、`lastBLEEndedLocationSyncAt = now` とし `scheduleLocationSync(delay: .seconds(2), mode: .incremental)` を 1 回予約する（短時間の切断再接続や位置差分ゼロ時は完全無通信）。
     3. **`handleBackgroundLocationLaunch()`**:
        - `engine.handleBackgroundWake(source: "launchLocation")` と `locationMonitor.startIfAuthorized()` のみ呼ぶ。
        - **`syncSharedHistoryNow()` と `syncLocationNow(...)` の呼び出しを削除**（屋外移動で OS がアプリを起動した瞬間にクラウド通信しない）。
     4. **`handleRemoteCloudKitPush()`（案1：軽量サイレントプッシュ）**:
        - **`engine.handleBackgroundWake(source: "remoteCloudKitPush")` を削除。**
        - **`locationMonitor.requestFreshFixAndWait(...)` を削除。**
        - `syncSharedHistoryNow()` はそのまま実行（中身が同一なら 0 件書き込みで跳ね返らない）。
        - 位置同期：`isPairActive(...) && locationMonitor.isEnabled && isAutoRecordingEnabled` の場合：
          - `now.timeIntervalSince(lastPushLocationSyncAt) >= Self.pushLocationSyncCooldownSeconds`（5分）を満たす場合のみ `lastPushLocationSyncAt = now` とし、`await syncLocationNow(requestFreshFix: false, mode: .incremental)` を実行（すでに進行中の位置同期があれば待機）。
        - `history?.didApplyRemoteChanges == true || location?.didApplyRemoteChanges == true` なら `.newData` を返す。
     5. **`handleBackgroundAppRefresh()`**:
        - **`locationMonitor.requestFreshFixAndWait(...)` を削除。**
        - `engine.handleBackgroundWake(source: "bgAppRefresh")`（Core側の非破壊ロジックにより健全ならログも書かず何もしない）を実行。
        - 位置同期：`locationMonitor.isEnabled && isAutoRecordingEnabled` なら `await syncLocationNow(requestFreshFix: false, mode: .incremental)` を実行（未送信ローカルがなければ直近2日だけの超軽量フェッチで終了）。
        - `await syncSharedHistoryNow()` を実行。
     6. **`handleBackgroundProcessing() async -> Bool`（新設：充電時フル整合用）**:
        - `await plusManager.refreshEntitlements()`
        - `guard snapshot.isPaired else { return false }`
        - `if isAutoRecordingEnabled && locationMonitor.isEnabled`: `await syncLocationNow(requestFreshFix: false, mode: .full)`
        - `await syncSharedHistoryNow()`
        - `return true`
     7. **`handleForegroundActivation()`**:
        - `engine.handleForegroundActivation()` + `locationMonitor.startIfAuthorized()`
        - 位置同期：`locationMonitor.isEnabled && snapshot.isPaired && isAutoRecordingEnabled` のとき：
          - `captureStale = locationMonitor.lastCaptureDate.map { Date.now.timeIntervalSince($0) > 300 } ?? true`
          - `shouldRefreshFix = (UIApplication.shared.applicationState == .active) && (snapshot.activeSession == nil) && captureStale`
          - `let mode: LocationSyncMode = Date.now.timeIntervalSince(lastFullLocationSyncAt) >= Self.foregroundFullLocationSyncIntervalSeconds ? .full : .incremental`
          - `Task { await syncLocationNow(requestFreshFix: shouldRefreshFix, mode: mode) }`
     8. **`handleProtectedDataAvailable()`**:
        - バックグラウンド（`UIApplication.shared.applicationState == .background`）のときは位置/履歴スケジュール同期を呼ばない（フォアグラウンドまたはプッシュ・BGTaskに任せる）。
     9. **`syncLocationNow(requestFreshFix:mode:)` & `scheduleLocationSync(delay:mode:)`**:
        - `syncLocationNow(requestFreshFix: Bool, mode: LocationSyncMode = .full)`（既存のUIコードが引数1つで呼べるようデフォルト `.full`）。
        - フォアグラウンドガード：`let allowFreshFix = requestFreshFix && UIApplication.shared.applicationState != .background` とし、`if allowFreshFix` のときのみ `requestFreshFixAndWait` を呼ぶ。
        - 進行中タスクの扱い：`locationSyncTask` と共に `locationSyncTaskMode` を追跡し、`.incremental` 実行中に `.full` 要求が来たら既存完了を待ってから `.full` を新規実行する（`.full` 実行中に `.incremental` が来たら既存完了をそのまま待つ）。
        - `performLocationSync` が `.full` で `.synced` 成功したら `lastFullLocationSyncAt = .now` を記録。
        - `scheduleLocationSync(delay: Duration, mode: LocationSyncMode = .incremental)` からバックグラウンドの `.milliseconds(250)` 短縮を削除し、`effectiveDelay = delay` を使う。
        - `clearLogs()` と `unpair()` 内で、`lastFullLocationSyncAt = .distantPast`・`lastBLEEndedLocationSyncAt = .distantPast`・`lastPushLocationSyncAt = .distantPast` とともに `CloudKitLocationSync.clearLocalSyncState(for:)` を呼び出す（`clearLogs` では `if let config = snapshot.pairConfiguration`）。

4. **`OurHoursiOSApp.swift` & `Info.plist`**
   - **`Info.plist`**:
     - `BGTaskSchedulerPermittedIdentifiers` 配列に `<string>io.github.inazumimakoto.OurHours.processing</string>` を追加。
     - `UIBackgroundModes` 配列に `<string>processing</string>` を追加。
   - **`OurHoursiOSApp.swift`**:
     - `static let backgroundProcessingTaskID = "io.github.inazumimakoto.OurHours.processing"` を追加。
     - `BackgroundRefreshCoordinator` を `BackgroundTaskCoordinator`（`init(task: BGTask)`）に一般化し、`BGAppRefreshTask` と `BGProcessingTask` の両方で共通利用する。
     - `didFinishLaunchingWithOptions` で `BGTaskScheduler.shared.register(forTaskWithIdentifier: Self.backgroundRefreshTaskID, ...)` に加えて `BGTaskScheduler.shared.register(forTaskWithIdentifier: Self.backgroundProcessingTaskID, ...)` を登録し、`model?.handleBackgroundProcessing()` を呼ぶ＋次回を `scheduleBackgroundProcessing()` する。
     - `scheduleBackgroundAppRefresh()` の `request.earliestBeginDate` を `Date(timeIntervalSinceNow: 4 * 60 * 60)`（**4時間**）へ変更。
     - `scheduleBackgroundProcessing()` を実装：
       - ペア未設定または自動記録オフなら `BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: Self.backgroundProcessingTaskID)`。
       - そうでなければ `BGProcessingTaskRequest(identifier: Self.backgroundProcessingTaskID)` を作成し、`request.requiresExternalPower = true`, `request.requiresNetworkConnectivity = true`, `request.earliestBeginDate = Date(timeIntervalSinceNow: 60 * 60)` を設定して `submit`。
     - `scenePhase == .background` 時・起動時・ペア変更後のリフレッシュとして `scheduleBackgroundAppRefresh()` と `scheduleBackgroundProcessing()` の両方をスケジュールする。

---

## 4. 検証および監査基準

1. `Packages/OurHoursCore` のユニットテスト全件パス（`swift test --package-path Packages/OurHoursCore`）。
2. `OurHoursiOS` シミュレータビルド成功（`xcodebuild -project OurHours.xcodeproj -scheme OurHoursiOS -destination 'platform=iOS Simulator,name=iPhone 17' build`）。
3. `OurHoursMacPeer` macOSビルド成功（`xcodebuild -project OurHours.xcodeproj -scheme OurHoursMacPeer -destination 'platform=macOS' build`）。
4. 設計書全項目のコード監査：
   - バックグラウンド中の GPS 発火経路（`didExitRegion`, coarse retry, `refreshLocationOnBLETransitionIfNeeded`, `handleRemoteCloudKitPush` 3s fix, `handleBackgroundAppRefresh` 5s fix, `applicationState == .background` 時 `requestFreshFix`）が 0 箇所であること。
   - 250m 動的ジオフェンスの登録コードが 0 箇所で、かつ `"ourhours.anchor"` の解除処理が起動・停止双方にあること。
   - 移動中のバックグラウンド地点/訪問保存から CloudKit 同期・`recomputeMatches` が発火しないこと。
   - サイレントプッシュから BLE wake・GPS 測位が発火せず、5分クールダウン + `.incremental` 差分同期のみ動くこと。
   - `handleBackgroundWake` がクールダウンを消さず、健全スキャンを `stopScan()` せず、Together 時は無操作で、60秒横断間引きされること。
   - Peripheral `0x00` 重複無視・失敗バックオフ・認証済みバースト再認証バックオフが備わっていること。

---

## 5. クロスレビューに基づくハードニング仕様（2026-11-26 追補）

Astra・Sol 双方のクロスレビューで検証し妥当と判定した **11項目（最優先 P1〜P4 + 中優先 7項目）** を、本仕様書の正式要件として組み込む。

### 5.1 最優先（P1〜P4）

1. **P1：サイレントプッシュ・`BGAppRefresh` からの写真・動画（Asset）転送の遮断**
   - **Why**: `CloudKitPairSpace.ensureSubscription` はデータベース単位購読のため、位置変更のプッシュ1通でも `performHistorySync` 経由で `scheduleAssetSync` が走り、外出中に動画本体の暗号化・アップロードが始まり得た。
   - **仕様**: `AppModel.syncSharedHistoryNow(allowAssetSync: Bool = true)` を追加。`performHistorySync` は **`allowAssetSync && UIApplication.shared.applicationState == .active`** のときだけ `scheduleAssetSync` を予約する。`handleRemoteCloudKitPush()` および `handleBackgroundAppRefresh()` からは `allowAssetSync: false` で呼び出し、充電時 `handleBackgroundProcessing()` では履歴・位置同期の完了後に明示的に `await syncEncryptedAssetsIfNeeded()` を実行する。

2. **P2 + P3：共有ゾーン変更トークンによる種別振り分け・過去日回収・未処理繰り越し**
   - **Why**: ①旧 `.incremental` は「今日・昨日＋受信者自身の未送信日」しか見ないため、3日以上前に片側がオフラインで溜めたバケットを相手が遅れて送った際に取得漏れした。②履歴通知と位置通知を区別できず、履歴通知が5分クールダウン枠を先に消費して直後の本命位置通知を捨てていた。
   - **仕様**:
     - `CloudKitPairSpace` に `PairZoneChangeSummary` と `fetchZoneChanges(in context: PairSpaceContext, since token: CKServerChangeToken?)` を追加し、`database.recordZoneChanges(inZoneWith:since:desiredKeys:[])` でペイロードを落とさず軽量に変更レコード種別（`PairDayPresence` / `PairSharedJournal` / `PairEncryptedAsset`）・削除・次期トークンを取得する（`.changeTokenExpired` は `tokenExpired: true` として安全ハンドリング）。ゾーン別変更トークンはスコープ＋ゾーン名＋オーナー名単位で `UserDefaults` に保存する。
     - `CloudKitLocationSync.sync(..., extraPeerDays: Set<String> = [], ...)` は、`.incremental` 時に `recentPeerKeys`（2日）＋ `dirtyKeys` ＋ **`extraPeerDays`（14日保持窓内）** を取得対象とする。
     - `AppModel.handleRemoteCloudKitPush()` は共有ゾーン解決時に `fetchZoneChanges` を参照：
       - **トークン未初期化または失効時**：履歴 (`allowAssetSync: false`) ＋ 位置 (`mode: .full`) を実行し、全必須同期が `.failed` でない場合のみ次期トークンを保存する。
       - **トークン差分取得時**：
         - `hasJournalChanges` が true のときだけ `syncSharedHistoryNow(allowAssetSync: false)` を実行する（位置だけの通知なら履歴通信・書き込みを抑止）。
         - 変更レコード名から 14日以内の `changedPeerDays`（相手ロールの日レコード名一致）を抽出する。
         - **位置変更がない通知では `lastPushLocationSyncAt` を一切消費しない。**
         - 位置変更がある（または前回の未処理 `pendingPushLocationSync` が残っている）ときだけ 5分クールダウンを確認し、クールダウン中または同期失敗（`nil` / `.failed` / `.unavailable`）時は `pendingPushLocationSync = true`・`pendingPushPeerDays.formUnion(changedPeerDays)` を保持し、**`lastPushLocationSyncAt` も変更トークンも進めずに** 次回（フォアグラウンド / `BGTask` / 次回プッシュ）へ繰り越す。
         - 全対象処理が完了した場合のみ変更トークンを確定する。
       - 共有ゾーン未解決（publicDB フォールバック時）も、通信失敗・クールダウン見送り時は `pendingPushLocationSync = true` とし、`lastPushLocationSyncAt` を進めない。

3. **P4：Peripheral の切断・再購読（`didUnsubscribeFrom` → `didSubscribeTo`）をまたぐバースト再認証遮断**
   - **Why**: 相手側 Central の6秒タイマーが先に切れて購読解除した場合や、拒否応答を受けた Central が切断後に再購読した場合、`didSubscribeTo` が `throttleActivePeripheralReauth` を通らず、`didUnsubscribeFrom` も失敗加算しなかったため、17秒周期のループ抜け道が残っていた。
   - **仕様**:
     - `peripheralManager(_:didUnsubscribeFrom:)`: 進行中ハンドシェイク完了前（`peer.handshake != nil || peer.pendingCompletesAuth`）に購読解除で中断された場合は `failPeripheralAuth(id, error: TransportError.subscriptionFailed)` を記録して失敗回数・クールダウンを適用する。
     - バースト抑止関数を `throttlePeripheralAuthBurst(_ id: UUID, now: Date) -> Bool` として一般化し、`coordinator.activeLinks.contains(.peripheral(id))` 条件を外して `launchReconciled` ＋ 基準時刻（`peripheralReauthBurstReferenceAt[id] ?? peripheralLastAuthAt[id]`）ベースで判定する。**`didReceiveWrite(Data([0x00]))` と `didSubscribeTo` の両方**で適用し、`didSubscribeTo` 側でもクールダウン突入時は `startPeripheralAuth` を抑止する（`authenticated` 後の初回復帰および60秒以上静穏後の帰宅は従来通り遅延ゼロで通過）。

### 5.2 中優先（7項目）

1. **長時間離席後の通常再購読成功時のバースト回数リセット漏れ修正（Astra #8）**
   - `OurHoursBLEEngine.authenticated(.peripheral(id), path:)`: `peripheralReauthBurstReferenceAt[id]` を `now` へ更新する**前**に、既存の `reference = peripheralReauthBurstReferenceAt[id] ?? peripheralLastAuthAt[id]` から `BLEConstants.peripheralReauthBurstWindowSeconds`（60秒）以上経過していれば `peripheralActiveReauthCount[id] = nil` にリセットする。

2. **BLE 6秒期限切れの観測順非依存化＋クールダウン期限回収時の再探索補強（Astra #7 / Sol #3）**
   - `OurHoursBLEEngine.refreshOnActivation` で Central の6秒期限切れを検出した際、`cancel(peer)` 直接呼び出しではなく `failCentralAuth(peer, error: AuthError.expired)` を呼んで失敗回数・クールダウン・再購読フラグを一貫適用する。
   - `didReceiveWrite(Data([0x00]))` で既存 `peripheralPeers[id]` の未完了認証（`handshake != nil || pendingCompletesAuth`）が既に `authTimeoutSeconds` 以上経過していた場合、上書き破棄する前に `failPeripheralAuth(id, error: AuthError.expired)` を確定する。
   - `refreshOnActivation` バックグラウンド経路で **`purgeExpiredCooldowns(now: now)` が `true`（期限切れ Central クールダウンを回収）のときだけ** `centralManager?.stopScan()` を呼んで `refreshRadios()` する（重複発見フィルタで弾かれていた帰宅・復旧ピアの再発見を保証）。健全スキャンで `recoveredSomething == false` のときは引き続き `stopScan()` しない。

3. **CloudKit 位置ダイジェストのスコープ・ゾーン・keyEpoch 分離と独立レガシー移行（Astra #5, #6 / Sol #7）**
   - `CloudKitLocationSync` の `uploadedDigestsKey` に `scope`（`private` / `shared` / `public`）・`zoneID.zoneName`・`zoneID.ownerName`・`pairID`・`localRole`・`keyEpoch` を含め、public DB 保存済みダイジェストが共有ゾーン移行後のアップロードを抑止しないようにする。
   - `dirtyLocalDayKeys` / `hasPendingLocalUploads` も `context: PairSpaceContext?` を受け取る（`AppModel` のオフライン preflight で `activePairSpaceContext == nil` の場合は直近に解決した保存先スコープキーを参照して誤検知を防止、ただし実同期 `sync` は受け取った実際の `context` で厳密判定）。
   - own レガシー移行チェック（`ownLegacyCheckedKey`）と peer レガシー移行チェック（`observationKey`）を完全に分離し、`.full` 同期かつ `context != nil` の場合にそれぞれ独立チェック・同日マージは `current.merged(with: legacy)` で統合する。

4. **重複地点破棄時の不要な `updatedAt` 更新防止（Astra #11）**
   - `LocationTimelineStore.recordPoint`: `dt < 180 && dist <= 20` かつ精度が改善しない場合、バケット内容・`bucket.updatedAt`・ファイルのいずれも変更せずそのまま return する。

5. **StoreKit 起動時問い合わせ遅延＋位置コールド起動時の不要な同期・判定ズレ解消（Astra #9, #10 / Sol #5）**
   - `StoreKitEntitlementManager.start()` は `Transaction.updates` 監視とローカル権確認（`refreshEntitlements()`）のみを開始し、`loadProducts()` は呼ばない。`AppModel.handleForegroundActivation()` で未ロード時（`!plusManager.hasLoadedProducts`）に `loadProducts()` を実行する（Paywall 側の `loadProducts()` も維持）。
   - `AppModel.handleRemoteCloudKitPush()`・`handleBackgroundAppRefresh()`・`handleBackgroundProcessing()` でも `hasHandledForegroundOrLocationWake = true` を設定し、非位置起動で後から位置コールバックが来た際に `launchLocation` 扱いにならないようにする。
   - `AppModel` の `snapshotStream` 購読において、バックグラウンド起動直後の `finishLaunch` による `.unknownEnd` / `.terminatedWhileActive` 整理のみではバックグラウンド CloudKit 同期を発火させず、実セッション終了（`.completed` 等、ただし `.terminatedWhileActive` 整理を除外）のみを同期トリガとする。Together 判定 `shouldSkipWake` も `self?.snapshot.activeLinkCount ?? 0 > 0` に統一。
   - `LocationPresenceMonitor.didUpdateLocations` の `isPassive == true` 経路では、精度 150m 超の粗サンプルで地点保存をスキップする場合でも `emitWake("significantLocation")` は呼ぶ（既存の 15分横断間引き・Together スキップ配下）。

6. **BGTask 成否の正確報告とプッシュ 25秒タイムアウト時のキャンセル伝播（Astra #12 / Sol #9）**
   - `AppModel.handleBackgroundAppRefresh()` / `handleBackgroundProcessing()` は、無効/停止中のスキップを除き、実行した位置または履歴同期のいずれかが `nil` または `.failed`（または `.unavailable` で本来必須）なら `false` を返し、`BGTaskScheduler` へ実態に沿った成否を返す。
   - `OurHoursiOSApp.application(_:didReceiveRemoteNotification:fetchCompletionHandler:)` の 25秒タイムアウト発火時にプッシュ起動の `Task` へ `.cancel()` を呼んでから `finish(.failed)` する。

7. **共有ゾーン一時解決失敗時のパートナー共有 Plus 誤取消防止（Astra #4）**
   - `CloudKitHistorySync.sync`: `UserDefaults.standard.bool(forKey: zoneObsKey) == true`（共有ゾーン移行観測済み）かつ今回 `context == nil`（一時的な解決失敗で publicDB フォールバック）のときは、public DB で相手レコードが見つからなくても `revokeRolePlusEntitlement` や `peerConfirmedRemoved = true` を実行せず既存の共有 Plus 権限を保持する。

### 5.3 設計上の意図的トレードオフ（仕様として許容・将来検討事項）

- **認証失敗クールダウン中に OS サスペンドされた場合の即時復帰限界（Sol #3）**：バックグラウンド電池保護のためクールダウン中は `BLEBackgroundTask` を保持しない。通常の物理離脱は失敗バックオフに入らず `AutoReconnect` + コントローラ側スキャンで即復帰し、真の失敗後の復帰は相手側接続・期限回収後スキャン・15分位置 wake・フォアグラウンド復帰で回収する。
- **Central 確立後の広告継続（Sol #4）**：Central 確立直後に即座に広告を止めると、相手側の片道認証完了前や瞬断時の再発見遅延リスクがあるため現フェーズでは広告を継続し、実機計測で必要と判明した場合のみ最適化する。
- **150m 超の粗い SLC のみの区間と手動測位成否表示（Sol #8）**：バックグラウンド GPS を封印する方針上、150m を超える粗い SLC 点は同席誤判定防止のため滞在座標としては採用しない（将来課題として「確実に遠方な粗サンプルでの未終了 Visit クローズ」は別検討とする）。
