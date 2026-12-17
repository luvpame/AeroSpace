# 応答速度改善タスク(実測ベース)

2026-12-16 の調査(GhostVM + ホスト実機での実測、コード構造トレース、yabai 等の外部調査)に基づく改善タスク。
根拠データは `.audit/rust-perf-investigation-data.md`、計測スクリプトは `~/vm-harness/aerospace-bench/rustq-*`。
既存の `perf-optimization-tasks.md`(2026-12-15)は前提として参照。重複するタスク1・2はこちらに統合・拡張した。

## 実測で確立した前提

- サーバは計算していない。クエリストーム中でも AeroSpace 自身の計算フレームは全サンプルの約0.1%、Swift ランタイム(ARC 等)でも 1〜2%。時間は AX IPC 待ち・ホップの直列化・ウェイク/スケジューリングに支配されている
- AX op は read 0.03ms / write 0.043ms で、ホスト実機と VM で同一(IPC ラウンドトリップ支配。速いハードウェアでも縮まない)
- 無競合のホップは 0.011ms(VM)/0.018ms(ホスト)。アプリ内で高いのはキューイングであり raw ホップコストではない
- クエリ往復の floor は list-workspaces で p50 1.68ms。list-windows は 7.5ms(固定6ホップ + タイトル直列2Nホップ)。workspace 切替は p50 23.4ms
- アイドル後の初回クエリは 20.9ms で、2発目 16.3ms、3発目 10.8ms。ウェイク/温まりが支配する
- CLI 起動は 1コマンドごとに数ms(VM で --version のみ 5.16ms、ホスト実機の差分で約11.6ms)。dyld 22本が主因
- CGWindowListCopyWindowInfo は全ウィンドウ一括で VM 1.3ms(88エントリ)/ホスト 6.0ms(354エントリ)。kCGWindowName に実タイトルが入ることを確認(環境依存)
- 接続ハンドシェイクは 0.17ms で、永続接続化の旨味は小さい。クライアント側のコストはプロセス起動

## タスク(推奨着手順)

### 1. クエリファストパス: 読み取り専用セッション

現状、`list-windows --count` ですら native focus 読み取り・モデル refresh・UI refresh・layout が走る
(`Sources/AppBundle/server.swift:90`, `Sources/AppBundle/layout/refresh.swift:107-122`)。

- コマンドに効果メタデータ(focusSync / layout / uiRefresh / trailingScan の要不要)を持たせる。
  `Command.swift:14-25` の trailing refresh 不要化を拡張する形。`Shell.run`(`shell/Shell.swift:93-105`)の再帰的な効果導出に倣う
- 読み取り専用コマンドは focus reconcile・UI refresh・layoutWorkspaces() を全てスキップする `runQuerySession` を用意する
- 期待効果: list-windows 往復 7.5ms → floor 1.7ms 級(inferred。固定6ホップと偶発的な layout 副作用の除去)
- リスク: クエリが偶発的な修復・強制の役割を果たしていた分が失われる。明示的な reconcile 経路を残す
- 検証: GhostVM の probe ビルドでフェーズ変化を計測。`ab-bench.py` で list-windows / list-workspaces の p50 を before/after 比較

### 2. CLI のリンク痩せ化(CommonCore 分離)

CLI が `Common` 全体をリンクし、AppKit/Network まで引きずっている(22 dyld)。
`commonUtil.swift:1`, `AeroAny.swift:36-38`, `NWConnectionEx.swift:1-4` が汚染源。
`script/validate-release-binaries.sh:117-125` が AppKit リンクを前提にしている点に注意。

- パース/プロトコル/DTO のみの `CommonCore` ターゲットに分離し、CLI はそちらだけリンクする
- サーバ側は従来通りフルの Common を使う
- 期待効果: 起動コストのうち dyld 分を削る。posixcli(9 dyld)との差から VM で 1〜2ms、実機ではさらに大きい可能性(measured: posixcli 比で -1.4ms)
- リスク: CLI の help/エラー/stdin セマンティクスの完全一致が必要。`ClientServerTest.swift:9-67` が wire 互換の検証に使える
- 検証: `otool -L` で dyld 数、`--version` と各クエリの p50 を before/after 比較(ホストと VM 両方)

### 3. 不変スナップショットでクエリを main actor から外す

`Command.run` が `@MainActor`(`Command.swift:8`)、`MacWindow.allWindowsMap` / `MacApp.allAppsMap` が main 所有。
既存の `tree/frozen/FrozenTreeNode.swift` の発想を一般化する。

