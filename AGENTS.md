# AGENTS.md

## ローカル開発環境

このリポジトリでは devenv + direnv で開発環境を管理する。Homebrew の ruby は使わない（削除済み）。

- ディレクトリに入ると direnv が自動で devenv shell を有効化する（`direnv allow` 済み）
- 手動で入る場合: `devenv shell`
- 提供されるもの: Ruby 3.4 + bundler（docs ビルド用）、bash 5、fish、git、gnupg
- Ruby gem はリポジトリの `.bundle/config` により `.deps/bundler-path` にインストールされる。システム側は汚染しない
- Ruby のバージョンを変える場合は `devenv.nix` の `languages.ruby.version` を編集する

## ビルド・テスト

- `./build-debug.sh` / `./build-release.sh` — ビルド
- `./test.sh` / `./swift-test.sh` — テスト
- `./build-docs.sh` — ドキュメント生成（asciidoctor、Ruby が必要。devenv shell 内で動くことを確認済み）
- `./format.sh` / `./lint.sh` — フォーマットと lint

## 注意

- Swift ツールチェーンは swiftly、Xcode はシステム側のものを使う。Nix 管理ではない
- swiftlint / xcodegen / swiftformat / periphery / complgen は `script/install-dep.sh` が `.deps/` にバイナリを落とす仕組みなので、brew で入れなくてよい
- macOS 標準の bash 3 ではビルドスクリプトが動かない。devenv shell 内なら bash 5 が使える
