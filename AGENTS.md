# AGENTS.md — TVJP リポジトリの運用マニュアル

このファイルは、このリポジトリで作業するエージェント (AI) が読むための
運用マニュアルである。中心は **リポジトリ内の各 `*.md` ファイルの役割分担**。
作業内容そのもの (個別の機能追加や修正) は各ファイルの主題ではない。

## 各 `*.md` ファイルの役割

| ファイル | 役割 | 読む人 |
|---|---|---|
| `README.md` | エンドユーザー向けの簡易な説明。TVJP とは何か、必要なもの、インストール方法、使い方 (チャンネルの選び方、ジャンル、ワンセグ視聴、Web チャンネル視聴、チャンネル更新ボタン)、トラブルシューティングの要点。開発者向けの詳細は含まない | ユーザー |
| `SPEC.md` | 開発者向けの詳細仕様書。アーキテクチャ、API、テスト方法、設計判断、検証記録など、README.md の元になる詳細版。README.md に書けないことはここに書く | 開発者・エージェント |
| `CHANGELOG.md` | 変更履歴。新しい順。過去の記述は書き換えない (歴史記録のため)。新しい変更は先頭に節を追加する | 開発者・エージェント |
| `NOTICE.md` | ライセンス通知。Rust ソース・テストスクリプト・設定ファイル・ドキュメントは CC0、`scripts/rx1seg_live.py` のみ GPL-3.0-or-later。実行時に起動する `rx1seg` (gr-isdbt-jp、GPL) と `servoshell` (Servo、MPL-2.0) は別プログラムで、このリポジトリのソースではない | ユーザー・開発者 |
| `AGENTS.md` | このファイル。エージェント向け運用マニュアル。各 `*.md` の役割分担、プロジェクト概要、ビルド・テスト・インストール方法、やってはいけないこと | エージェント |

役割の使い分けの原則:

- ユーザーに見せたいことだけを `README.md` に書く。開発者向けの詳細
  (アーキテクチャ、API、テスト方法、設計判断) は `SPEC.md` にだけ書く。
- `README.md` から `SPEC.md` へのリンクを入れる。`README.md` に詳細を
  書き足さない (詳細が必要になったら `SPEC.md` に書き、README.md には
  リンクだけを残す)。
- `SPEC.md` は `README.md` の全文を移したものが起点。数値 (チャンネル数
  など) は変わるため、更新時は `channels.toml` の現状と照合して直す。
- `CHANGELOG.md` は新しい順に節を追加するだけ。過去の節の文言・数値は
  書き換えない。誤りが見つかった場合は新しい節で訂正する。
- 表記は「ワンセグ」を使う (技術名 `rx1seg` / `libtv_player.so` などは除く)。

## プロジェクト概要

- TVJP (Television Viewer for Japanese Programs): Rust 製 (eframe + egui 0.38)
  の日本のテレビ視聴アプリ。ワンセグ (地デジ) と Web チャンネル (TVer /
  ABEMA / NHK ONE / Rチャンネル / YouTube Live など) を 1 つのウィンドウで見る。
- ワークスペース構成: ルートが `tvjp` パッケージ、メンバーの `player/`
  が `tv-player` (cdylib `libtv_player.so`)。素の `cargo build` は tvjp
  だけをビルドし、`.so` はビルドされない。Makefile の build は
  `cargo build --workspace --release`。
- ワンセグ再生部は動的に読み込む `libtv_player.so` (FFmpeg 依存の TS 分離・
  H.264/AAC 復号など) に分離されている。メインバイナリは libav* を直接
  リンクしない。FFmpeg / `rx1seg` がなくてもアプリは起動し、Web チャンネル
  は視聴できる。
- ワンセグ受信は gr-isdbt-jp の `rx1seg` (別リポジトリの C++ プログラム)
  を起動して行う。`ISDBT_RX1SEG` → PATH → 実行ファイル相対 → カレント相対
  の順に探す。
- Web チャンネルは selenium-chrome (実 Chrome を別ウィンドウで起動)。
  Chrome は `/opt/google/chrome/chrome`、chromedriver は
  `~/.local/bin/chromedriver`。Chrome がない環境では chromium-browser
  にフォールバックする (Widevine がないため DRM は再生できない)。
  chromedriver はブラウザとメジャーバージョンを照合し、合う候補がなけれ
  ば Chrome for Testing から `~/.cache/selenium/chromedriver/linux64/<バージョン>/`
  に自動ダウンロードする (詳細は SPEC.md)。chromedriver は deb /
  `make install` ともに同梱しない (2026-12-19 の方針変更)。
