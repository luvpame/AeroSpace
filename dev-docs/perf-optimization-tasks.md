# パフォーマンス最適化タスク

2026-12-15 の計測セッション（GhostVM, macOS 26.6.2, release build）で特定した残タスク。
測定済みの成果（コミット済み `perf-cli-latency` ブランチ）: クエリ系 1.5x, focus 1.4x。
計測アーティファクトは `~/vm-harness/aerospace-bench/` にある（bench スクリプト群、probe パッチ、JSON）。

## 背景: 計測で分かったこと

- コマンドのサーバー側処理は probe 計測で約0.9ms。レイテンシの主犯はスレッドホップ連鎖
- AX API 自体は速い（読み取り 0.028ms/op, 書き込み 0.033ms/op）が、
  main actor ⇔ AxAppThread のホップ1回が VM 内で 0.5-1ms かかり、
  ウィンドウ数に比例した直列ホップが支配的コストになる
- workspace 切替の約35%（24ms中8.5ms）が layout フェーズ（PROBE_NO_LAYOUT アブレーションで実測）
- layout フェーズ内訳（probe 実測、25ウィンドウ時）: p50 19.4ms。floating window の rect 取得が主犯
- trailing heavy refresh はキャンセルで coalesce されるが、インタラクティブ使用では
  キー入力ごとに全アプリの全ウィンドウを AX 経由で再走査する

## タスク

### 1. layout のスレッドホップをアプリごとにバッチ化する

**現状**: `layoutRecursive`（`Sources/AppBundle/layout/layoutRecursive.swift`）は
floating window ごとに `getAxRect` を呼び、呼ぶたびに main actor → AxAppThread → main actor
のホップが直列に発生する。`mapConcurrentlyOnMain` で見かけ上並列だが、
ホップチェーンのレイテンシはウィンドウ数に比例して残る。

**やること**:

- `MacApp` に「このアプリの全ウィンドウの rect を1回の `runInLoop` でまとめて取る」APIを追加する
- floatingWindowsContainer の rect 取得をアプリ単位にバッチ化し、ホップ数を
  ウィンドウ数比例からアプリ数比例に減らす
- `hideInCorner` / `unhideFromCorner` も同じ構造問題を抱えているので同様に検討する

**検証方法**: GhostVM の probe ビルド（`~/aerospace-probe`）で floatT / layout フェーズの
変化を計測。`ab-bench.py` で workspace-switch の p50 を before/after 比較。
挙動保持の確認は、全ウィンドウの最終配置が変わらないことを `winpos` の出力で diff する。

**失敗事例として記録済み**: ウィンドウ単位の並列化（`mapConcurrentlyOnMain` で hideInCorner
を並列実行）は workspace-switch を約5ms悪化させた。大半のウィンドウが既に hidden で
早期 return する状況ではタスクグループのオーバーヘッドが直列コストを上回る。
並列化ではなくホップ削除で攻めること。

### 2. コマンドごとの trailing heavy refresh を減らす

**現状**: `runLightSession`（`Sources/AppBundle/layout/refresh.swift`）はコマンドごとに
`scheduleCancellableCompleteRefreshSession` を呼び、heavy refresh が
`refreshAllAndGetAliveWindowIds` で全アプリの全ウィンドウを AX 再走査する。
`GlobalObserver.swift:58` に作者の TODO コメントあり
（"reduce number of refreshSession in the callback"）。
クエリコマンド（list 系）でも走るのは純粋な無駄。

**やること**:

- コマンドが木構造・ウィンドウ集合を変更しない場合（list 系クエリ）は trailing refresh を発行しない
- 状態を変えるコマンドでも、変更が分かっているなら full refresh ではなく
  差分更新で済むか検討する（AX notification が既にオブザーバー経由で来るので二重処理になっていないか）
- heavy refresh 内の `refreshAllAndGetAliveWindowIds` 自体も、
  AX observer が発火していないアプリは再スキャンをスキップできるか検討する
  （AX notification の信頼性問題があるので upstream が慎重な理由を git log/コメントで確認してから）

**検証方法**: ウィンドウ多数（30+）の状態で連続コマンド実行時のサーバー CPU と
コマンドレイテンシを比較。probe で `total` ではなくバックグラウンド CPU も見ること。

### 3. ホスト実機での計測

VM（4コア, paravirt GPU）の絶対値は実機より大きい。倍率は概ね転移するはずだが、
実機・実使用（多数のウィンドウ、重いアプリ）でベースラインを取り直す。

**やること**:

- 実機で release build のサーバーを立て、`ab-bench.py` 相当で計測
- ウィンドウ数 30+ の条件で workspace-switch / focus / spawn-to-tiled を測る
- AX ホップのレイテンシが実機でどれくらいか microbench (`axmicro.swift`) で確認
  — VM の 0.5-1ms が VM 固有なら、タスク1の優先度は下がる

### 4. （余力があれば）spawn-to-tiled の計測精度を上げる

現状の計測（p50 119ms）は Cocoa アプリ自身の起動時間が支配的で、
AeroSpace の反応は分解能（約10-20ms）以下としか分かっていない。
winpos を in-process ループにするか、AX observer ベースの検出に変えて、
window created notification → layout 完了までの純粋な AeroSpace 反応時間を測る。
