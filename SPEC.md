# TVJP — Television Viewer for Japanese Programs

このファイルは開発者向けの詳細仕様書 (SPEC) です。エンドユーザー向けの簡易な説明は README.md を参照してください。

RTL-SDR + gr-isdbt-jp (rx1seg) で受信したワンセグ放送をリアルタイムで表示するアプリ。
受信部と再生部は分離されており、再生部は MPEG-TS を入力として受け取るだけ
なので、ワンセグでも (将来の) フルセグでも同じものが使える。
さらに、実 Google Chrome (selenium-chrome バックエンド) で、
インターネットTV・ライブ配信 (Rチャンネル、TVer ライブ、ABEMA、YouTube Live、
NHK ONE (NHK G / NHK E)、TBS FREE、ニコニコ生放送、Twitch) も同じ画面で
見られる。CEF (Chromium Embedded Framework) の組み込み Web ビューと
Servo はフォールバックとしてコードは残してあるが、既定のビルドでは
コンパイルされない (Cargo の `cef` / `servo` feature で opt-in。
下記「Webチャンネル」参照)。

## 動作環境

- Ubuntu 26.04 (検証環境): ワンセグ視聴には RTL-SDR ドングル、FFmpeg、gr-isdbt-jp 1.1 以降が必要。FFmpeg / rx1seg がなくても tvjp 自体は起動し、Web チャンネルは視聴できる (ワンセグのみ利用不可。詳細は下記「ワンセグ再生部 (libtv_player.so)」参照)
- Web チャンネルにはブラウザ (Google Chrome または chromium-browser)
  と chromedriver が必要 (selenium-chrome バックエンド。Google Chrome
  の Widevine CDM を使う。TVer / ABEMA / NHK ONE の DRM 保護ストリーム
  も Google Chrome で見る。chromium-browser には Widevine CDM がない
  ため DRM は再生できないが、H.264/MSE の非 DRM チャンネルは見られる)。
  Google Chrome の Linux 版は公式には x86_64 のみ (32bit 版は廃止済み、
  ARM64 の公式ビルドなし。ARM では Chromium はあるが実 Chrome はない)。
  ブラウザの探索順は `TVJP_CHROME` (旧 `TV_VIEWER_CHROME` も読む) → `/opt/google/chrome/chrome`
  → `chromium-browser` (PATH) → `/snap/bin/chromium`。
  Chromium の場合は chromedriver も snap のもの (`/usr/bin/chromedriver`)
  を使い、プロファイルは `~/snap/chromium/common/tvjp-chrome`
  (snap からは実 `~/.cache` に書けないため) に置く。旧プロファイル
  `~/snap/chromium/common/tv-viewer-chrome` があり新プロファイルが
  なければ、旧プロファイルを使う。
- CEF バックエンドを使う場合のみ CEF ランタイムが必要
  (`~/.local/share/cef` に置くか、`CEF_PATH` で指定する。
  `scripts/bundle_cef.sh` で実行ファイルの隣に束ねることもできる)。
  ただし CEF は既定のビルドではコンパイルされない
  (`--features cef` で有効化。`make install FEATURES=cef`)。
- Rust 1.100.1 (`~/.cargo/bin/cargo`)
- 受信には gr-isdbt-jp の C++ スタンドアロン `rx1seg` を使う (Python は不要)。
  `rx1seg` は次の順に探す:
  1. 環境変数 `ISDBT_RX1SEG` (存在するパスのみ有効)
  2. `PATH` 中の `rx1seg` (gr-isdbt-jp の .deb は `/usr/bin/rx1seg` に入れる)
  3. 実行ファイルからの相対パス: リポジトリの隣に置いた
     `<repo>/../gr-isdbt-jp/build/apps/rx1seg`、またはリポジトリ内の
     `<repo>/gr-isdbt-jp/build/apps/rx1seg` (実行ファイルは
     `<repo>/target/{release,debug}/tvjp` にあるものとする)
  4. カレントディレクトリからの相対パス: `gr-isdbt-jp/build/apps/rx1seg`、
     `../gr-isdbt-jp/build/apps/rx1seg`
  想定する配置は、gr-isdbt-jp の .deb をインストールする形。ビルドツリーから
  使う場合は、2つのリポジトリを並べて置く形:
  ```
  <parent>/
    tvjp/      (このリポジトリ)
    gr-isdbt-jp/    (ビルド済み。build/apps/rx1seg があること)
  ```
  どれも見つからない場合はワンセグを利用不可とし、tvjp 自体は起動して Web チャンネルを視聴できる。ワンセグチャンネルを選ぶと「rx1segが見つかりません」と表示し、クラッシュしない。旧 Python フローグラフ用の
  `ISDBT_GRISDBT_BUILD` は不要になった。
- Rust 1.100.1 (`~/.cargo/bin/cargo`)

## ビルド

```sh
cd ~/tvjp
cargo build --workspace --release
```

> `--workspace` が必須。ルートはパッケージ兼ワークスペースルートのため、素の `cargo build` では tvjp だけがビルドされ、`libtv_player.so` (player クレート) がビルドされない。
>
> CEF / Servo は既定ではコンパイルされない (Cargo の `cef` / `servo`
> feature で opt-in)。有効化するには `cargo build --workspace --release
> --features cef,servo` とする。`make install FEATURES=cef` でもよい
> (FEATURES に cef を含む場合のみ CEF ランタイムもインストールされる)。

### ワンセグ再生部 (libtv_player.so) — FFmpeg がなくても起動する

ワンセグの TS 分離・H.264/AAC 復号・リサンプル・スケール (FFmpeg) は、別クレート `player/` (tv-player 0.1.0) を cdylib (`libtv_player.so`) としてビルドし、メインバイナリは FFmpeg を直接リンクしない。ワンセグ視聴開始時に `libloading` (dlopen) で読み込む。読み込みに失敗しても tvjp 自体は起動し、Web チャンネルは視聴できる。ワンセグは利用不可となり、その旨を地デジ欄とステータス行に表示する。

- 検索順: `TVJP_PLAYER_LIB` (旧 `TV_VIEWER_PLAYER_LIB` も読む。指定時はフォールバックなし) → 実行ファイルの隣 (`<exe-dir>/libtv_player.so`) → `<exe-dir>/../lib/tvjp/libtv_player.so` → `/usr/lib/tvjp/libtv_player.so` → `/usr/local/lib/tvjp/libtv_player.so` (各段で旧 `lib/tv-viewer/` の場所もフォールバックとして探す)。ABI バージョンを確認し、合わなければ読み込まない (FFmpeg のバージョン違いは読み込み失敗にとどまり、起動には影響しない)。
- `make install` はバイナリと一緒に `$(PREFIX)/lib/tvjp/libtv_player.so` にインストールする (既定 `~/.local/lib/tvjp/`)。
- VA-API (`--hwaccel vaapi`) も FFmpeg 経由のため、FFmpeg がない場合は VA-API も利用できない。
- ライセンス境界は維持する: FFmpeg は LGPL、tvjp の Rust コードは CC0、rx1seg は GPL の別プロセス。

CEF (`--features cef` を指定した場合のみ) は初回ビルド時に自動でダウンロードされる (`~/.local/share/cef` に置くと
次回以降のビルドが速くなる。`cef-rs` リポジトリの `export-cef-dir` で作れる)。
実行時に CEF ランタイムが必要なため、バイナリの隣に束ねる:

```sh
./scripts/bundle_cef.sh   # libcef.so や .pak、Widevine CDM (あれば) を target/release/ にコピー
```

## インストール

```sh
cd ~/tvjp
make install   # ~/.local/bin に入る (sudo 不要)
```

`make install` は次を入れる:

- バイナリ: `~/.local/bin/tvjp`
- CEF ランタイム (FEATURES に `cef` を含む場合のみ): `~/.local/bin/` の隣に libcef.so 等を束ねる (バイナリは `-rpath $ORIGIN` でリンクされているため、ランタイムはバイナリの隣に置く必要がある。`scripts/bundle_cef.sh` と同じ流儀。CEF ランタイムがない場合はインストールがエラーで止まる。`$CEF_PATH` または `~/.local/share/cef` に CEF ランタイムを置くこと。既定の `make install` ではインストールされない)
- Widevine CDM: `/opt/google/chrome/WidevineCdm` へのシンボリックリンクを置く (複製しない。DRM サービスに必要。Chrome 側に CDM が無い場合は `target/release/WidevineCdm` へのリンクにフォールバックする。なければ DRM は再生できない)
- ランチャー: `~/.local/share/applications/tvjp.desktop`
- アイコン: `~/.local/share/icons/hicolor/scalable/apps/tvjp.svg`
- 設定: `~/.local/bin/channels.toml` (初回のみ入れる。2回目以降は [[web]] を含むものは上書きしないため、画面で保存した音声モード等の設定が消えない。インストール済みのものが isdbt-viewer のもの ([[web]] なし) だった場合は channels.toml.bak に退避して tvjp のものに置き換える。インストール先の channels.toml は isdbt-viewer と共有される)

インストール後はアプリメニューから「TVJP - Television Viewer for Japanese Programs」(テレビビューア) を選んで起動できる。`~/.local/bin` が PATH に入っていない場合は、再ログインするか `~/.profile` を確認すること。

Web チャンネル用の chromedriver は `make install` でも deb でも入らない（2026-12-19 の方針変更：ブラウザのバージョンは環境で変わるため同梱しない）。インストール済みの Chrome に合うものを初回利用時に自動ダウンロードする（詳細は「Webチャンネル」の節を参照）。手動で用意する場合は `~/.local/bin/chromedriver` などに置くこと。

システム全体に入れる場合 (sudo が必要):

```sh
sudo make install PREFIX=/usr/local
```

アンインストール:

```sh
make uninstall   # PREFIX/DESTDIR を指定した場合は同じものを付けること
```

アンインストールしても `channels.toml`（GUIで保存した音声モード等の設定）は残ります。不要な場合は手動で削除してください。

パッケージング用にステージングする場合: `make install DESTDIR=/tmp/stage`

## deb パッケージ

`scripts/build-deb.sh` でバイナリ deb を組み立てる
(`tvjp_0.6.0-1_amd64.deb` と `tvjp-debug_0.6.0-1_all.deb` を `deb/` に作る。
deb ファイルは git 管理外)。PPA 向けのソースパッケージではなく、
シンプルなバイナリ deb である。Rust の依存関係 (thirtyfour、eframe、
tokio など) はビルド時に cargo が解決してバイナリに組み込むため、
deb 化では個別のパッケージ化は不要。PPA をやることになったらそのときに
ソースパッケージ化する (control ファイルの内容やファイル配置は流用できる)。

- バージョン: Cargo.toml のバージョン (0.6.0) に Debian リビジョン -1
  を付けたもの (0.6.0-1)。スクリプトが Cargo.toml から読む。
  0.2.0 系列では -1 から -4 まで上がった (-2 は chromedriver の同梱、
  -3 は chromedriver のバージョン照合とダウンロードフォールバック、
  -4 は chromedriver がない場合のエラーメッセージ改善)。
  新しい上流バージョン 0.6.0 ではリビジョンを -1 に戻した。
- ビルド: ビルドマシン上で `cargo build --workspace --release`。
  非対話 SSH では cargo が PATH にないため、スクリプトの先頭で
  `export PATH="$HOME/.cargo/bin:$PATH"` する。バイナリは
  `RUSTFLAGS="--remap-path-prefix=$HOME=/build"` と
  `CFLAGS`/`CXXFLAGS` の `-ffile-prefix-map`/`-fdebug-prefix-map`/
  `-fmacro-prefix-map` でビルドし、埋め込まれるパスから個人パス
  (`$HOME/...`) を除く。依存クレートのパニック位置文字列が
  cargo registry の絶対パスを含むため、通常ビルドではバイナリに
  1000 件超の `$HOME` 配下のパス文字列が入る。RUSTFLAGS だけでは
  aws-lc-sys が C ソースパス (`__FILE__`) を .rodata に埋め込むため
  103 件残る (strip しても消えない)。スクリプトはビルド後に
  `strings` で件数を確認し、残っていれば失敗させる (件数判定に
  すること。`set -o pipefail` 下で `grep -q` を使うと、最初の一致で
  終了した grep のせいで strings が SIGPIPE で死に、パイプラインが
  非ゼロとなって誤って通過してしまう)。
- `tvjp` の内容:
  - `/usr/bin/tvjp` (バイナリ)、`/usr/bin/tv-viewer` (tvjp へのシンボリックリンク)
  - `/usr/lib/tvjp/libtv_player.so`
  - `/usr/share/applications/tvjp.desktop`、`/usr/share/icons/hicolor/scalable/apps/tvjp.svg`
  - `/usr/share/tvjp/channels.toml` (既定の channels.toml。conffile にはしない)
  - `/usr/share/doc/tvjp/` に README.md、CHANGELOG.md、CC0-1.0.txt、copyright
  - control: Depends は `google-chrome-stable | chromium-browser`。
    libav* (libavformat62、libavcodec62、libavdevice62、libswscale9、
    libswresample6、libavutil60) と gr-isdbt-jp は Suggests
    (Recommends ではない)。postinst は update-desktop-database と
    gtk-update-icon-cache (利用可能な場合)。ldconfig は不要
    (libtv_player.so は dlopen で読み込むため、リンクはしない)。