- CEF / Servo は Cargo feature (`cef` / `servo`) で opt-in。既定ビルド
  (`default = []`) には含まれない。`backend = "cef"` / `"servo"` を
  CEF/Servo なしビルドで選ぶとステータス行に無効化メッセージが出る。
- コマンド名は `tvjp` (`make install` は互換性のため旧名 `tv-viewer` を
  `tvjp` へのシンボリックリンクとして残す)。環境変数は `TVJP_*`
  (旧 `TV_VIEWER_*` もフォールバックとして読む)。プロファイル/キャッシュ
  パスは `~/.cache/tvjp/chrome` など (旧パスが存在し新パスがない場合は
  旧パスを使い続けるため、NHK ONE のログイン Cookie は引き継がれる)。
- ジャンルは 11 個 (総合、ニュース、スポーツ、情報、ドラマ、音楽、アニメ、
  教養、趣味、VTuber、年齢制限)。ジャンル判定ルールは
  `src/refresh.rs` の `genre_name` にあり、テストは同ファイルの
  `genre_name_rules`。ルールを変えるときはテストも一緒に変える。
- チャンネル更新は GUI の「チャンネル更新」ボタン (ヘッドレス Selenium)
  が ABEMA / Rチャンネル / YouTube Live ニュースなどを再取得し、
  `channels.toml` の自動更新セクション (`# BEGIN <名前>` 〜
  `# END <名前>` の間) を書き換える。マーカー行そのものは行頭でしか
  一致しない (`src/refresh.rs` の `find_marker_line`。散文コメント内の
  マーカー文字列に誤って一致したことがあるため)。

## ビルド・テスト・インストール

- ビルド: `cargo build --workspace --release`
- テスト: `cargo test --workspace --release`
- インストール: `make install` (既定 PREFIX は `~/.local`。インストール済み
  `channels.toml` は保持される。`make install FEATURES=cef` で CEF ランタイム
  も入る)
- deb: `./scripts/build-deb.sh` で `deb/` に作る (git 管理外。
  リビジョンはスクリプト内の `DEB_VERSION`。現在は 0.6.0-1)。
  `sudo dpkg -i` での実インストールテストはできないため、dpkg-deb
  での検証と展開後のスモークテストで代用する。deb をリビルドするたびに、
  報告に deb ファイルのフルパスとインストールコマンドを書くこと。
- channels.toml の探索順: `--channels` 引数 → `./channels.toml` →
  `~/tvjp/channels.toml` → `/usr/share/tvjp/channels.toml` (deb の既定)
  → 実行ファイルの隣。システム既定から読んだ場合は初回起動時に
  `~/tvjp/channels.toml` へコピーする (`src/config.rs` の
  `writable_config`。コピー失敗時は読み取り専用で継続する)。
- 1seg 回帰テスト: 録画 ch27 TS のヘッドレス復号が 424 フレームであること。
- 別ユーザー相当のテスト: `HOME=<空の一時ディレクトリ>` で
  `tvjp --diagnostics` を実行し、`chromedriver` が解決され
  `selenium_chrome: true` になることと、`channels.toml` が
  `/usr/share/tvjp/channels.toml` から読めることを確認する。deb の中身は
  `dpkg-deb --contents` (パーミッション) と `dpkg-deb -x` で展開しての
  `--diagnostics` で検証する。実ユーザーでの確認は `sudo dpkg -i` が
  必要でエージェントにはできないため、実機での確認が必要。
- DRM テスト: 既定は代表 5 チャンネルの軽量化テスト
  (`TVJP_FULL_DRM_TEST=1` で全チャンネル)。
- GUI テストは Xvfb 下で行う。テストは各サービスごとに 1 チャンネルだけ
  選ぶ (全チャンネルをテストしない)。

## デバッグ (Xvfb ハーネスと診断機能)

- GUI デバッグは `scripts/gui-debug.sh` (Xvfb + xfwm4 + maim + xdotool):
  `start` / `run` / `shot <名前>` / `click <x> <y> [--root|--window]` /
  `status` / `stop` / `calibrate [--verify]` / `dump [名前]`。状態は
  `/tmp/tvjp-gui-debug/` (state、shots/、logs/、dumps/)。
- 座標はルート座標が基準: スクリーンショットも xdotool のクリックも
  ルート座標で一致する。`xdotool getwindowgeometry` の位置はフレーム分
  だけ大きく出る (二重計算) ため、クリック計算には使わないこと。
  フレームオフセットは `calibrate` が `_NET_FRAME_EXTENTS` から動的に
  測る (環境固有のためハードコードしない)。上書きは `TVJP_GUI_OFFSET="X,Y"`。