- ワークスペース・フォーカス・アプリメタデータを含むバージョン付きクエリスナップショットを用意し、
  ミューテーションセッションでのみ更新、クエリはソケットタスクから直接返す
- タスク1の効果メタデータと組み合わせることで、固定ホップを構造的に丸ごと消せる
- リスク: スナップショットとライブの意味論ずれ。出力する全フィールドをスナップショットに正しく表現する必要がある
- 検証: クエリ p50 の変化 + 出力内容がライブと一致するかの diff

### 4. タイトルキャッシュ(観測者駆動の無効化)

list-windows はデフォルト出力にタイトルを含み、ウィンドウごとに直列で1ホップ+1 AX read
(`ListWindowsCommand.swift:46-50` → `format.swift:17-19` → `MacApp.swift:263-267`)。

- 登録時の multi-read(`MacApp.swift:477-483`)にタイトルを混ぜてシードする
- 既存の per-window subscription(`MacApp.swift:495-500`)に `kAXTitleChangedNotification` を追加し、専用コールバックで更新/無効化
- `on-window-detected` は当初ライブ読みを維持。CLI 出力を eventually consistent にするか正確にするか方針を決める
- 期待効果: list-windows の 2N ホップ解消。タスク1・3と合わせて AX 往復ゼロのクエリになる
- リスク: タイトル通知の信頼性。生成直後にタイトルが遅れて現れるケース(`AxUiElementWindowType.swift:25`)

### 5. レイアウトの2相化 + アプリ単位の書き込みトランザクション

状態: 2026-12-17 にローカル実装・実測済み。決定版の比較では workspace 切替 p50 が 66.91ms から 41.90ms へ低下(37.4%、80 samples、errors 0)。最終配置は既知の x=0/30 ノイズを canonicalize すると一致。詳細は `.audit/perf-response-task5/measurement.md`。未コミット。

現状は計算と副作用が混ざり、ウィンドウごとにホップして書く
(`layoutRecursive.swift:40-50`, `79-99`, 非表示は `refresh.swift:244-259` の別ループ)。

- 必要な現行フレームをアプリ単位でバッチ読み → await 無しで配置計画を完全に計算 → アプリごと1ジョブで全書き込み
- あわせて EnhancedUserInterface ダンスをホイスト: EUI 読み取り/無効化/復帰をアプリごと1回に
  (`MacApp.swift:534-558`。現状1ウィンドウ最大6 AX op)
- キャンセルは現在ウィンドウ単位(`MacApp.swift:172-178`)なので、バッチ化には世代管理が必要
- 期待効果: workspace 切替の構造モデル(論理42ホップ・68 AX op)の大部分を削る。同環境実測 p50 23.4ms が対象
- リスク: read と write の間の外部移動、floating の非冪等性、ウィンドウ間順序。EUI 最終 size write の削除は
  マルチモニタの回帰テストなしに行わない
- 検証: `arrange-multiwindow-bench-v2.sh` の25ウィンドウ環境で `ws-bench.py` p50 を比較。
  全ウィンドウの最終配置が変わらないことを `winpos` で diff。**失敗事例に注意**: ウィンドウ単位の並列化は
  タスクグループのオーバーヘッドで悪化した(perf-optimization-tasks.md)。ホップ削除で攻めること

### 6. write-only-dirty(書き込み抑制)

現状タイリングは無条件に書き、`lastAppliedLayoutPhysicalRect` は確認済みではなく希望値
(`TreeNode.swift:14-20`, `layoutRecursive.swift:47-49`)。

- `{desired, enqueued, confirmed, externallyDirty}` のフレーム状態を導入し、desired==confirmed/enqueued なら書かない
- moved/resized 通知で無効化し、定期的に検証
- 本質は IPC 節約ではなく、書き込みが通知を誘発して refresh を呼ぶフィードバックループを断つこと
- リスク: 通知は意図的に信用されていない(`ReconciliationEpochs.swift:5-10`)。アプリがフレームを clamp/拒否する。
  非表示ウィンドウは macOS が画面外を clamp するため actual==target が使えない
- 結果(2026-12-17): 不採用。optimistic prototype で heavy write は 20→0 まで減ったが、workspace p50 は改善せず、
  server CPU も 33.33→31.67ms/switch の小幅差。trailing scan 本体が残るため単独では費用対効果が低い
  (`.audit/perf-response-task6/measurement.md`)

### 7. スコープ付き dirty refresh(trailing refresh の抜本)

オブザーバーは「どのアプリのどのウィンドウか」を知っているのに、`refreshObs` はそれを捨てて全スキャンを予約する
(`refresh.swift:197-202`)。