- `tvjp-debug` の内容 (Architecture: all、スクリプトだけのため):
  - `/usr/bin/tvjp-gui-debug` (scripts/gui-debug.sh のコピー)
  - `/usr/share/doc/tvjp-debug/README` (簡単な使い方)
  - control: Depends は `tvjp, xvfb, maim, xdotool, x11-utils`。
- CEF は既定で無効のため、CEF ランタイムも WidevineCdm も含めない。
  FEATURES に cef を含むビルドはスクリプトが拒否する。
- 組み立ては `dpkg-deb --root-owner-group -b` (root 以外でビルドしても
  ファイルの所有者が root:root になるようにする)。
- 検証: `dpkg-deb --info` / `--contents` で control とファイル配置を確認し、
  `dpkg-deb -x` で展開して `tvjp --diagnostics` のスモークテストを行う。
  lintian は検証環境に未インストールのため実行していない。
  `sudo dpkg -i` での実インストールテストはできない (パスワードなし
  sudo がないため)。実インストールテストは実機での確認が必要。
- channels.toml のシステム既定パス: 探索順は `--channels` 引数 →
  `./channels.toml` → `~/tvjp/channels.toml` (旧名も) →
  `/usr/share/tvjp/channels.toml` → 実行ファイルの隣。
  システム既定から読み込んだ場合は、GUI 起動時に初回だけ
  `~/tvjp/channels.toml` へコピーし、以後はユーザー側のコピーを使う
  (`src/config.rs` の `writable_config`。コピーに失敗した場合は
  警告ログを出して読み取り専用で継続し、クラッシュしない)。
  ヘッドレスモード (`--diagnostics` など) ではコピーしない。
- 別ユーザーでの実行 (2026-12-19 の問題1): deb を入れただけでは、別ユーザーで
  チャンネル更新ができなかった。原因は chromedriver が `~/.local/bin` の
  ユーザー個人のものだけで、別ユーザーにはドライバが見つからず
  selenium-chrome バックエンドが無効 (`--diagnostics` で `chromedriver: null`、
  `selenium_chrome: false`) だったため。システム全体の chromedriver は
  `/usr/bin/chromedriver` しかなく、これは Chromium snap のスタブで
  Google Chrome 用には使えない。修正: deb と `make install` が
  Chrome for Testing の chromedriver を同梱し (`/usr/lib/tvjp/chromedriver` /
  `<prefix>/lib/tvjp/chromedriver`)、探索順に加えた。channels.toml 自体は
  システム既定 (`/usr/share/tvjp/channels.toml`) から読め、初回コピーも
  動くことを新規ユーザー相当 (HOME を空の一時ディレクトリ) のテストで確認。
  なお channels.toml がどこにもない場合 (deb 未インストールなど)、
  従来は GUI が stderr のエラーだけで無言終了していたが、2026-12-19 からは
  理由と対処法を示す小さなウィンドウを出してから終了する
  (`src/main.rs` の `missing_config_error`)。

- 別ユーザーでの実行の再調査 (2026-12-19 の問題3): 前回の修正 (deb への
  chromedriver 同梱、channels.toml 未検出時のエラー表示) の後も、別ユーザーで
  チャンネルが表示されずチャンネル更新もできないと報告された。再調査の結果、
  インストールされている deb は 0.2.0-1 のままで、0.2.0-3 は `deb/` にあるが
  未インストールだった (`dpkg -l tvjp` で確認)。0.2.0-1 は chromedriver を
  同梱していないため `/usr/lib/tvjp/chromedriver` が存在せず、別ユーザーでは
  `--diagnostics` が `chromedriver: null` / `selenium_chrome: false` となり
  チャンネル更新ができない。これが更新失敗の原因である。一方
  `/usr/share/tvjp/channels.toml` は 0.2.0-1 由来で存在し、インストール済み
  バイナリの `--diagnostics` でも新規ユーザー相当 (HOME を空の一時ディレクトリ)
  でもシステム既定から 143ch が読めることを確認したため、「チャンネルが全く
  表示されない」点は deb 未インストールだけでは説明できない。別ユーザーが
  実行したバイナリが `/usr/bin/tvjp` (0.2.0-1) か `~/.local/bin/tvjp`
  (他ユーザーからは読めない。`~/.local` は 700) かは未確認であり、deb
  0.2.0-4 のインストール後の実ユーザーでの再確認が必要。deb 0.2.0-3 の
  中身は `dpkg-deb --contents` で確認済み (chromedriver は root:root
  755、channels.toml は root:root 644 で全ユーザーから読める) で、
  `dpkg-deb -x` で展開したツリーから新規ユーザー相当で `--diagnostics`
  を実行し、chromedriver が解決され `selenium_chrome: true` になることと、
  展開した channels.toml が読める (141ch) ことを確認した。
  仮説「deb をインストールすれば別ユーザーでも表示・更新できる」は
  `--diagnostics` の範囲で検証済みで、GUI での実ユーザー確認が残っている。
  コード側の修正: chromedriver がない場合のエラーを日本語で対処法付きに
  した (`src/chrome.rs` の `start_inner` と `run_driver` のエラー、
  `src/refresh.rs` の context)。チャンネル更新に失敗するとステータス行に
  「チャンネル更新に失敗: チャンネル更新用の Chrome を起動できません: ...」
  と出る。さらに、ドライバが壊れていて全セクションが失敗した場合
  (最後の手段の候補で起動を試みて失敗する形) は、従来は「ABEMA 失敗 / ...」
  だけだったが、要約の末尾に「chromedriver が起動しませんでした。
  deb パッケージでインストールした場合は deb を入れ直してください」と
  対処法を付ける (`src/refresh.rs` の `driver_failed`。全セクション失敗
  かついずれかの失敗理由に chromedriver が含まれる場合のみ)。
  channels.toml がどこにもない場合のエラーウィンドウは前回から
  あり、deb の入れ直しを案内する文言になっている。
  なお、調査中に実機の deb が 0.2.0-3 にインストールされた (実機での作業)。
  インストール後の確認: 新規ユーザー相当で `/usr/bin/tvjp --diagnostics`
  を実行し、chromedriver が `/usr/lib/tvjp/chromedriver` から解決され
  `selenium_chrome: true` になることと、channels.toml がシステム既定から
  読める (9ch / 141ch) ことを確認した。

## 起動方法

```sh
# ライブ視聴 (ch27 NHK G で自動起動)
./target/release/tvjp

# 録画TSファイルの再生
./target/release/tvjp --file <録画TSファイル>

# ヘッドレス復号テスト (GUIなしで復号し、1枚PNGを保存)
./target/release/tvjp --play-file <ts> --png-out /tmp/frame.png

# ヘッドレス受信テスト (GUIなしで約20秒受信し、パケット数・sync率を表示)
./target/release/tvjp --live-test ch27 20

# ヘッドレス受信+復号テスト (最初のフレームが出てから20秒ぶん復号し、PNGを保存)
./target/release/tvjp --live-decode ch27 20
```

デスクトップで使う場合: `make install` 後はアプリメニューから「TVJP - Television Viewer for Japanese Programs」を選んで起動できる。ターミナルから上記のコマンドで起動することもできる。
初回起動・チャンネル切替から映像が出るまで 10〜25 秒ほどかかる
(rx1seg 起動 + TMCC ロック + ストリーム判定のため)。
音声は ALSA の既定出力 (48kHz ステレオ) から出る。

## VA-API ハードウェア復号 (オプション、既定はソフトウェア復号)

Haswell iGPU の VA-API で H.264 復号できる (ドライバ Intel i965 2.4.1、
`VAProfileH264ConstrainedBaseline/Main/High` の VLD に対応)。
有効化は2通り (CLI が優先):

```sh
./target/release/tvjp --hwaccel vaapi            # GUI / --play-file / --live-decode すべてで有効
# または channels.toml に hwaccel = "vaapi" と書く (永続化)
```

要件: `/dev/dri/renderD128` が読めること (render ノードへのアクセス権が必要)。
デバイスは環境変数 `ISDBT_VAAPI_DEVICE` で変更できる。
dpkg 上 `i965-va-driver` は not-installed と表示される環境でも、
`/usr/lib/x86_64-linux-gnu/dri/i965_drv_video.so` が存在すれば動く。

フォールバック: VA-API の初期化・オープンに失敗したら警告を出して
ソフトウェア復号に切り替わる (クラッシュ・終了しない)。
画面の状態行には実際に使われているデコーダが「VA-API」/「ソフトウェア」
と表示される (フレームから判定したもの)。

注意: ワンセグ (320x180) では CPU 使用率の差はほとんどない。フルセグ
(1920x1080) や弱い CPU で効いてくる想定。Xvfb 上の GUI でも VA-API は
使える (render ノードを直接使うため)。

## チャンネル

`channels.toml` に 9ch (ch18 tvk / ch20 TOKYO MX / ch21 フジ / ch22 TBS /
ch23 テレ東 / ch24 テレ朝 / ch25 日テレ / ch26 NHK E / ch27 NHK G)。
ドングルの周波数誤差 -75ppm の補正 (`指定周波数 = 中心周波数 × (1 - 75e-6)`) と
GI 1/8 を受信側で適用する。

## ジャンル

画面上部の「ジャンル:」ラジオボタンで選んだジャンルだけがチャンネル
リストに表示される。既定は「総合」。
ドロップダウンは開くと別ウィンドウの Chrome に隠れてしまうため、
常時表示のラジオボタンにした (2026-12-17)。
ジャンルは `channels.toml` の各エントリの `genre` フィールドで決まり、
ジャンルがないエントリ (ワンセグ全チャンネルなど) は「総合」になる。