- `tvjp --diagnostics`: 解決されたパス・バックエンド・チャンネル数・ビルド情報を JSON で出して終了 (GUI もチューナーも触らない)。`wayland` セクション (feature、WAYLAND_DISPLAY、XDG_SESSION_TYPE、XDG_RUNTIME_DIR、runtime_dir、embedded_server_would_run) も含む。既存フィールドは変更しない (追加のみ)。
- `TVJP_DEBUG_STATE=1` で、GUI が現在の状態 (選択チャンネル、再生状態、
  fps、ドライバ状態) を `~/.cache/tvjp/debug-state.json` に約 2 秒ごとに
  書き出す。ハーネスはスクリーンショットなしで状態を読める。
  `chrome.embedded_wayland` にはソケット名・ソケットパス・クライアント数・
  toplevel マップ有無・各サイズ・フレームシリアル・最終ポインタが入る。
- `tvjp --wayland-status` / `scripts/gui-debug.sh wayland`: 静的な `wayland` セクション + 実行中の GUI のデバッグ状態ファイルから読んだライブ状態 (`live`) を JSON で出す (GUI もサーバも起動しない。終了コードは常に 0)。ハーネス版は外側セッションの WAYLAND_DISPLAY / ソケット一覧と状態ファイル要約も出す。`status` にも Wayland 要約が出る。`dump` には `wayland-status.json` が追加される。
- 終了は状態ファイルの PID 指定でのみ行う。`pkill -f` は使わない
  (自分の SSH コマンド行にマッチしてセッションを殺す)。

## Wayland

- Embedded Wayland Server (`wayland` feature、0.6.0 から既定で有効。`--no-default-features` で外せる)。tvjp 自身が Wayland サーバになり、Chrome をクライアントとして起動して egui のタイルに合成する。X11 方式は残し、`WAYLAND_DISPLAY` の有無で切り替える。サーバ起動失敗時は X11 方式にフォールバックする。
- 2026-12-19 の修正 (実機フィードバックの 3 件): マウスのズレは Chrome 自身の --app モードの装飾 (サーフェスが configure より 32x42 px 大きい、ビューポート原点 (16, 34)) が原因で、サーバ側の全画面化で解消。キーボードが効かないのは evdev+8 の二重加算が原因で、生 evdev を送るように修正。Chrome レベルの全画面化はサーバが toplevel を最初から全画面状態で configure (F11 での出入り可)。ライブ Chrome プローブ: `cargo test --release --features wayland probe_ -- --ignored --nocapture --test-threads=1`。ネストした weston での GUI テストでは画面ロックを経た後のクリックが届かなくなることがあるため、weston は `--idle-time=0` で起動すること。
- SSH は tty セッションのため、GUI 作業には実セッションの `WAYLAND_DISPLAY` と `XDG_RUNTIME_DIR`（例: `/run/user/<uid>/wayland-0`）を指定する（`loginctl` で確認すること）。
- 実セッションでのテストは短時間・最小限にし、終了後はテストプロセスを確実に終了させること。他のユーザーのウィンドウや設定に触れないこと。
- マルチディスプレイでの透明化は 2026-12-19 に調査したが原因特定できず、再現もしなかった（実機は単一ディスプレイ）。コードに透明化する設定はない。
- 診断：`tvjp --diagnostics` に `wayland` / `embedded_wayland` を表示。`TVJP_DEBUG_STATE` には `chrome.embedded_wayland` と `web_tile` が追加される。ライブの内蔵サーバ状態は `tvjp --wayland-status` (GUI が `TVJP_DEBUG_STATE=1` で動いているときのデバッグ状態ファイルを読み返す。GUI もサーバも起動しない) と `scripts/gui-debug.sh wayland` (外側セッションの WAYLAND_DISPLAY / ソケット一覧 + `--wayland-status` + 状態ファイル要約) で見る。Xvfb 下では Wayland セッションが無いため embedded_wayland は無しになるのが期待結果 (X11 経路)。Wayland 経路のライブ確認はネストした weston か実機デスクトップで行う。

## やってはいけないこと

- force push はローカルにバックアップ (バックアップブランチや bundle) を取った後なら可。それ以外は禁止。main に直接コミットして push する (作業が完了するまで未コミットで残さない。各項目が完了したら速やかにコミットする)。
- 公開リポジトリのため、個人名・ホスト名・個人パスを入れないこと。
- 推測で書かないこと。確認した事実だけを書く。URL やセレクタを推測で
  作らないこと。確認できなかったものは、その旨を報告に書くこと。
- `CHANGELOG.md` の過去の記述は書き換えないこと (個人情報の除去など、明示的な指示がある場合を除く)。
- `~/tv-viewer-genre` は残しておくこと (削除しないこと)。
  isdbt-viewer には何もしないこと。
- ドングル購入・マルチビューは範囲外（Wayland 対応は 2026-12-19 に実装済み — 下記参照）。