- 通知を正のヒントとして使う: create/destroy は当該アプリのみ再スキャン、move/resize は当該ウィンドウ/ワークスペースのみ無効化、
  launch/terminate/hide は当該アプリ、スペース/ロック/マウスclose/不明はフルスキャン
- `AxSubscription` が nil を渡している現状(`AxSubscription.swift:17-24`)では識別できないので refcon 等でメタデータを通す
- **重要**: アプリスキャンだけでなく normalize(`normalizeLayoutReason.swift`)と layout まで dirty スコープを通さないと効果半減
- 期待効果: コマンド1発あたり 5〜8ms の背景 CPU(measured)の最大削減策
- リスク: destroy 通知は信頼できないと明記されている(`GlobalObserver.swift:71-74`)。
  native-tab ヒューリスティクスはアプリ全体のスナップショットが必要(`MacApp.swift:398-420`)。
  単一フルスキャン epoch をスコープ別世代に置き換える設計が要る
- 検証: 30+ ウィンドウで連続コマンド実行時のサーバ CPU とコマンドレイテンシを比較

### 8. CGWindowList を読み取りオラクルにする検証

公開 API。WindowServer への1コールで全ウィンドウの bounds/pid/id/layer/title(環境依存)が取れ、
ハングしたアプリにブロックされない。既存の `windowLevelCache.swift:22-35` が同種の実験済み。

- まず計測: AX 列挙(per-app windows read + per-window multi-read + ホップ連鎖)とのコスト比較を実環境で取る
  参考値: VM で全スペース 1.3ms、ホストで 280ウィンドウ時 6.0ms。AX は per-window 0.032ms+ホップ
- 有効なら membership/liveness/geometry の照合に使い、AX は write と CGWindowList に無い状態のみに削る
- リスク: AXWindows とのセマンティクス差(非アクティブスペース、非表示、レイヤ、順序、タイトルのプライバシー)
- 検証: 単独のマイクロベンチでコスト特性を確認してから設計判断。タスク7との統合で効果最大化

### 9. UI refresh の世代ゲーティング

トレイ・secure-input・フォーカスボーダー・ワークスペースバーを毎セッション再構築(`refresh.swift:118-121`)。
border 有効時はセッションごとに AX rect 読み取りが乗る(`FocusBorderController.swift:15-27`)。

- モデル/config/画面の世代を管理し、入力が変わっていないコントローラは早期 return
- 期待効果: border/bar 有効時に大きい。無効時は小さい
- リスク: NSScreen・secure-input・アプリアイコンなどツリー外の入力を世代に含めるか別途無効化する必要

### 10. focused-window ファストパス

全ライトセッションが `getNativeFocusedWindow` を呼び、frontmost アプリの AX スレッドに入る
(`refresh.swift:107`, `getNativeFocusedWindow.swift:14-24`)。

- systemwide の focused window を直接読み、`(pid, nativeWindowId)` でモデルに引く。
  フォーカス変更時か未登録時だけ当該アプリスレッドに入る
- 期待効果: ほぼ全セッションから固定1往復を除去
- リスク: systemwide focus と「frontmost アプリの focused window」の意味論の微妙な差。ユーティリティウィンドウ

## 保留・低優先

- eval/永続接続の活用: プロトコルは既に1接続複数コマンド対応(`docs/guide.adoc:874-879`)。
  接続は 0.17ms しかないので効くのは反復呼び出しのみ。ステータスバー等では `eval` をまず使う
- サーバ transport の POSIX 化: NWConnection 0.2ms vs POSIX 0.03ms 程度で小さい
- QoS/レーン設計: raw ホップは問題ではないので、アーキテクチャ変更後に再評価
- dispatch-per-app / 同期 AX: 天井は高いが issue #131 のハング隔離が存在理由。測定駆動の実験案件
- SkyLight(SLS)読み取り: yabai の方式。SIP 不要だが private API で macOS ごとに壊れる保守コストが恒久的。
  upstream は "no SIP disable" を謳っているので方針判断。CGWindowList(タスク8)で取れる分を先に取る

## 全体の注意

- VM はウェイク/ホップのレイテンシを増幅している。実機ベースライン(perf-optimization-tasks.md タスク3)は未着手のまま。
  AX 系の削減は実機でも転移することが確認済みだが、ホップ/ウェイク系の効果は実機で再計測すること
- 各タスクは独立に着手・検証・マージできる順に並べてある。計測は変更前後で同じスクリプト・同じウィンドウ配置を使うこと