ジャンルの一覧は Rチャンネル TV (https://channel.rakuten.co.jp/tv) の
ジャンルタブをベースにしている (2026-12-17 確認: ニュース／報道,
スポーツ, 情報／ワイドショー, ドラマ, 音楽, バラエティ, 映画,
アニメ／特撮, ドキュメンタリー／教養, 趣味／教育, キッズ,
その他（年齢制限）; 「全57チャンネル」)。短い名前でサービスをまたいで
共有する (例: ニュースは Rチャンネル ニュース／報道と YouTube Live
News、アニメは Rチャンネル アニメ／特撮と ABEMA アニメ)。
ABEMA の CM チャンネル (CM 専用のチャンネル) は「情報」に入り、
「年齢制限」には Rチャンネル TV の年齢制限チャンネル (5ch) が入る
(一覧に表示するのみで、年齢制限の内容自体は tvjp では再生しない)。
VTuber はニコニコ生放送のカテゴリ用に追加した。
ジャンルの再編 (2026-12-17): 映画はドラマに、バラエティは情報に、
キッズはアニメに、ゲームは趣味に統合し、情報／ワイドショーは情報に、
ドキュメンタリー／教養は教養に、趣味／教育は趣味に改名した。
「その他」ジャンルはなくした。現在のジャンルは 11 個:
総合、ニュース、スポーツ、情報、ドラマ、音楽、アニメ、教養、趣味、
VTuber、年齢制限。

割り当て (`channels.toml`):
- 趣味: Twitch、ニコニコ生放送「ゲーム」
  (https://live.nicovideo.jp/recent?tab=live)、「ニコ生ゲーム」
  (https://site.live.nicovideo.jp/recent/namagame.html)、
  YouTube Live ゲーム (https://www.youtube.com/gaming)。
  ABEMA の「麻雀」「将棋」「釣り」を含むチャンネルも趣味。
  Rチャンネル TV の「趣味／教育」も趣味になる。
- VTuber: ニコニコ生放送「VTuber」
  (https://live.nicovideo.jp/recent?tab=vtuber)。
- ニュース: ABEMA の「NEWS」または「ニュース」を含むチャンネル
  (ABEMA NEWS、ABEMA NEWS会見。名前はそのまま。「NEWS」を除くと
  「ABEMA NEWS」が「ABEMA」になり、既存の「ABEMA」(abema-anime、
  アニメ) と重なるため)、YouTube Live ニュース (チャンネルごとに展
  開。ライブタブの「ライブ配信中 - ニュース」シェルフから「チャンネ
  ル更新」で取得。2026-12-18 は 12ch)、TBS FREE (ライブは 24時間ニュース)。
- スポーツ: YouTube Live スポーツ (https://www.youtube.com/sports)、
  ABEMA の「SPORTS」「格闘」「プロレス」「競輪」「オートレース」
  「BOATRACE」「ボートレース」を含むチャンネル。「釣り」は趣味に移した。
- ドラマ: ABEMA の「ドラマ」「時代劇」「コメディ」「ロマンス」を
  含むチャンネル。名前から「ドラマ」を除く (「時代劇」は残す)。
  Rチャンネル TV の「映画」もドラマになる。
- アニメ: ABEMA の「アニメ」「異世界」「ファンタジー」「ジャンプ」
  を含むチャンネル。名前から「アニメ」を除く。「ジャンプ」は広すぎる
  可能性があるため、ソースに注釈あり。名前から決まらないチャンネルは
  Wikipedia でアニメ判定する (後述)。
  Rチャンネル TV の「アニメ／特撮」「キッズ」もアニメになる。
- 音楽: ABEMA の「HIPHOP」を含むチャンネル。
- 情報: ABEMA の CM チャンネル (「CM」を含むチャンネル名。CM 専用の
  チャンネルが対象で、コマーシャル一般のことではない。特定のジャンルが
  決まる名前はそちらが優先される)。
  Rチャンネル TV の「情報／ワイドショー」「バラエティ」も情報になる。
- 教養: Rチャンネル TV の「ドキュメンタリー／教養」が教養になる。
- 年齢制限: Rチャンネル TV の年齢制限チャンネル (5ch。バックエンド
  API から取得する。後述)。一覧に表示するのみで、年齢制限の内容自体は
  tvjp では再生しない。将来の CS 対応でもこのジャンルを使う。
- TVer の地上波系列 (日テレ系、テレ朝系、TBS系、テレ東系、フジ系)
  はジャンルキーワードがないため「総合」になる。

ジャンル内での並び順は、国内 → 海外 → アジア → 韓国 → 中国 → 英語
(キーワードは実際のチャンネル名から決めた。「海外ドラマ映画」
が海外、「アジアドラマ」がアジア、「韓国…」が韓国、「中国…」が中国、
「[英語]…」が英語で最後、それ以外は国内。「K」を
接頭辞に持つ名前 (「K WORLD」など) も韓国にする)。

### チャンネル更新ボタン

画面上部の「チャンネル更新」ボタンを押すと、サイトを Selenium
(使い捨ての Chrome プロファイル) で開いてチャンネル名と ID を
取得し、`channels.toml` の自動更新セクションを書き換えて再読み込み
する。ABEMA は API (https://api.abema.io/v1/channels) から取得し、
ジャンル判定と名前短縮も適用する。ジャンルが名前から決まらない
チャンネルは、日本語版 Wikipedia (MediaWiki API) でアニメ判定する
(「Infobox animanga」または「TVAnime」があればアニメ。「[名前]」と
「[名前] (アニメ)」の両方を検査)。ABEMA API にはジャンル情報はない。
Rチャンネル TV のチャンネルは、TV ページが読み込むバックエンド API
(https://backendapi.channel.rakuten.co.jp/platform/content/channels?platform=WEB)
から取得する (全年齢 53ch + 年齢制限 5ch)。ジャンルは API の genreId
から決める (1 ニュース、2 スポーツ、3 情報、4 ドラマ、
5 音楽、6 情報、7 ドラマ、8 アニメ、9 教養、
11 趣味、13 アニメ、14 年齢制限)。TV ページの
`div.chakra-skeleton > img` の alt は番組タイトルしか取れないため
(後述)、件数だけ報告する。TVer は各系列の
安定した URL (日テレ系 /live/ntv、テレ朝系 /live/ex、TBS系 /live/tbs、
テレ東系 /live/tx、フジ系 /live/cx) で切り替える。TBS FREE / NHK は
チャンネル名を抽出して結果に表示するだけ (URL は変わらないため
書き換えない)。TBS FREE の抽出は `.sliderRefocus` の aria-label を
使う (ライブは 24時間ニュースのみ)。TVer のチャンネル数は決め打ち
しない (独立局が増える可能性があるため)。

Rチャンネル TV の注意: `div.chakra-skeleton > img` の alt 属性は
チャンネル名ではなく現在放送中の番組タイトルである
(2026-12-17 確認: alt の一覧が番組表の番組タイトルと一致)。
そのため Rチャンネル TV のチャンネルごとのエントリは alt からは
作れない。ジャンル選択の `<select name="ジャンル">` が自動操作では
再フィルタされない (JS での value 代入、WebDriver クリック、
ポップアップ除去のいずれも 52ch の既定表示のまま) ため、TV ページが
読み込むバックエンド API から名前・ID・ジャンルを取得してエントリを
作る (全年齢 53ch + 年齢制限 5ch、genreId 14 は R15+;
`?channel=<id>` が各チャンネルの URL)。年齢制限チャンネルは一覧に
表示するのみで、年齢制限の内容自体は tvjp では再生しない。
チャンネル名は API のものをそのまま使う (「日テレNEWSセレクト
グルメや生活情報、ニュース解説満載！」のようにタグラインを含む
名前もある)。`?channel=<id>` の初期ロード時ディープリンクは未確認
だが、エントリの正規リンクとして採用している。

## 音声モード

二重音声 (主音声/副音声) の番組では、1つのステレオ AAC ストリームの
2チャンネルが主音声 (ch 0) / 副音声 (ch 1) になっている (デュアルモノ)。
そのまま再生すると両方の音が同時に聞こえるため、画面上部の
「音声: 主音声 / 副音声 / ステレオ」で切り替える。主音声は ch 0 を両耳へ、
副音声は ch 1 を両耳へ、ステレオはそのまま再生する。切り替えは再起動なしで
次の音声チャンクから反映される。選択は `channels.toml` の `audio_mode`
("stereo" 既定 / "main" / "sub") に保存され、次回起動時にも使われる。

## Webチャンネル (インターネットTV・ライブ配信)

画面上部の「Web:」行から選ぶ。すべての Web チャンネルは実 Google Chrome
(selenium-chrome バックエンド) で開く。Chrome は別ウィンドウだが、
`--app` モードで装飾を消し、親ウィンドウの移動・リサイズに合わせて
タイル領域にぴったり重ねるので、見た目上はタイルに埋め込まれている
ように見える (詳細は下記)。操作 (再生・音量・ログイン) は Chrome の
ウィンドウで行い、映像と音声は Chrome のウィンドウから出る。
CEF (Chromium) のオフスクリーン描画をタイル内に表示するバックエンドと
Servo バックエンドは、コードは残してあるが既定のビルドではコンパイル
されない (Cargo の `cef` / `servo` feature で opt-in。
`channels.toml` の `[[web]]` の `backend` で選べる。`backend` を
省略した場合の既定は、CEF ありのビルドでは `cef`、CEF なしのビルド
では `selenium-chrome`)。CEF の場合はマウス/キーボード操作もページに
渡し (再生ボタンのクリック、スクロール、検索ボックスへの文字入力など)、
音声は CEF から PCM を受け取りワンセグと同じ cpal 出力から出す。映像と
音声の同期は Chromium 内で行われる。CEF / Servo を指定したチャンネル
を CEF / Servo なしのビルドで選ぶと「このビルドでは無効化されています」
と表示される。

`channels.toml` の `[[web]]` に一覧がある (143エントリ。ライブページ優先: 8サービス + ABEMA 61チャンネル + Rチャンネル 58チャンネル):

| チャンネル | URL | ログイン | DRM (Widevine) | 確認結果 (2026-12-15, Xvfb) |
| --- | --- | --- | --- | --- |
| Rチャンネル (58チャンネル) | https://channel.rakuten.co.jp/tv?channel=<id> | 不要 | なし | selenium-chrome バックエンド。チャンネル単位のエントリ (58ch、2026-12-17、バックエンド API)。トップページへのエントリは削除した (2026-12-17)。読み込みが重いためページ load 戦略は eager (DOMContentLoaded) にしている (2026-12-17: normal だと goto が 45 秒タイムアウトし、画面追従と切替が止まった) |
| TVer ライブ | https://tver.jp/live/ | 不要 | あり | selenium-chrome バックエンド。ライブ一覧ページ表示可 (各局のタブ、リアルタイム、配信予定の番組)。エピソードページで本編の DRM 動画が再生される (blob, 1280x720, currentTime が進む。15 秒のプリロール広告の後に本編)。ライブ番組の再生は DRM テストで確認 (下記「検証」参照) |
| ABEMA (61チャンネル) | https://abema.tv/now-on-air/<id> | 不要 | あり | selenium-chrome バックエンド。チャンネル単位のエントリ (2026-12-19 は 61ch。`https://abema.tv/timetable` の「チャンネル別」から取得)。編成は頻繁に変わるため、将来の更新が必要になる可能性がある。ABEMA NEWS チャンネルで DRM 再生を確認 (DRM テスト)。トップページのエントリは削除した。チャンネル名は短くしてある (「チャンネル」を除く) |
| YouTube Live | https://www.youtube.com/channel/UC4R8DWoMoI7CAwX8_LjQHig/livetab | 不要 | なし | selenium-chrome バックエンド。チャンネルのライブタブ (ライブ配信の一覧)。旧 `/feed/live` は空の応答だったため 2026-12-18 に変更。ニュースは「チャンネル更新」でチャンネルごとに展開する (2026-12-18 に 12ch) |
| NHK ONE（NHK G） | https://www.web.nhk/tv/g1 | 要 (アカウント登録) | あり | selenium-chrome バックエンド。ページ表示可 (G 総合、現在放送中)。「ご利用にあたって」の確認はドライバが自動で行い、<video> が現れる (2026-12-18)。ドライバは動画上のポスター (オーバーレイ) を実マウスクリックしてプレイヤーを起動する (2026-12-18)。ドライバの経路でログインなしに再生され、全画面化もできた (2026-12-18 16:32、fullscreen=true)。全画面ボタンは aria-label を持たず見える文字だけが「全画面表示」のため、ドライバの aria-label セレクタは一致しないが、CSS コンテナ充填のフォールバックで全画面化できる。ニュース番組は Widevine ライセンスが必要で、ログインなしではストリームが復号されず再生されない場合がある。再生にはログインが必要 (利用者の作業)。EME は解決する。CEF では再生不可 (下記) |
| NHK ONE（NHK E） | https://www.web.nhk/tv/e1 | 要 (アカウント登録) | あり | selenium-chrome バックエンド。ページ表示可 (Eテレ、現在放送中)。NHK G と同じく確認はドライバが自動で行い、ポスターをクリックしてプレイヤーを起動する (2026-12-18)。視聴無料の番組はログインなしで再生される (みたてるふぉーぜで確認、2026-12-18)。ドライバの経路でもログインなしに再生され、全画面化もできた (2026-12-18 16:32、fullscreen=true)。全画面ボタンは aria-label を持たないが、CSS コンテナ充填のフォールバックで全画面化できる。ライセンスが必要な番組はログインが必要。EME は解決する |
| TBS FREE | https://cu.tbs.co.jp/playlist/simul | 不要 | なし | selenium-chrome バックエンド。同時配信 (ライブ) ページ表示可 (TBS FREE ヘッダ、Live/Stream タブ、「LIVE 配信中」バッジ)。新 URL (利用者から教えてもらったもの) で確認 |
| ニコニコ生放送 | https://live.nicovideo.jp/ | 不要 (コメント等は要) | なし | selenium-chrome バックエンド。ページ表示可 (ヘッダ、検索、放送するボタン、トップナビ)。ライブ一覧ページ |
| Twitch | https://www.twitch.tv/ | 不要 | なし | selenium-chrome バックエンドで再生可。フロントページ表示可 (ライブバッジ付きの配信)。CEF ではエラー #4000 (H.264 なし)。Servo バックエンドは実装済みだが非採用 (下記) |

- **サイトごとの User-Agent 偽装** (`channels.toml` の `[[web]]` の
  `user_agent`)。プリセットは `windows-chrome` (このエンジンの UA
  (実測: `Mozilla/5.0 (X11; Linux x86_64) ... Chrome/158.0.0.0 ...`)
  のプラットフォーム部分だけを Windows 11 + Chrome に置き換えたもの)、
  `android-chrome` (同じく Android の Chrome として送るもの。
  プラットフォーム部分を `(Linux; Android 10; K)` に置き換え `Mobile`
  を付ける。Chrome 110 以来の削減済み・固定値で、実機の Android
  バージョンや機種名は入らない。Chrome のバージョンはエンジンの実測値
  のまま)、`iphone-safari` (iPhone の Safari として送るもの。
  `Mozilla/5.0 (iPhone; CPU iPhone OS 18_6 like Mac OS X)
  AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Mobile/15E148
  Safari/604.1`。エンジンの UA からは導出できないため、Safari 26 の
  実際の文字列を定数として記録してある。Safari の進版で古くなる可能性
  がある)。いずれもリクエスト単位の `User-Agent` ヘッダ上書きで、
  `navigator.userAgent` (JS 側) は変わらない。フル文字列のリテラル指定
  も可。既定は偽装なしで、どのサイトにもモバイルプリセットは適用して
  いない。モバイルの UA ではサイトがモバイル版レイアウトを返す。
  2026-12-15 に繋がらなかった 5 サイトで再確認したが、UA 偽装で直った
  サイトはなかった (原因は DRM / H.264 不足で、UA ブロックではない)。
  NHK ONE だけ `windows-chrome` を残してある (「このブラウザでは
  再生できません」が表示されなくなったため。ただしアカウント登録
  モーダルと DRM が残り、再生は不可)。偽装が実際に送られていることは
  httpbin.org/user-agent で確認済み (3 プリセットとも)。
- **すべての Web チャンネルは実 Chrome (Selenium) で見る** (`channels.toml` の
  `[[web]]` の `backend = "selenium-chrome"`。全143エントリ。2026-12-15 に
  CEF から切り替えた。CEF / Servo はフォールバックとして残す)。
  tvjp が chromedriver を子プロセスで起動し、thirtyfour クレートで
  実 Chrome を駆動する。Chrome は別ウィンドウで開くが、見た目上は
  egui タイルに埋め込まれているようにする: `--app=<URL>` モード
  (タブ・アドレスバーなし) で起動し、X11 の `_MOTIF_WM_HINTS` で
  ウィンドウ装飾 (タイトルバー・枠) を消し、親ウィンドウの移動・
  リサイズに合わせて Chrome ウィンドウをタイル領域にぴったり重ねる
  (タイルの画面上の位置は `ViewportInfo::inner_rect` + タイルの
  ウィンドウ内位置から計算。Chrome ウィンドウには `WM_TRANSIENT_FOR`
  で親を指す transient を設定してあり、WM が Chrome を親の上に保つ。
  500 ms ごとの tick でも再適用し、ウィンドウ発見時・Follow 受信時には
  即座に適用する (2026-12-15 の修正)。親をドラッグしても Chrome は
  下に隠れない)。切り替え時の堅牢化 (2026-12-18): セッション再起動
  (UA 変更) 時に旧ブラウザがまだ終了していないと discovery が旧ウィ
  ンドウを拾うことがあるため、子プロセスを起動時刻の新しい順に試す。
  追跡中のウィンドウが死んでいたら忘れて再 discovery する。ナビゲー
  ション完了後にもタイル rect とスタッキングを再適用する。タイル自体には
  「Chromeで再生中（タイルに表示）」と表示される (Chrome が出ない
  場合の予備表示)。
  tvjp が終了するときは、tvjp が起動した chromedriver と
  その Chrome だけを確実に終了する (2026-12-18 の修正)。chromedriver
  は専用のプロセスグループのリーダーとして起動し、終了時にはその
  グループ全体に SIGTERM (猶予 2 秒後に SIGKILL) を送るので、Chrome
  本体とその子プロセスも残らない。ユーザーが自分で開いた Chrome は
  別のプロセスグループ・別のプロセスツリーに属するため、決して終了
  しない。終了時に chromedriver が応答しなくても、セッション終了は
  10 秒で打ち切ってからグループ終了に進むため、tvjp が終了処理
  で止まることはない。チャンネル切り替えでセッションを再起動する際
  (UA 変更時) も、旧セッションの Chrome 子プロセスを終了してから新
  セッションを作る。なお SIGKILL では終了処理が走らないため、その
  場合に残ったプロセスは手動で終了する必要がある。
  映像と音声は Chrome のウィンドウから出る。音声はシステムの音声出力
  (PulseAudio 等) 経由で、ワンセグの cpal 経路は使わない。ログインは
  Chrome のウィンドウの中で行い、Cookie は `~/.cache/tvjp/chrome`
  に保存される (CEF の `~/.cache/tvjp/cef` とは別。旧プロファイル
  `~/.cache/tv-viewer/chrome` / `~/.cache/tv-viewer/cef` があり新プロファイルが
  なければ、旧プロファイルを使う)。
- **Web チャンネルは自動再生し、動画はウィンドウ内で全画面になる**。
  チャンネルに切り替えると、Rust 側のプレイヤードライバ (drive_player)
  がページのプレイヤー自体を操作する。以前は JavaScript で動画要素に
  直接 play() し、動画だけを CSS で広げていたが、各サービスでうまく
  動かなかった (プレイヤーのボタンが使えなくなる、TVer の play() が
  AbortError になる、Rチャンネルがすぐ止まるなど) ため、ボタンを
  使う方法に変えた (2026-12-18)。手順: (1) オーバーレイを閉じる
  (Rチャンネルの「ログインせずに今すぐ見る」(次へ)、ABEMA の無料視聴
  アンケートとオンボーディングモーダル)。(2) 再生はプレイヤーの再生
  ボタンを WebDriver のクリックで押す (信頼できるユーザー操作なので
  音声付き再生ができる)。ボタンは動画にマウスをホバーしないと表示
  されないことがあるため、クリック前に必ず動画上にマウスを移動させる
  (中心と下端の 2 回。同じ位置への移動では mousemove が発生しない
  ため)。ボタンが無い場合は動画自体のクリック、それでもダメなら
  ミュート再生 + ミュート解除 (フォールバック)。(3) ミュート解除も
  プレイヤーのボタンで (ホバーしてから)。(4) サイドバーがあれば閉じる。
  (5) 全画面はプレイヤーの全画面化ボタンを押す。ボタンがモニター全体
  の全画面 (Fullscreen API) を呼ぶ場合はそれを抜けて、代わりに
  プレイヤーのコンテナを CSS でウィンドウいっぱいに広げる (video +
  コントロールが一緒に来る)。これは**ウィンドウ内**の全画面で、Chrome
  ウィンドウ自体は通常のウィンドウのままタイルに追従する。OS レベル
  の全画面化ではない。コンテナは `<body>` の直接の子に移動する
  (ページの中だとサイトのヘッダが重ね順で上に来て、動画の上にヘッダが
  表示されてしまうため。Twitch で確認)。祖先の transform / filter /
  contain は解除する (Twitch のカルーセル)。ポーラーはページの寿命
  いっぱい動き、動画の差し替え・スタイルのリセット・コンテナの移動に
  も追従して広げ直す。最後に Escape を押して、遅れて出るポップアップ
  (Rチャンネルのキャンペーンモーダル、30 秒ほどで出る。中身は別オリジン
  の iframe で、トップ文書からは閉じるボタンが押せない) を閉じる。
  サービスごとのボタン: Rチャンネルは自動再生 (再生ボタンは無い。
  全画面ボタンは次へ + ミュート解除の後に出る)。TVer は
  `button[aria-label="再生"]` (ポスター全体がボタン)、サイドバーは
  「メニューを閉じる」、全画面ボタンは無いので CSS で広げる。ABEMA は
  自動再生 (アンケート回答でプレイヤーが作り直されるため、動画にデータ
  が来るまで待ってから操作し、再生開始を最大 60 秒待つ。その間に
  play() を定期的に再試行する。アンケート無しなら 9 秒ほどで再生が
  始まる)。ウェルカムモーダルは再生を止めるため、ポーラーが「あとで」
  を押して閉じる (起動中のみ。起動後はユーザーの操作に任せる)。
  TBS FREE は `button[aria-label="Play Video"]`、全画面ボタン
  はホバーしても WebDriver から操作できないため CSS で広げる。Twitch は
  自動再生、サイドバーは「サイドナビを折りたたむ」、全画面ボタンは
  Fullscreen API を呼ぶため CSS で広げる。ミュート解除は
  `button[aria-label*="ミュート"]` (ラベルは状態で変わる。ミュート時
  は「ミュート解除（m）」。JS で muted=false にしてもプレイヤーが
  戻すため、ボタンで解除するしかない)。ページが起動直後に動画を
  止めてしまった場合 (Rチャンネルが数秒で止める) は、ユーザー操作が
  無ければ起動後 30 秒以内・最大 3 回まで再開を試みる。ライブ配信で
  再生位置がライブエッジから遅れて固まった場合は、バッファ末端
  (ライブエッジ) にシークしてから再生する (seekable.end は Infinity
  になるため使わない。誤って 2^32 にシークすると動画が止まる)。
  ユーザーが一時停止してもドライバが勝手に再開しない。各サービス
  1 チャンネルずつで検証 (Rチャンネル、ABEMA NEWS、TBS FREE、Twitch
  で再生＋全画面を確認。TVer ライブは番組が同時配信される時間帯のみ
  動画があり、その場合は再生＋全画面を確認。YouTube Live ハブ、
  ニコニコ生放送一覧、NHK ONE (ログイン壁) は動画が無いため報告のみ)。
  サイトごとの `user_agent` も Chrome 側に適用される
  (ChromeOptions の `--user-agent`。CEF のヘッダ上書きと違い、
  `navigator.userAgent` (JS 側) も変わる)。Web チャンネルから離れると
  きやアプリ終了時には Chrome をきちんと閉じる (Web チャンネル同士の
  切替では Chrome を使い回す)。親ウィンドウを最小化すると Chrome
  ウィンドウも隠れ、復帰すると再表示される (ドライバスレッドが
  500 ms ごとに親の状態を X11 で確認。別ワークスペースに移った
  場合も同様に隠れる)。
  制限: この方式は X11 限定。Wayland では下の Embedded Wayland
  Server を使う (`wayland` feature が既定で有効 (0.6.0 から)。`--no-default-features`
  のビルドでは Wayland で連動しない)。フォーカスは親と Chrome で別々
  (Chrome 側をクリックすると Chrome にフォーカスが移る)。速い
  ドラッグでは Chrome が一瞬遅れて追従する。装飾除去は xfwm4 で
  確認済み (プロパティの型を `_MOTIF_WM_HINTS` アトムにしないと
  xfwm4 は無視する。実装は `src/xwin.rs`、std のみで X11 プロト
  コルを直接話す)。
- **Wayland では Embedded Wayland Server で Chrome をタイルに埋め込む**
  (2026-12-19, `wayland` feature。0.6.0 から既定で有効。問題2の対応)。Wayland では X11 の
  ウィンドウ操作が使えないため、tvjp 自身が最小限の Wayland サーバに
  なる (godot_wayland を参考にした方式。Godot 内に Wayland サーバを
  埋め込むモジュールと同様の発想で、tvjp 内にサーバを埋め込み、Chrome
  をそのクライアントとして起動して描画を egui のタイルに合成する)。
  実装は `src/wayland_embed.rs` (wayland-server 0.31 +
  wayland-protocols 0.32 + xkbcommon。smithay は使っていない — 最小限
  のプロトコルだけなら wayland-server の直接実装で足り、依存関係と
  ビルド時間を抑えられるため)。提供するプロトコル: wl_compositor、
  wl_shm、wl_output、wl_seat (ポインタ + キーボード)、xdg_shell、
  wl_subcompositor、wl_data_device_manager (スタブ。クリップボード /
  ドラッグ&ドロップは未実装)。zwp_linux_dmabuf_v1 は提供しないため
  Chrome は wl_shm のソフトウェアバッファにフォールバックする (この
  マシンでは動画デコードもソフトウェアのため問題にならない)。
  Chrome の起動: chromedriver に `WAYLAND_DISPLAY=<tvjp-wayland-<pid>>`
  と `XDG_RUNTIME_DIR` を渡し、Chrome に `--ozone-platform=wayland`
  を付ける (chromedriver 経由の起動時に環境変数・引数を渡す。`--app`
  と `--window-size` は X11 方式と同じ)。ソケットは
  `$XDG_RUNTIME_DIR/tvjp-wayland-<pid>` (XDG_RUNTIME_DIR が無い場合
  (SSH 経由の起動など) は `/run/user/<uid>` にフォールバック)。
  合成: Chrome の wl_surface の shm バッファを読み、RGBA に変換して
  `web` テクスチャ (CEF と同じスロット) としてタイルに表示する。
  フレームは toplevel サーフェス (とそのサブサーフェス。親のフレーム
  にブリット) のものだけを採用し、カーソル用の 24x24 サーフェスなど
  は採用しない。xdg_toplevel.configure でタイルのサイズを Chrome に
  伝え、リサイズに追従する。タイルにはアスペクト比を保ってフィットさせる。
  (2026-12-19 の修正。実機フィードバックの 3 件。
  (a) マウスのズレ: 原因は座標変換ではなく Chrome 自身のウィンドウ装飾
  だった。--app モードの Chrome は configure したサイズの周囲に装飾
  (左右 16px、上部 34px、下部 8px) を付けて 32x42 px 大きいサーフェスに
  なり、ビューポート原点が (16, 34) ずれるためクリックが外れていた
  (実測: サーフェス 1312x762 に対し configure 1280x720。タイル→
  サーフェス変換自体は正しかった)。
  (b) キーボードが効かない: 原因はフォーカス不足ではなくキーコードの
  二重 +8 だった。wl_keyboard は生の evdev コードを送り、+8 するのは
  クライアント側 (Wayland Book) のため、従来の evdev+8 送信では Chrome
  がさらに +8 して A→L のようにずれていた。
  (c) Chrome レベルの全画面化: 埋め込みサーバが toplevel を最初から
  全画面状態で configure する (クライアントの set/unset_fullscreen は
  その後も尊重するため F11 での出入りが可能)。Chrome 起動引数の変更は
  不要。全画面化で Chrome の装飾が消え、サーフェスが configure サイズと
  一致するため (a) のズレも同時に解消される。ただし Chrome 側で全画面を
  解除すると装飾が復活し、タイル→サーフェス変換は surface==viewport を
  前提としているためクリックが (16, 34) ずれる (既知の制限)。
  あわせて configure に Activated 状態を含め、キーマップの memfd を
  再バインド時に先頭へ巻き戻すようにした。wl_keyboard.enter は最初の
  入力時に遅延送信する (configure 時に即送ると Chrome に無視され、以後
  キーが一切届かなくなることをプローブで確認)。
  2026-12-19 の追記 (実機でまだズレが目立つ、~14:18 JST のフィードバック)。
  原因はさらに 2 つあった。(1) `follow_chrome` (`src/app.rs`) がタイルの
  画面上の位置 (`ViewportInfo::inner_rect`) を要求してからサイズを決めて
  いたが、Wayland では winit の `inner_position()` が失敗して `inner_rect`
  が None になる (egui-winit 0.38 のソースで確認) ため、`set_size` が一度も
  送られず、サーフェスが 1280x720 の既定のままだった。修正: Wayland 経路
  では `inner_rect` を要求せず、タイルのサイズだけで `set_size` を送る
  (位置は不要。X11 経路は従来通り)。(2) 入力変換が Image の Response
  矩形を使っていたが、`ui.centered_and_justified` が Response 矩形をタイル
  全体に引き伸ばす (main_justify + cross_justify) 一方、egui 0.38 の
  `Image::ui` はテクスチャを要求した 16:9 の `size` にアスペクトフィット
  させて Response 矩形の中央に描く (`allocate_exact_size` が
  `align_size_within_rect(calc_size, response_rect)` を返す) ため、実際の
  描画矩形は Response 矩形より小さく、レターボックス分のズレが出ていた
  (960x518 タイルで描画矩形は 920.9x496.9、オフセット (19.5, 10.5))。
  修正: `web_paint_rect()` (`src/app.rs`) で描画矩形を求め、Wayland への
  入力転送はその矩形を通して変換する。`chrome_tile_rect` (set_size・X11
  配置・デバッグ状態用) は Response 矩形のまま。あわせて、500 ms
  キープアライブによる `set_size` 再送でサイズが変わっていないのに
  configure を送り直していたのをやめた (サイズ変化時のみ
  `needs_configure` を立てる)。
  診断: `TVJP_DEBUG_STATE` の `web_tile` (tile_rect /
  pixels_per_point) と `chrome.embedded_wayland` (target_size /
  configured_size / frame_size / frame_serial / socket_path /
  last_pointer) に加え、`[wl] web tile geometry` デバッグログで Response 矩形 (img_rect) と描画矩形
  (paint_rect)、avail / size / web_size を出す。`[wl] tile->surface
  set_size` / `[wl] resize target` / `[wl] configure` / `[wl] frame size
  now` / `[wl] pointer button` のログも追加。
  2026-12-19 の追加 (項目1: Wayland デバッグ情報):
  `tvjp --diagnostics` にトップレベルの `wayland` セクションを追加
  (feature、WAYLAND_DISPLAY、XDG_SESSION_TYPE、XDG_RUNTIME_DIR、
  ソケットが置かれる runtime_dir、embedded_server_would_run。
  既存フィールドは変更せず追加のみ。`--diagnostics` はサーバを
  起動しないためライブ状態は含まない)。
  ライブ状態を見る専用方法として `tvjp --wayland-status` を追加
  (静的な `wayland` セクション + デバッグ状態ファイルから読んだ
  `live`: debug_state_file、found、gui_running、embedded_wayland、
  web_tile。ファイルが無ければ reason を出す。終了コードは常に 0)。
  ハーネスには `gui-debug.sh wayland` を追加 (外側セッションの
  WAYLAND_DISPLAY / XDG_SESSION_TYPE / XDG_RUNTIME_DIR、ランタイム
  ディレクトリ内の `tvjp-wayland-*` ソケット一覧、
  `tvjp --wayland-status`、デバッグ状態ファイルの要約)。
  `status` にも Wayland 要約を出し、`dump` には
  `wayland-status.json` を追加する。Xvfb 下では Wayland セッション
  が無いため embedded_wayland は無しになるのが期待結果 (X11 経路)。
  Wayland 経路のライブ確認はネストした weston か実機デスクトップで行う。
  検証: ignored のライブ Chrome プローブテスト
  `probe_chrome_tile_size_1324x764` を追加 (`probe_run` をサイズ引数付きに
  一般化)。1324x764 の configure でもフレーム 1324x764・クリック 1:1 着地
  を確認 (PASS)。ネストした weston 上の統合アプリでプローブページを使った
  end-to-end クリック確認: ボタン中心 (200, 330) に画面クリックすると
  ページ (199, 328) に着地 (誤差 -1, -2 px)、タイル端付近 (900, 450)
  では (899, 449) に着地 (誤差 -1, -1 px)。実機デスクトップでの確認は
  未実施 (利用者の作業)。
  検証: ignored のライブ Chrome プローブテスト (probe_chrome_app_mode /
  probe_chrome_start_fullscreen、keymap_inspection。
  `cargo test --release --features wayland probe_ -- --ignored --nocapture
  --test-threads=1`)。実 Chrome を埋め込みサーバのクライアントとして
  起動し、outer==inner==1280x720・フレーム 1280x720、テキストフィールド
  への A/B/O と Shift+A の入力、ボタン中心へのクリック着地を確認
  (両プローブとも PASS)。ネストした weston 上の GUI でも TVer 日テレ系
  のクリック切替とタイルへの全画面表示を確認 (2026-12-19)。)
  入力: タイル上の egui ポインタイベントを
  wl_pointer (motion / button / axis) に、egui::Key を生の evdev
  キーコードに変換して wl_keyboard に送る。
  マウスの戻る・進むボタン (2026-12-19 の修正): egui-winit が winit
  MouseButton::Back / Forward を egui PointerButton::Extra1 /
  Extra2 に変換し、winit の Wayland バックエンドが wl_pointer の
  BTN_BACK (0x116) / BTN_FORWARD (0x115) をそれらに変換するため、
  タイル上の戻る・進むボタンのクリックは Extra1/Extra2 として届く。
  `forward_web_input_wayland` (`src/app.rs`) がこれを BTN_BACK /
  BTN_FORWARD の wl_pointer ボタンイベントとして Chrome に送る
  (左・右・中ボタンと同じ経路。`src/wayland_embed.rs` の
  `pointer_button` / `apply_input` はボタン値をそのまま
  `wl_pointer.button` に渡すため、サーバ側の変換は不要)。
  注意: BTN_FORWARD は 0x115 で、0x117 ではない (0x117 は BTN_TASK。
  linux/input-event-codes.h)。X11 方式では Chrome が別ウィンドウの
  ためボタンは X サーバ経由で直接 Chrome に届き、転送は不要。検証:
  ignored のライブ Chrome プローブテスト `probe_back_forward`
  (2 ページ遷移後に BTN_BACK で前のページに、BTN_FORWARD で次の
  ページに戻ることを確認)。
  修飾キー (Shift / Ctrl / Alt) は wl_keyboard.modifiers で送る。
  キーマップは xkbcommon で "us" レイアウトをコンパイルし、memfd
  経由で渡す。ポインタ・キーボード・出力はクライアントごとに管理する
  (Chrome はブラウザプロセスと GPU プロセスの 2 クライアントで接続
  するため、別クライアントのサーフェスにイベントを送ると
  wayland-backend が panic する)。wl_shm_pool は、バッファが残って
  いる間は破棄後もマッピングを保持する (Chrome はプールを作って
  バッファを作った直後にプールを破棄するため)。フレームコールバック
  (wl_callback.done) は commit ごとに送る (送らないと Chrome が描画
  を止める)。環境判定: `WAYLAND_DISPLAY` が設定されていれば Wayland
  方式 (DISPLAY の有無は見ない。GNOME Wayland では DISPLAY=:1
  (Xwayland) も設定されているため)。`wayland` feature は 0.6.0 から既定で有効
  (`--no-default-features` で外せる。CEF / Servo は引き続きオプトイン)。
  feature なしのビルドでは Wayland 環境でも X11 方式のまま (連動しない)。再生そのものは WebDriver の drive_player が
  行う (X11 方式と同じ)。サーバの起動失敗時は X11 方式にフォール
  バックする (警告ログを出す)。`tvjp --diagnostics` にはトップレベル
  の `wayland` セクションと `backends.embedded_wayland` がある
  (詳細は「デバッグの仕組み」の節)。
  サブサーフェスは wl_subsurface.set_position を追跡し、親フレームへ
  のブリット位置に使う (位置を無視するとポップアップ類が (0,0) に
  出る)。`TVJP_DEBUG_STATE` の `chrome` に `embedded_wayland`
  (ソケット名、接続クライアント数、toplevel のマップ有無) と
  `web_tile` (タイルテクスチャのサイズとフレームシリアル) を追加し、
  ハーネスがスクリーンショットなしでフレームの流れを確認できる。
  検証 (2026-12-19): まずスクラッチのプロトタイプで Chrome
  (example.com) が 1312x762 で約 30 fps 描画され、800x450 への
  リサイズ追従とポインタ・キーボード入力を確認。その後、統合した
  アプリでネストした weston (headless バックエンド、1280x720) 内で
  確認: TVer 日テレ系・ABEMA NEWS・NHK ONE (NHK G) がいずれも
  played=true / soundOn=true / fullscreen=true で再生され、タイル
  テクスチャ (1324x764) のフレームシリアルが進むこと (TVer 1302、
  ABEMA 1395、NHK ONE 1199)、embedded_wayland はクライアント 2
  (ブラウザ + GPU プロセス)・toplevel_mapped=true を確認。ワンセグ
  ch27 も同じ weston 内でライブ再生 (●ロック、320x180、15.0fps、
  NHK携帯G・東京)。X11 側の回帰も Xvfb :101 のハーネスで確認
  (TVer / ABEMA NEWS / NHK ONE が played=true、ワンセグ ch27 が
  ●ロック 15.0fps、スクリーンショットでも確認)。制限: 統合アプリで
  のタイル上のポインタ・キーボード入力の end-to-end 確認は未実施
  (テスト環境に入力注入の手段がないため。キーマップ送信とキーコード
  変換は単体テストで確認済み)。weston-screenshooter は headless /
  wayland バックエンドのどちらでも撮影できなかったため (前者は幅 0
  の assertion、後者は unauthorized)、Wayland 側の目視確認は実機デスクトップで
  行う必要がある。なお、タイルの
  映像はスクリーンショットではなくフレームシリアルと再生フラグで
  確認している (egui への描画は CEF と同じテクスチャ経路)。
  ピクセルパーフェクト (2026-12-19、項目2)。Embedded Wayland Server
  経由の Chrome について「ピクセルパーフェクト」を次の 4 つで定義する。
  (1) サーフェス==タイル 1:1: Chrome に configure するサイズ
  (target / configured) が、タイル矩形の物理ピクセル数
  (tile_rect × pixels_per_point) と常に一致すること。
  (2) 描画 1:1・レターボックスなし: テクスチャの描画矩形
  (paint_rect) がタイル矩形と一致し、描画サイズ (物理ピクセル) が
  テクスチャ (フレーム) サイズと一致すること。
  (3) クリック ±0px: タイル上の点がサーフェス座標
  (点 - タイル左上) × pixels_per_point にそのまま着地すること
  (アスペクトフィットによる換算なし)。
  (4) リサイズ・スケールファクタ変化でも (1)〜(3) が保たれること
  (設定→フレーム→描画の収束で回復する)。
  実装 (`src/app.rs`): Embedded Wayland 経路では 16:9 の `size` への
  収めをやめ、タイル矩形を有効領域全体とした
  (`show_web_video_wayland`)。タイル矩形は物理ピクセルで整数になるよう
  スナップする (`web_tile_rect`: 幅・高さ (ポイント) ×
  pixels_per_point を四捨五入し、ポイントに戻して有効領域の中央に置く。
  余りは片側 1 物理ピクセル未満)。`follow_chrome` はこの矩形から
  `set_size` を送るため (1) が成り立つ (スナップ済みのため round() は
  恒等)。テクスチャのアスペクト比はサーフェス==タイルのためタイルと
  等しく、`fit_to_exact_size` のアスペクトフィットが恒等写像になって
  (2) が成り立つ。入力変換は引き続き `web_paint_rect` を通すが、収束後
  は paint_rect==tile_rect のため (3) は恒等写像になる。リサイズ・
  スケール変化時はタイル矩形が変わって `set_size` が再送され、新しい
  フレームが来ると (2) が回復する (過渡期は旧フレームが数 px
  レターボックスになるが、入力は描画矩形を通すためクリックは正しい)。
  CEF 経路は従来通り 16:9 のタイルのまま (変更なし)。`[wl] web tile
  geometry` ログに `paint_is_tile` (paint_rect==tile_rect か) を追加し、
  1:1 の収束をログで確認できる。
  F11 解除時の (16, 34) ズレ (2026-12-19、項目2): 原因は Chrome の
  クライアントサイド装飾 (CSD)。全画面を解除すると Chrome が configure
  サイズの周囲に装飾 (左右 16px、上部 34px、下部 8px) を描き、
  ビューポート原点が (16, 34) ずれる。対策: 埋め込みサーバが
  zxdg_decoration_manager_v1 (xdg-decoration unstable v1) を提供し、
  toplevel の装飾を常にサーバーサイドモードに configure する
  (`src/wayland_embed.rs`: グローバル提供、get_toplevel_decoration で
  configure(ServerSide) を送る。Chrome が client_side を要求しても
  (set_mode / unset_mode) サーバーサイドを再送する。compositor の
  configure が最終決定)。サーバーサイドモードでは Chrome は装飾を
  描かないため、全画面解除後もサーフェスは configure サイズのままで
  ビューポート原点は (0, 0) のままになる。サーバは装飾自体は描かない
  (タイルには不要)。プローブ `probe_chrome_f11_toggle` で確認: F11
  解除で fullscreen true→false、outer==inner==1280x720、フレーム
  1280x720、ボタン中心へのクリックが (200, 330) に着地。F11 再入で
  fullscreen に戻り同じく確認。
  検証 (2026-12-19): ライブ Chrome プローブ 5 件 PASS
  (probe_chrome_app_mode / probe_chrome_start_fullscreen /
  probe_chrome_tile_size_1324x764 / probe_back_forward /
  probe_chrome_f11_toggle)。ピクセルパターン 1:1 (1px 赤縦線・青横線・
  マゼンタ 3x3・背景白がフレームの同一座標に現れること)、リサイズ後
  (1280x720→960x540、1324x764→1000x600 で inner==フレーム==新サイズ、
  クリック ±0px) を確認。ネストした weston (headless、1280x720) の
  統合アプリで TVer 日テレ系・ABEMA NEWS・NHK ONE がいずれも
  played=true / soundOn=true / fullscreen=true、タイル 960x470 で
  target / configured / frame がいずれも 960x470、paint_is_tile=true
  を確認。X11 回帰 (Xvfb :101): 同じ 3 サービスが played=true /
  soundOn=true / fullscreen=true、ワンセグ ch27 ライブ再生 (●ロック、
  320x180、15.0fps、スクリーンショットでも確認)。実機デスクトップで
  の最終確認は未実施 (利用者の作業)。特に実機のスケールファクタ
  (pixels_per_point が 1.0 以外) での 1:1 はプローブ環境では確認できて
  いない (プローブは ppp=1.0 のサーバ側のみ。アプリ側のスナップは
  ppp によらず成り立つ設計だが、実機での確認が必要)。
- **Servo バックエンドは実装済みだが非採用**。`src/servo.rs` に実装が
  あり、`channels.toml` の `[[web]]` の `backend = "servo"` で選べる (既定のビルドではコンパイルされない。`--features servo` で有効化)。
  プリビルドの servoshell (Servo 0.9.0、nightly) を子プロセスで起動し、
  Twitch をネイティブ HLS (.m3u8) 経由で再生できた (CEF の #4000
  エラーは出ない。フロントページとチャンネルページで確認)。しかし、
  別ウィンドウになること、音が出ないこと、速度が遅いことから採用
  しないことにした (2026-12-15)。Twitch は `selenium-chrome`
  バックエンド (実 Chrome) に戻した。Servo のコードは参考用に残す
  (`src/servo.rs`、`scripts/fetch_servoshell.sh`)。チャンネル切替では
  servoshell を再起動する (URL 変更の IPC が無いため)。Servo チャンネル
  から離れるときやアプリ終了時には servoshell を終了する。
- **Servo には MSE / EME が無い**。`typeof MediaSource` と
  `navigator.requestMediaKeySystemAccess` はどちらも undefined
  (`--enable-experimental-web-platform-features` 付きでも同じ)。
  そのため YouTube Live (MSE/DASH) と Widevine DRM サービス
  (TVer / ABEMA / NHK ONE) は Servo では再生できない。YouTube Live も
  DRM も selenium-chrome (実 Chrome) で見る。
  直接の H.264 MP4 ファイル (`<video src="....mp4">`) は再生できる。
- **servoshell の入手方法**。プリビルドの nightly をダウンロードして
  展開する (`scripts/fetch_servoshell.sh` が `~/.local/share/servo`
  に入れる。手動でも可)。tvjp は `TVJP_SERVOSHELL` (旧 `TV_VIEWER_SERVOSHELL` も読む) →
  `~/.local/bin/servoshell` →
  `~/.local/share/servo/servo/servoshell` → PATH の順で探す。
  GStreamer のコーデックが必要
  (gstreamer1.0-plugins-base/good/bad/ugly、gstreamer1.0-libav)。
  `user_agent` は servoshell の `-u` に渡すが、リテラル文字列と
  `iphone-safari` のみ有効。エンジン由来のプリセット
  (`windows-chrome` / `android-chrome`) は servoshell 自身の UA が
  分からないため無視される (警告を出す)。
- **selenium-chrome バックエンドは Google Chrome では x86_64 Linux でのみ動作する**。
  Google Chrome の Linux 版は公式には x86_64 のみで、32bit 版は廃止済み、
  ARM64 の公式ビルドはない。ARM 機等では Google Chrome の代わりに
  chromium-browser (Chromium) を使うフォールバックがある
  (Chromium には Widevine CDM がないため DRM は再生できない)。
  実行環境が x86_64 であれば Google Chrome が使える。
- **chromedriver はブラウザに合ったものを置くこと**。
  Google Chrome 用は公式のものを使う。Ubuntu 26.04
  の `/usr/bin/chromedriver` は Chromium snap を呼び出すシェルスクリプト
  で、snap のサンドボックス内からは実 Chrome が見えずセッションを作れない
  (`no chrome binary at /usr/bin/google-chrome`)。公式の Chrome for
  Testing から google-chrome と同じメジャーバージョン (159) のものを取る。
  パッチ番号は完全一致しなくてよい
  (実績: Chrome 159.0.8154.58 に対し chromedriver 159.0.8154.59 で動作)。
  tvjp は Google Chrome 用には `TVJP_CHROMEDRIVER` (旧 `TV_VIEWER_CHROMEDRIVER` も読む) →
  `~/.local/bin/chromedriver` → `<実行ファイルのディレクトリ>/../lib/tvjp/chromedriver`
  → `/usr/lib/tvjp/chromedriver` → PATH の順で探し、snap のスタブは PATH
  上にあっても使わない (同梱パスにスタブ状のファイルがあっても使わない)。
  候補はブラウザのメジャーバージョンと照合し、合わないものは使わない
  (起動時に各候補へ `--version` を実行して確認する。`TVJP_CHROMEDRIVER`
  で明示されたものも照合の対象で、合わなければ後続の候補へ進む)。
  どの候補も合わない場合は、Chrome for Testing から合うバージョンを
  `~/.cache/selenium/chromedriver/linux64/<バージョン>/chromedriver`
  (Selenium Manager と同じ配置) にダウンロードして使う。同じバージョンが
  既にキャッシュにあればダウンロードせずに再利用し、ダウンロードした
  バイナリは `--version` で照合してから使う。ダウンロードに失敗した
  場合は警告ログを出して、合わなくても最初の候補を最後の手段として使う
  (その場合はセッション作成時に chromedriver 自身のバージョンエラーが
  出る)。ブラウザのバージョンが取れない場合は照合せず最初の候補を
  そのまま使う (従来の動作)。`--diagnostics` は純粋な探索結果だけを
  出し、ダウンロードはしない。
  Chromium 用には snap のスタブ
  (`/usr/bin/chromedriver`、snap の chromedriver を呼ぶ) が正しい
  ドライバなので、こちらを優先して使う。snap の chromedriver
  (`/snap/bin/chromium.chromedriver`、Chromium snap 159.0.8154.58) は
  Google Chrome 用には使えない。メジャーバージョンは Chrome
  (159.0.8154.107) と一致するが、snap のサンドボックス内からは実 Chrome
  が見えず、セッション作成が `no chrome binary at
  /opt/google/chrome/chrome` で失敗する (2026-12-19 に実測)。
  Chromium snap 自体との組み合わせは、素の curl 経由の headless テスト
  では `Chrome instance exited` で起動しなかった (直接
  `chromium --headless --dump-dom` は動作するためテスト方法の問題の
  可能性が高く、原因は未特定)。アプリはプロファイルを
  `~/snap/chromium/common/tvjp-chrome` に置くため従来通り動作する
  (2026-12-18 に確認済み)。deb の Depends は
  `google-chrome-stable | chromium-browser` (どちらか一方) のため、
  Google Chrome を使う場合に chromium-browser を追加で入れる必要はない。
  deb パッケージと `make install` は chromedriver を同梱しない
  (2026-12-19 の方針変更。ブラウザのバージョンは環境で変わるため、
  同梱したドライバがユーザーの Chrome と合わないことがある)。
  インストール済みの Chrome に合うドライバは、初回利用時に Chrome for
  Testing から自動ダウンロードする（`~/.cache/selenium/...`。ネットワーク
  接続が必要）。ユーザーごとに自分のキャッシュへダウンロードされるため、
  別ユーザーでも Web チャンネルとチャンネル更新が使える。
  検索順の同梱パス (`<実行ファイルのディレクトリ>/../lib/tvjp/chromedriver`
  と `/usr/lib/tvjp/chromedriver`) は残す。旧 deb (0.2.0-2/0.2.0-3) を
  入れた環境に残っているドライバが合えばそのまま使え、合わなければ
  バージョン照合で使われずダウンロードフォールバックに進むため、
  残しておいても害がない。
  Chrome が apt で新しいメジャーに上がった場合も、ダウンロード
  フォールバックが合うドライバを自動で取ってくるため、deb の作り直しや
  手動での配置は不要である (ユーザー側の `~/.local/bin/chromedriver`
  が合えばそれが最優先で使われる)。
  なお thirtyfour 0.38 には WebDriver マネージャ (`WebDriver::managed` /
  `WebDriverManager`、`manager` feature、既定で有効) があり、対応する
  chromedriver の自動ダウンロード・起動・終了管理ができる。ただし tvjp
  では使っていない。理由は (a) ダウンロードだけを行う公開 API がなく
  `launch()` はダウンロード・起動・セッションを一体で行うため、tvjp
  のプロセスグループ単位の起動・終了管理 (孤児 chromedriver/Chrome の
  始末) と両立しない、(b) キャッシュ配置が Selenium Manager ではなく
  `~/.cache/thirtyfour/drivers/...` である、の 2 点。tvjp の
  ダウンロードは ureq + zip クレートで自前実装している (zip の
  ダウンロード時は ureq の既定のボディ上限 10MB を 64MB に上げる。
  chromedriver の zip は約 15MB)。
  (入手例: `curl -sL -o /tmp/cd.zip
  https://storage.googleapis.com/chrome-for-testing-public/159.0.8154.59/linux64/chromedriver-linux64.zip
  && unzip -o -q /tmp/cd.zip -d /tmp && cp /tmp/chromedriver-linux64/chromedriver ~/.local/bin/`)
- **ブラウザ本体の探索順は `TVJP_CHROME` (旧 `TV_VIEWER_CHROME` も読む) → `/opt/google/chrome/chrome` → `chromium-browser` (PATH) → `/snap/bin/chromium`**。
  実 Chrome は google-chrome-stable パッケージのもので、場所は
  `dpkg -L google-chrome-stable` で確認できる
  (パッケージの実ファイルはすべて `/opt/google/chrome/` 配下。
  `/usr/bin/google-chrome` は /etc/alternatives 経由のシンボリックリンク)。
  Google Chrome が見つからない場合は chromium-browser (Chromium) を
  フォールバックとして使う。Chromium には Widevine CDM がないため
  DRM コンテンツ (TVer / ABEMA / NHK ONE) は再生できない
  (ステータス行にその旨を表示する)。Chromium のプロファイルは
  `~/snap/chromium/common/tvjp-chrome` (snap からは実 `~/.cache`
  に書けないため。`~/.cache/tvjp/chrome` を指定するとセッション
  作成が HTTP 500 で失敗する。2026-12-18 に確認)。
- **DRM (Widevine) は CEF では使えないが、実 Chrome では再生できる**。
  CEF 158 は `widevine-cdm-path` スイッチを処理せず (文字列が
  libcef.so に無い)、cef-rs に CDM 登録 API も無い。プロファイル下に
  CDM コンポーネントを手で置いても、起動時にコンポーネントアップデータ
  が削除する。実 Chrome では同じ CDM ファイルで EME が解決することを
  確認済みなので、問題は CEF 側の登録経路の欠如。TVer / ABEMA /
  NHK ONE の DRM 保護ストリームは CEF では再生できないため、この3
  サービスは selenium-chrome バックエンド (実 Chrome) で見る
  (`requestMediaKeySystemAccess('com.widevine.alpha')` は CEF では
  NotSupportedError)。
- **この CEF ビルドには H.264/AAC が無い** (プロプライエタリコーデック
  なし。`canPlayType` で H.264 は空、MSE H.264 は false。VP9/VP8/AV1 は
  可)。YouTube は VP9/AV1 で再生できるが、H.264 限定の配信
  (Twitch など) は再生できない (Twitch はエラー #4000)。
  H.264 付き CEF を自分でビルドすれば直る見込みだが未実施。
  Twitch は selenium-chrome バックエンド (実 Chrome) で見る。Servo バックエンドは実装済みだが非採用 (上記)。
- ログインが必要な機能 (コメント投稿など) は、ブラウザの中でそのまま
  ログインする。Cookie は CEF では `~/.cache/tvjp/cef`、実 Chrome
  では `~/.cache/tvjp/chrome` に保存される。
- ワンセグに切り替えると Web ページは `about:blank` に戻り、Web の音声は止まる。
  Web チャンネル (実 Chrome) から離れると、Chrome のウィンドウは閉じる。

## サイト運営者の皆様へのお願い (Chromium / Chrome on Linux 対応について)

tvjp は、Chromium (CEF) と実 Google Chrome (Selenium 経由)
を使って正規の Web サイトを視聴するためのアプリです。視聴自体は正規
の配信をそのまま見るもので、ダウンロードや録画、広告の除去などは行い
ません。

それにもかかわらず、Linux 上の Chromium や Chrome では「このブラウザ
では再生できません」と表示されたり、再生が始まらなかったりするサイト
があります。このため tvjp には、サイトごとに User-Agent を変える
苦肉の策 (`channels.toml` の `user_agent`) を入れていますが、これは
Chromium (CEF) だけでなく実 Chrome (Selenium 経由) でも行われており、
DRM やコーデックの問題を解決するものではなく、モバイルの UA ではサイト
がモバイル版レイアウトを返すなど副作用もあります。何より、視聴者が自分
の環境を偽らなければ見られない状態は、運営者の皆様にとっても本意では
ないはずです。

つきましては、Linux 上の Chromium / Chrome からの正規の視聴に対応して
いただけますよう、お願い申し上げます。対応していただければ、この偽装の
仕組みは不要になります。

なお、このプロジェクトは、著作権法第20条第2項第3号の規定について、
次のように理解しています (法的助言ではありません)。

> 著作権法第20条第1項は、「著作者は、その著作物及びその題号の同一性を
> 保持する権利を有し、その意に反してこれらの変更、切除その他の改変を
> 受けないものとする」と定めています。
>
> 一方、同条第2項は、「前項の規定は、次の各号のいずれかに該当する改変
> については、適用しない」とし、第3号は次の改変を挙げています。
>
> 「特定の電子計算機においては実行し得ないプログラムの著作物を当該
> 電子計算機において実行し得るようにするため、又はプログラムの著作物
> を電子計算機においてより効果的に実行し得るようにするために必要な改変」
>
> (出典: 著作権法第20条第1項・第2項第3号。条文は e-Gov 法令検索で確認)

すなわち、特定の電子計算機 (ここでは Linux 機) でプログラムを実行
できるようにするための改変は、同一性保持権の及ばないものとして法律が
明示している、とこのプロジェクトは理解しています。この理解が正しいか
どうかは、最終的には権利者・運営者の皆様のご判断に委ねられます。本節の
記載は法的助言ではなく、このプロジェクトの立場の表明です。

## 構成

- `src/receiver.rs` — `Receiver` トレイト。`Rx1segReceiver` は
  gr-isdbt-jp の C++ スタンドアロン `rx1seg` を子プロセスで起動し、
  TS を FIFO 経由で渡す。TMCC ロックは子プロセスの stdout の
  `RX1SEG LOCKED` / `RX1SEG UNLOCKED` 行で検出する。
  `FileReceiver` はファイル再生用。
- `player/` (tv-player 0.1.0、cdylib `libtv_player.so`) — FFmpeg (ffmpeg-next) で TS を分離・復号。映像 H.264 → RGB24、音声 AAC → f32 ステレオ 48kHz。arib クレートで SDT からサービス名を取得し、TS バイトを tee して arib パーサにも流す。C ABI (`tv_player_start` / `tv_player_stop` / `tv_player_stats` / `tv_save_png`、ABI バージョン 1) でメインバイナリとやり取りする。
- `src/player_lib.rs` — `libloading` (dlopen) で `libtv_player.so` を読み込む。読み込みに失敗した場合はワンセグを無効化し、その旨を表示する。
- `src/player.rs` — 再生の型 (`StreamInfo` / `VideoFrame` / `AudioChunk` / `PlayerEvent` / `VideoScheduler`) と、`.so` への薄いラッパー (`Player`)。FFmpeg を直接リンクしない。
- `src/app.rs` — eframe UI: チャンネル一覧、映像、番組情報、ロック状態、再生/停止、音声モード、Web チャンネル。
- `src/web.rs` — CEF (Chromium Embedded Framework) の Web ブラウザ。
  オフスクリーン描画で BGRA フレームを受け取り、音声は PCM で cpal へ。
  入力転送 (マウス/キーボード)、Widevine CDM の読み込み、サイトごとの
  User-Agent 偽装 (リクエスト単位のヘッダ上書き) もここで行う。
- `src/chrome.rs` — 実 Google Chrome (Selenium/chromedriver) の
  バックエンド。chromedriver を子プロセスで起動し、thirtyfour クレートで
  駆動する。専用スレッドが tokio ランタイムと WebDriver セッションを持ち、
  GUI とは mpsc チャンネルでやり取りする (ナビゲーションは非同期、JS
  実行は応答付き)。全 Web チャンネル用。
- `src/audio.rs` — cpal 音声出力 (失敗時は映像のみで続行)。音声モード
  (主音声/副音声/ステレオ) のチャンネル振り分けもここで行う。
- `scripts/rx1seg_live.py` — 旧ライブ用フローグラフ (Python)。現在は既定の
  受信経路としては使われず、リポジトリに残してあるだけ。現行の受信は
  `rx1seg` (gr-isdbt-jp) による。

## A/V 同期

音声をマスタークロックとする PTS スケジューリングで映像と音声を合わせる。

- 音声マスタークロック: cpal のコールバックが実際に消費したサンプル数から
  音声クロックを作る (cpal 0.18.2 に公開のストリーム時刻 API はない)。
  無音 (アンダーラン) はクロックを進めない。
- 映像は PTS でスケジューリング: 音声クロックがフレームの PTS に達したら
  表示する。150ms 以上遅れたフレームは破棄し、早いフレームは待つ。
- 開始時: クロックの原点は最初の音声 PTS のまま。最初の映像フレーム到着時に
  キュー内の映像より前の音声を破棄してカウントし、クロックを早送りする。
  開始・切替時はクロックをリセットする。
- 音声クロックが止まった場合のフォールバック: 1 秒以上クロックが進まない
  ことを検出して壁時計ペースに切り替える。音声クロックが再開すれば
  そちらに戻る。これがないと、音声が出ない環境で映像が完全に止まってしまう。
- 固定オフセットの微調整: `--audio-delay-ms N` (または `channels.toml` の
  `audio_delay_ms`) で調整できる。既定は 0。正の値で映像を遅らせる。
- ファイル再生も PTS スケジューリングで実時間ペースになる。

## 既知の制限

- EPG の番組タイトルはまだ表示されない (サービス名は表示される)。
  EIT の running event が取れていない。
- チャンネル切替・起動直後は映像まで 10〜25 秒かかる。
- ffmpeg のストリーム判定はライブ入力では probesize/analyzeduration を
  小さくしている (既定の 5MB だとワンセグの速度では約 96 秒かかるため)。
- プローブがフレームレートも取り逃すと、状態行が `320x180 0.0fps` と
  表示されることがある (映像自体は 15fps で出る。表示のみの問題)。
  fps は開いた時点の `avg_frame_rate` を使っているため。直すなら
  復号フレームのタイムスタンプから実測する。
- Xvfb など描画が遅い環境では描画速度が律速になることがある
  (フレームは破棄されず、表示が遅れるだけ)。

## Wayland マルチディスプレイでの表示 (問題3の調査、2026-12-19)

- マルチディスプレイで透明になるという報告は推測 (「かもしれない？ (別の条件かも)」)。原因の特定が目的で、修正は必須ではない。結論: **原因は特定できず、再現もしなかった。コード上に透明になる設定はなく、ネストした Wayland コンポジタでの 2 出力テストでもウィンドウは両出力で不透明だった。コードの修正はなし。**
- 前提の確認: 実機のセッション (Wayland GNOME) のディスプレイは 2026-12-19 時点で **1 台のみ** (単一ディスプレイ、1920x1080@60、scale 1.0。org.gnome.Mutter.DisplayConfig.GetCurrentState で確認)。マルチディスプレイの条件自体が現在の実機には存在しない。別のマシンで見たのか、推測かは未確認。
- コード調査 (eframe 0.38.0 / egui 0.38.0 / winit 0.30.13):
  - src/main.rs の NativeOptions は ViewportBuilder::default().with_inner_size([960.0, 640.0]).with_title(...) のみで、with_transparent を指定していない (既定は不透明)。clear_color のオーバーライドも、set_visuals による半透明テーマも、副ビューポート (show_viewport) もない。CentralPanel がウィンドウ全体を不透明色で塗る。
  - eframe の App::clear_color の既定値は Color32::from_rgba_unmultiplied(12, 12, 12, 180) (alpha 180) だが、これは transparent(true) のときだけ意味がある。transparent が false の場合、egui-wgpu の Painter はサーフェスの alpha モードに CompositeAlphaMode::Auto (実質 Opaque) を選ぶため、クリア色の alpha はコンポジタに無視される。将来 transparent(true) を付ける場合はこの既定値がそのまま透けるので、そのときは clear_color を不透明にオーバーライドすること。
  - 既知の上流の問題として、eframe 0.38.0 / winit 0.30.13 には Wayland でルートウィンドウが隠れている (occluded) と子ビューポートが空のまま残る問題がある (emilk/egui #9296) が、tvjp は副ビューポートを使わないため無関係。マルチディスプレイでウィンドウが透明になるという既知の問題は見つからなかった。
- 検証 (weston 14.0.2、X11 バックエンド、Xvfb :100 2560x900、2 出力: X11-1 1280x800 scale 1、X11-2 1024x768 scale 2、背景を純緑 0x00ff00 にして透過を目視可能にした):
  - 出力 2 (scale 2) で起動: ウィンドウは 1920 物理 px 幅で不透明に描画。ウィンドウ矩形内の緑ピクセルは ●ロック表示 (egui の Color32::GREEN = (0,255,0)) のみ。
  - 出力 1 (scale 1) で起動: ウィンドウは 962 px 幅 (960 + 枠) で不透明に描画。同様に緑は ● のみ。
  - 出力 2 → 出力 1 へのドラッグ移動後も不透明 (ウィンドウ下の影の部分に背景緑が暗くなって見えるのはコンポジタの影で、ウィンドウの透過ではない)。
  - 制限: weston の X11 バックエンドでは 2 つの出力ウィンドウが (0,0) で重なり、ドラッグ中のポインタが出力境界 (x=1279) で止まるため、出力 1 → 出力 2 へのライブ移動のスクリーンショット確認はできていない (逆方向は確認済み)。Mutter 実機でのマルチディスプレイ確認も未実施 (実機が単一ディスプレイのため)。
- 残る疑問点: 透明に見えたのはどの環境か (実機は単一ディスプレイのため、別のマシンか、Chrome ウィンドウ側か、あるいはウィンドウが描画されない瞬間を「透明」と見たか)。再現条件が分かれば改めて調査する。

## gr-isdbt 統合 (2026-12-15 に C++ スタンドアロンへ切り替え済み)

受信は gr-isdbt-jp (日本のテレビ向け派生版) の C++ スタンドアロン
`rx1seg` を子プロセスで起動する形になった (Python フローグラフからの
切り替え)。`rx1seg` は gr-isdbt-jp 1.1 の .deb で `/usr/bin/rx1seg`
に入る。残る選択肢:

- Rust が rtlsdr-nusb 等でドングルを直接開き、IQ をフローグラフの
  file source にパイプする (受信制御を Rust 側に寄せる)。
- 長期的には ISDB-T 復調そのものを Rust で実装する (現状、使える
  Rust クレートは存在しない)。

## デバッグの仕組み (Xvfb ハーネスと診断機能)

GUI のデバッグは、リポジトリ内の外部ハーネス `scripts/gui-debug.sh`
(Xvfb + xfwm4 + maim + xdotool) と、本体の小さな診断機能
(`tvjp --diagnostics` と `TVJP_DEBUG_STATE` のライブ状態ファイル)
のハイブリッドで行う。Xvfb の起動・スクリーンショット・クリックは
アプリ本体にはできない (外部にしか置けない) ためハーネス側に置き、
本体には内部状態の報告だけを持たせる。デバッグ用コードはフラグ・
環境変数で明示的に有効化したときだけ動き、通常実行時の挙動は変えない。

### ハーネス scripts/gui-debug.sh

bash 製。状態は `/tmp/tvjp-gui-debug/` に置く (state ファイル、
shots/、logs/、dumps/)。コマンド:

- `start [--display :98]`: 空きディスプレイで Xvfb + xfwm4 を起動し、
  DISPLAY と各 PID を state ファイルに書く。既に起動している場合は
  再利用する (同じディスプレイで二重起動しない)。
- `run [tvjp の引数...]`: 正しい環境変数 (DISPLAY、
  `TVJP_CHROMEDRIVER=$HOME/.local/bin/chromedriver`、`RUST_LOG=info`、
  `TVJP_DEBUG_STATE=1`) で tvjp をデタッチ起動 (setsid + nohup、
  出力は logs/ へ)。ウィンドウが出るまで最大 30 秒待ち、出たら
  `calibrate` (オフセット測定) を行う。
- `shot <名前>`: maim でフルスクリーン撮影し shots/<名前>.png に保存。
- `click <x> <y> [--root|--window]`: `--root` (既定) はスクリーン
  ショット座標そのまま (ルート座標)。`--window` はクライアント領域
  相対座標で、測定したフレームオフセットを自動で加算する。
- `status`: プロセス一覧 (state の PID + `pgrep -x` の件数)、/tmp 使用率、
  測定したオフセット値、デバッグ状態ファイルの要約、Wayland 要約
  (`chrome.embedded_wayland` + `web_tile` のフレームシリアル)、tvjp ログの末尾。
- `wayland`: Wayland セッションと内蔵サーバの状態表示 (外側の
  WAYLAND_DISPLAY / XDG_SESSION_TYPE / XDG_RUNTIME_DIR、ランタイム
  ディレクトリ内の `tvjp-wayland-*` ソケット一覧、
  `tvjp --wayland-status` の出力、デバッグ状態ファイルの要約)。
  Xvfb 下では Wayland セッションが無く embedded_wayland は無しになる
  (期待結果。X11 経路の確認)。Wayland 経路のライブ確認はネストした
  weston か実機デスクトップで行う。
- `stop`: state ファイルの PID 指定でのみ終了する (`pkill -f` は絶対に
  使わない。パターンが自分の SSH コマンド行にマッチしてセッションを
  殺すため)。tvjp は SIGTERM で正常終了させ (Drop が Chrome を殺す)、
  Xvfb / xfwm4 も自分の起動したものだけを終了する。残存プロセスは
  一覧するだけで殺さない。
- `calibrate [--verify]`: フレームオフセットの測定 (下記)。`--verify`
  はスポーツジャンルのラジオボタンをクリックし、デバッグ状態ファイルの
  `genre_filter` がスポーツになることを確認してから総合に戻す。
- `dump [名前]`: スクリーンショット + tvjp ログ末尾 + プロセス一覧 +
  /tmp 使用率 + `tvjp --diagnostics` 出力 + `tvjp --wayland-status`
  出力 + デバッグ状態ファイルを
  タイムスタンプ付きディレクトリ (dumps/<日時>[-名前]/) にまとめる。
  失敗時の自動収集用。

### 座標モデルとフレームオフセットの動的測定 (2026-12-19 調査)

Xvfb 下で「クリックが約 22px 下にずれる」とされていた件の調査結果
(2026-12-19、Xvfb :98/:99、xfwm4、ウィンドウ 960x640):

- `xdotool mousemove` / `click` の座標はルート座標そのもの
  (`getmouselocation` で確認済み)。maim のフルスクリーン撮影も
  ルート座標。maim が描くカーソルの先端も真のポインタ位置と一致する
  (先端のずれは 1〜4px)。つまりルート座標のクリックにオフセットは
  不要で、約 22px のずれは描画の問題ではない。
- 原因は `xdotool getwindowgeometry` の位置が、真の位置にフレーム
  分 (左ボーダー + タイトルバー) を加えた値になること (二重計算)。
  測定値: クライアント真位置 (5,29) に対し xdotool は (10,58) を返す。
  ウィンドウを移動しても差は常にフレーム分 (5,29) のまま。
  ウィンドウ位置を xdotool の値から計算してクリックすると、その分
  だけ下 (と右) にずれる。これが約 22px (タイトルバー高さの目測) の
  正体。
- 対処は動的測定のみで、値はハードコードしない。`calibrate` は
  `_NET_FRAME_EXTENTS` (xprop、左・右・上・下 = 5, 5, 29, 5) を
  主手段とし、取得できない場合は xdotool 位置 − xwininfo 位置の差
  (二重計算の差分がそのままフレーム分になる) をフォールバックとし、
  それも駄目なら 0,0 とする。測定値は state ファイルに保存し、ログに
  出す。環境変数 `TVJP_GUI_OFFSET="X,Y"` (または `TVJP_GUI_Y_OFFSET`)
  が設定されている場合は測定値より優先する。
- 注意: ウィンドウ出現直後は WM が `_NET_FRAME_EXTENTS` をまだ設定
  していないことがある (xprop は `<atom>:  not found.` を返す)。
  測定は最大 5 秒リトライし、数値 4 つでなければ未測定として扱う。
  取得した CLIENT_X/Y (xwininfo の絶対位置) も同様にリトライする。
  また `click --window` は `CLIENT_X/Y + 指定座標` をルート座標に
  変換する。ウィンドウ相対とルート座標を混同しないこと。

### tvjp --diagnostics

`tvjp --diagnostics` は、解決された環境を JSON で標準出力に出して
終了する。GUI もチューナーも触らず、何も書き込まない。出力例:

```json
{
  "tool": "tvjp",
  "build": {"version": "0.6.0", "git_commit": "ceaeb1a",
            "features": {"cef": false, "servo": false}},
  "paths": {
    "chrome": "/opt/google/chrome/chrome",
    "chrome_kind": "chrome", "chrome_version": "159.0.8154.107",
    "chromedriver": "/home/<user>/.local/bin/chromedriver",
    "player_lib": "/home/<user>/.local/lib/tvjp/libtv_player.so",
    "player_lib_error": null,
    "chrome_profile": "/home/<user>/.cache/tv-viewer/chrome",
    "rx1seg": "/usr/bin/rx1seg",
    "channels_toml": "/home/<user>/.local/bin/channels.toml",
    "cache_dir": "/home/<user>/.cache/tvjp", "debug_state": null
  },
  "backends": {"selenium_chrome": true, "ffmpeg_player_lib": true,
               "rx1seg": true, "cef": false, "servo": false,
               "wayland": true, "embedded_wayland": false},
  "wayland": {"feature": true, "wayland_display": null,
              "xdg_session_type": null, "xdg_runtime_dir": "/run/user/1000",
              "runtime_dir": "/run/user/1000",
              "embedded_server_would_run": false,
              "note": "diagnostics never starts the embedded server; live state: tvjp --wayland-status (GUI with TVJP_DEBUG_STATE=1)"},
  "channels": {"found": true, "total_1seg": 9, "total_web": 143,
               "by_genre_1seg": {"総合": 9}, "by_genre_web": {"スポーツ": 14},
               "settings": {"hwaccel": "none", "audio_mode": "stereo",
                            "audio_delay_ms": null,
                            "freq_correction_ppm": -75.0,
                            "guard_interval": 0.125}},
  "environment": {"display": ":98", "tvjp_chrome_set": false,
                  "tvjp_chromedriver_set": false,
                  "tvjp_player_lib_set": false, "isdbt_rx1seg_set": false}
}
```

`git_commit` は build.rs がビルド時に `git rev-parse --short HEAD`
で埋め込む (git がない環境では "unknown")。`chrome_profile` は
旧 tv-viewer パスへのフォールバックを含む実際の解決結果。
`--channels <パス>` で channels.toml の場所を指定できる (存在しない
パスは無視され、通常の探索順にフォールバックする)。
`wayland` セクションは 2026-12-19 の追加 (項目1)。`feature` は
`wayland` feature のコンパイル有無、`wayland_display` /
`xdg_session_type` / `xdg_runtime_dir` はそのままの環境変数
(未設定は null)、`runtime_dir` は内蔵サーバのソケットが置かれる
ディレクトリ (`EmbeddedServer::runtime_dir()`。feature なしでは
null)、`embedded_server_would_run` は `WAYLAND_DISPLAY` の有無と
feature から決まる起動判定 (`chrome::use_embedded_wayland()`)。
`--diagnostics` はサーバを起動しないため、ライブ状態は含まない
(ライブ状態は下の `--wayland-status`)。`backends` の
`embedded_wayland` (同じ起動判定) と `build.features.wayland` は
従来通り。実装は `src/diagnostics.rs`。テストは同ファイル内
(`report_has_required_keys` ほか、`wayland_section_is_present_and_additive`)。

### tvjp --wayland-status

`tvjp --wayland-status` は、静的な `wayland` セクション (上記と
同じ) に、実行中の GUI のデバッグ状態ファイルから読んだライブ状態
(`live`) を付けた JSON を標準出力に出して終了する。GUI もサーバも
起動せず、何も書き込まない。終了コードは常に 0 で、ライブ状態の
有無は JSON で分かる。出力例 (GUI が動いていない場合):

```json
{
  "tool": "tvjp",
  "wayland": {"feature": true, "wayland_display": null,
              "xdg_session_type": null,
              "xdg_runtime_dir": "/run/user/1000",
              "runtime_dir": "/run/user/1000",
              "embedded_server_would_run": false,
              "note": "diagnostics never starts the embedded server; live state: tvjp --wayland-status (GUI with TVJP_DEBUG_STATE=1)"},
  "live": {"debug_state_file": "/home/<user>/.cache/tvjp/debug-state.json",
           "found": false, "gui_running": false,
           "embedded_wayland": null, "web_tile": null,
           "reason": "no debug-state file; run the GUI with TVJP_DEBUG_STATE=1"}
}
```

`live` の読み方: `debug_state_file` は読んだファイル
(`TVJP_DEBUG_STATE` がパス指定ならそれ、未設定なら既定パス。
GUI 側の環境変数を見るのではなく、このコマンドの環境で決まる)。
`found` はファイルの有無、`gui_running` はファイル内の `pid` が
生きているか (`/proc/<pid>` の有無。ファイルが残ったまま GUI が
死んだ stale な場合に false になる)。`embedded_wayland` は
ファイルの `chrome.embedded_wayland` そのもの (ソケット名・
ソケットパス・クライアント数・toplevel マップ有無・各サイズ・
フレームシリアル・最終ポインタ)、`web_tile` はタイルのサイズと
フレームシリアル (フレームが流れているかの確認用)。
`embedded_wayland` が無い場合は `reason` が付く (X11 セッションか
feature なしでサーバが無い場合)。実装は `src/diagnostics.rs`
(`wayland_status_json` / `run_wayland_status`)。テストは同ファイル内
(`wayland_status_reports_missing_state_file`、
`wayland_status_reads_embedded_server_from_state_file`)。

### ライブ状態ファイル TVJP_DEBUG_STATE

`TVJP_DEBUG_STATE` を設定すると、GUI が現在の状態を JSON ファイルに
約 2 秒ごとに書き出す (logic() の末尾から呼ぶ。未設定時は従来通り
何も書き出さない)。値はパス、または "1"/"true" で既定
(`~/.cache/tvjp/debug-state.json`)。空・"0"・"false" は無効。
書き込みは一時ファイル + リネームで原子的に行い、失敗しても通常動作
には影響しない (debug ログ 1 行で次の周期に再試行する)。

含まれるもの: タイムスタンプ、PID、uptime、バージョン、git_commit、
playing、status、genre_filter、audio_mode、hwaccel、選択中の 1seg /
Web チャンネル (id・name)、locked (受信ロック)、video (幅・高さ・
ストリーム fps・デコーダ)、service (id・name・番組タイトル)、frames
(表示・破棄)、fps (表示フレーム数から実測)、audio (レート・
チャンネル数)、chrome (active・running・current_url・last_error・
window、Wayland 時は `embedded_wayland`: ソケット名・ソケットパス・
接続クライアント数・toplevel マップ有無・target / configured /
frame サイズ・フレームシリアル・最終ポインタ)、backends (cef・chrome・servo・player_lib・rx1seg)、
config_path。ハーネスはこのファイルを `status` / `calibrate --verify`
/ `wayland` で読み、スクリーンショットなしで状態を確認する。

## ライセンス

- Rust ソース (`src/*.rs`)、テスト用スクリプト
  (`scripts/strip_sps_pps.py`)、設定ファイル (`channels.toml`)、
  この README は Muse (零式、Meta の AI エージェント) が生成し、
  **CC0 1.0 Universal** の下でパブリックドメインに帰属させたもの。
  全文は `CC0-1.0.txt` を参照。「零式」は、ユーザーがこの Muse エージェントに
  付けた名前である。
- `scripts/rx1seg_live.py` は gr-isdbt の
  `examples/rx_1seg_demo.grc` をもとにしたもので、
  **GNU General Public License v3 以降 (GPL-3.0-or-later)**
  の下で配布する。全文は `GPL-3.0.txt` を参照。
  実行時の受信には gr-isdbt-jp の `rx1seg` (同じく GPL-3.0-or-later、
  別プロセスとして起動) を使う。詳細は `NOTICE.md` を参照。
- 依存クレート (`Cargo.toml` 参照) は各クレート独自のライセンスに従う。
  `cef` クレートは Apache-2.0/MIT、CEF ランタイム自体は BSD ライセンス。
  Chrome の Widevine CDM はプロプライエタリで、ローカルの Chrome
  インストールから読み込むだけ (再配布しない)。

詳細は `NOTICE.md` を参照。配布時の注意点 (GPL が付くのは
`scripts/rx1seg_live.py` のみで、Rust コードは CC0 のままである
理由など) もそちらに書いてある。

開発の経緯は `CHANGELOG.md` を参照。
