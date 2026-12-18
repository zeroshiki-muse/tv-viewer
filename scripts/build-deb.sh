#!/bin/bash
# build-deb.sh — tvjp / tvjp-debug のバイナリdebを組み立てる
#
#   ./scripts/build-deb.sh [--out DIR] [--skip-build]
#
# --out DIR: debの出力先（既定: <repo>/deb）。debファイルはgit管理外。
# --skip-build: cargo buildを省略し、既存の target/release 成果物を使う。
#
# 設計（SPEC.md「debパッケージ」節も参照）:
# - シンプルなバイナリdeb（PPA向けのソースパッケージではない）。
#   Rustの依存関係（thirtyfour、eframe、tokioなど）はビルド時に
#   cargoが解決してバイナリに組み込むため、deb化では個別の
#   パッケージ化は不要。
# - CEFは既定で無効のため、CEFランタイムもWidevineCdmも含めない。
# - バイナリは RUSTFLAGS="--remap-path-prefix=$HOME=/build" で
#   ビルドし、埋め込まれるパスから個人パス（/home/muse/...）を
#   除く。依存クレートのパニック位置文字列が cargo registry の
#   絶対パスを含むため（通常ビルドで1000件超）。
# - dpkg-deb --root-owner-group で組み立て、root以外でビルドしても
#   ファイルの所有者がroot:rootになるようにする。
# - /usr/share/tvjp/channels.toml はconffileにしない（読み取り専用
#   の既定のため、アップグレードで素直に置き換わる）。ユーザーの
#   コピー（~/tvjp/channels.toml）はパッケージ管理外。
set -euo pipefail

REPO="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$REPO/deb"
SKIP_BUILD=0

while [ $# -gt 0 ]; do
    case "$1" in
        --out)
            OUT="$2"; shift 2 ;;
        --out=*)
            OUT="${1#--out=}"; shift ;;
        --skip-build)
            SKIP_BUILD=1; shift ;;
        *)
            echo "usage: $0 [--out DIR] [--skip-build]" >&2; exit 2 ;;
    esac
done

# cargoは非対話シェルではPATHにない（~/.cargo/bin）。
export PATH="$HOME/.cargo/bin:$PATH"

VERSION="$(grep -m1 '^version' "$REPO/Cargo.toml" | sed -E 's/.*"([^"]+)".*/\1/')"
[ -n "$VERSION" ] || { echo "error: cannot read version from Cargo.toml" >&2; exit 1; }
DEB_VERSION="$VERSION-2"
MAINTAINER="zeroshiki-muse <368982255+zeroshiki-muse@users.noreply.github.com>"
HOMEPAGE="https://github.com/zeroshiki-muse/tvjp"

echo "== tvjp $DEB_VERSION =="

if [ "$SKIP_BUILD" -eq 0 ]; then
    echo "-- cargo build --workspace --release (remapped paths)"
    # CEF is opt-in and not packaged: refuse a CEF build here.
    if [ -n "${FEATURES:-}" ] && echo "$FEATURES" | grep -qw cef; then
        echo "error: FEATURES includes cef; the .deb is CEF-free" >&2
        exit 1
    fi
    # Remap build paths out of the binaries: RUSTFLAGS covers rustc,
    # CFLAGS/CXXFLAGS cover the C compiler (aws-lc-sys embeds C source
    # paths via __FILE__; RUSTFLAGS alone leaves ~100 /home/muse hits).
    export CFLAGS="-ffile-prefix-map=$HOME=/build -fdebug-prefix-map=$HOME=/build -fmacro-prefix-map=$HOME=/build"
    export CXXFLAGS="$CFLAGS"
    (cd "$REPO" && RUSTFLAGS="--remap-path-prefix=$HOME=/build" \
        cargo build --workspace --release)
fi

BIN="$REPO/target/release/tvjp"
LIB="$REPO/target/release/libtv_player.so"
[ -x "$BIN" ] || { echo "error: $BIN not found (run without --skip-build)" >&2; exit 1; }
[ -f "$LIB" ] || { echo "error: $LIB not found (cargo build --workspace is required)" >&2; exit 1; }
# chromedriver shipped as /usr/lib/tvjp/chromedriver: without it, only
# the user who installed a driver in ~/.local/bin can use web channels
# or the channel refresh (see SPEC.md). Override with
# CHROMEDRIVER=/path/to/chromedriver.
CHROMEDRIVER="${CHROMEDRIVER:-$HOME/.local/bin/chromedriver}"
[ -x "$CHROMEDRIVER" ] || { echo "error: chromedriver not found at $CHROMEDRIVER (the .deb must ship one; set CHROMEDRIVER=/path/to/chromedriver)" >&2; exit 1; }
# The driver must match the installed Chrome's major version, or
# sessions fail to start. (Patch numbers need not match exactly.)
if [ -x /opt/google/chrome/chrome ]; then
	chrome_major="$(/opt/google/chrome/chrome --version 2>/dev/null | grep -oE '[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+' | cut -d. -f1)"
	driver_major="$("$CHROMEDRIVER" --version | grep -oE '[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+' | cut -d. -f1)"
	if [ "$chrome_major" != "$driver_major" ]; then
		echo "error: chromedriver major $driver_major does not match google-chrome major $chrome_major" >&2
		exit 1
	fi
	echo "   chromedriver $driver_major matches google-chrome $chrome_major"
else
	echo "note: google-chrome not installed, skipping chromedriver version check"
fi

echo "-- check: no personal paths in the binaries"
# NOTE: count-based, not `grep -q`: with `set -o pipefail`, `grep -q`
# exits on the first match, `strings` then dies with SIGPIPE (141),
# and the pipeline status is 141 (nonzero), so the `if` silently
# passes even when matches exist. `grep -c` consumes all input.
bin_home_count="$(strings "$BIN" | grep -c "/home/" || true)"
if [ "$bin_home_count" -gt 0 ]; then
    echo "error: $BIN still contains /home/... strings ($bin_home_count)" >&2
    strings "$BIN" | grep "/home/" | sort -u | head -5 >&2
    exit 1
fi
lib_home_count="$(strings "$LIB" | grep -c "/home/" || true)"
if [ "$lib_home_count" -gt 0 ]; then
    echo "error: $LIB still contains /home/... strings ($lib_home_count)" >&2
    strings "$LIB" | grep "/home/" | sort -u | head -5 >&2
    exit 1
fi
echo "   ok: no /home/... strings in tvjp / libtv_player.so"
# NOTE: chromedriver legitimately contains the URL
# https://www.quad9.net/home/privacy/ (a "/home/" substring that is
# not a path), so check for the builder's $HOME instead of "/home/".
driver_home_count="$(strings "$CHROMEDRIVER" | grep -c "$HOME" || true)"
if [ "$driver_home_count" -gt 0 ]; then
	echo "error: $CHROMEDRIVER still contains $HOME strings ($driver_home_count)" >&2
	strings "$CHROMEDRIVER" | grep "$HOME" | sort -u | head -5 >&2
	exit 1
fi
echo "   ok: no $HOME strings in chromedriver"

mkdir -p "$OUT"
STAGE_TVJP="$OUT/stage-tvjp"
STAGE_DEBUG="$OUT/stage-tvjp-debug"
rm -rf "$STAGE_TVJP" "$STAGE_DEBUG"

# ---------------- tvjp ----------------
echo "-- stage tvjp"
install -Dm755 "$BIN" "$STAGE_TVJP/usr/bin/tvjp"
ln -s tvjp "$STAGE_TVJP/usr/bin/tv-viewer"
install -Dm755 "$LIB" "$STAGE_TVJP/usr/lib/tvjp/libtv_player.so"
install -Dm755 "$CHROMEDRIVER" "$STAGE_TVJP/usr/lib/tvjp/chromedriver"
install -Dm644 "$REPO/tvjp.desktop" "$STAGE_TVJP/usr/share/applications/tvjp.desktop"
install -Dm644 "$REPO/assets/tvjp.svg" "$STAGE_TVJP/usr/share/icons/hicolor/scalable/apps/tvjp.svg"
install -Dm644 "$REPO/channels.toml" "$STAGE_TVJP/usr/share/tvjp/channels.toml"
install -Dm644 "$REPO/README.md" "$STAGE_TVJP/usr/share/doc/tvjp/README.md"
install -Dm644 "$REPO/CHANGELOG.md" "$STAGE_TVJP/usr/share/doc/tvjp/CHANGELOG.md"
install -Dm644 "$REPO/CC0-1.0.txt" "$STAGE_TVJP/usr/share/doc/tvjp/CC0-1.0.txt"

mkdir -p "$STAGE_TVJP/DEBIAN"
cat > "$STAGE_TVJP/DEBIAN/control" <<EOF
Package: tvjp
Version: $DEB_VERSION
Section: video
Priority: optional
Architecture: amd64
Depends: google-chrome-stable | chromium-browser
Suggests: libavformat62, libavcodec62, libavdevice62, libswscale9, libswresample6, libavutil60, gr-isdbt-jp
Maintainer: $MAINTAINER
Homepage: $HOMEPAGE
Description: TV viewer for Japanese 1seg and internet channels
 TVJP plays Japanese terrestrial 1seg broadcasts (via gr-isdbt-jp
 rx1seg and FFmpeg) and internet TV channels (TVer, ABEMA, NHK ONE,
 R channel, YouTube Live and more) in one window.
 .
 1seg playback needs the suggested FFmpeg libraries and gr-isdbt-jp;
 without them the application still starts and web channels work.
 .
 The ChromeDriver matching the installed Google Chrome is bundled
 as /usr/lib/tvjp/chromedriver, so web channels and the channel
 refresh work for every user (a per-user driver in ~/.local/bin
 still takes precedence).
EOF

cat > "$STAGE_TVJP/DEBIAN/copyright" <<EOF
Format: https://www.debian.org/doc/packaging-manuals/copyright-format/1.0/
Upstream-Name: tvjp
Upstream-Contact: $MAINTAINER
Source: $HOMEPAGE

Files: *
Copyright: 2026 zeroshiki-muse
License: CC0-1.0
 The TVJP Rust sources are dedicated to the public domain under
 CC0 1.0 Universal. The full license text is shipped as
 /usr/share/doc/tvjp/CC0-1.0.txt.
 .
 The 1seg player library (libtv_player.so) links the system FFmpeg
 libraries (LGPL) at run time through dlopen; those libraries are
 not shipped in this package. 1seg reception uses rx1seg from the
 separate gr-isdbt-jp package (GPL), run as its own process.

Files: usr/lib/tvjp/chromedriver
Copyright: 2015 The Chromium Authors
License: BSD-3-Clause
 The Chrome-for-Testing chromedriver binary, shipped so the
 selenium-chrome backend (web channels, channel refresh) works for
 every user without a per-user driver install. Source:
 https://googlechromelabs.github.io/chrome-for-testing/
 .
 Redistribution and use in source and binary forms, with or without
 modification, are permitted provided that the following conditions
 are met:
 .
 1. Redistributions of source code must retain the above copyright
    notice, this list of conditions and the following disclaimer.
 2. Redistributions in binary form must reproduce the above copyright
    notice, this list of conditions and the following disclaimer in
    the documentation and/or other materials provided with the
    distribution.
 3. Neither the name of Google LLC nor the names of its contributors
    may be used to endorse or promote products derived from this
    software without specific prior written permission.
 .
 THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS
 "AS IS" AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT
 LIMITED TO, THE IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR
 A PARTICULAR PURPOSE ARE DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT
 HOLDER OR CONTRIBUTORS BE LIABLE FOR ANY DIRECT, INDIRECT,
 INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES (INCLUDING,
 BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES;
 LOSS OF USE, DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER
 CAUSED AND ON ANY THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT
 LIABILITY, OR TORT (INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN
 ANY WAY OUT OF THE USE OF THIS SOFTWARE, EVEN IF ADVISED OF THE
 POSSIBILITY OF SUCH DAMAGE.

Files: debian/*
Copyright: 2026 zeroshiki-muse
License: CC0-1.0
EOF

cat > "$STAGE_TVJP/DEBIAN/postinst" <<'EOF'
#!/bin/sh
# tvjp postinst: refresh the desktop database and icon cache.
set -e
if command -v update-desktop-database >/dev/null 2>&1; then
    update-desktop-database /usr/share/applications || true
fi
if command -v gtk-update-icon-cache >/dev/null 2>&1; then
    gtk-update-icon-cache -f /usr/share/icons/hicolor || true
fi
#DEBHELPER#
EOF
chmod 755 "$STAGE_TVJP/DEBIAN/postinst"

# ---------------- tvjp-debug ----------------
echo "-- stage tvjp-debug"
install -Dm755 "$REPO/scripts/gui-debug.sh" "$STAGE_DEBUG/usr/bin/tvjp-gui-debug"
mkdir -p "$STAGE_DEBUG/usr/share/doc/tvjp-debug"
cat > "$STAGE_DEBUG/usr/share/doc/tvjp-debug/README" <<'EOF'
tvjp-debug — Xvfb-based agent debugging tools for TVJP
=======================================================

tvjp-gui-debug is the GUI debug harness (scripts/gui-debug.sh in the
source repository). It starts Xvfb + a window manager, runs tvjp
under it, takes screenshots, clicks with automatic frame-offset
calibration, and collects a failure bundle. Run it on the machine
with the display:

  tvjp-gui-debug start [--display :98]   start Xvfb + xfwm4 (reuse if running)
  tvjp-gui-debug run [tvjp args...]      run tvjp detached (DISPLAY, chromedriver, RUST_LOG, TVJP_DEBUG_STATE)
  tvjp-gui-debug shot <name>             full-screen screenshot to shots/<name>.png
  tvjp-gui-debug click <x> <y> [--root|--window]
                                         click; --root = screenshot coords (default),
                                         --window = client-area coords (frame offset applied)
  tvjp-gui-debug status                  processes, /tmp usage, offsets, log tail, debug state
  tvjp-gui-debug stop                    stop only the PIDs this harness started (never pkill -f)
  tvjp-gui-debug calibrate [--verify]    measure the frame offset; --verify clicks the スポーツ genre
                                         radio and checks the debug-state file
  tvjp-gui-debug dump [name]             collect screenshot + logs + processes + diagnostics into dumps/<ts>

State lives under /tmp/tvjp-gui-debug/ (state, shots/, logs/, dumps/).

The app itself also has diagnostics: `tvjp --diagnostics` prints
resolved paths, backends, channel counts and build info as JSON;
TVJP_DEBUG_STATE=1 makes the GUI write its live state to
~/.cache/tvjp/debug-state.json every ~2s. See SPEC.md ("デバッグの
仕組み") and AGENTS.md in the source repository for details:
https://github.com/zeroshiki-muse/tvjp
EOF

mkdir -p "$STAGE_DEBUG/DEBIAN"
cat > "$STAGE_DEBUG/DEBIAN/control" <<EOF
Package: tvjp-debug
Version: $DEB_VERSION
Section: devel
Priority: optional
Architecture: all
Depends: tvjp, xvfb, maim, xdotool, x11-utils
Maintainer: $MAINTAINER
Homepage: $HOMEPAGE
Description: Xvfb-based debugging tools for TVJP
 Agent debugging harness for TVJP: starts Xvfb, runs tvjp under it,
 takes screenshots, clicks with automatic frame-offset calibration,
 and collects diagnostics. See tvjp-gui-debug --help.
EOF

cat > "$STAGE_DEBUG/DEBIAN/copyright" <<EOF
Format: https://www.debian.org/doc/packaging-manuals/copyright-format/1.0/
Upstream-Name: tvjp
Upstream-Contact: $MAINTAINER
Source: $HOMEPAGE

Files: *
Copyright: 2026 zeroshiki-muse
License: CC0-1.0
 The tvjp-gui-debug harness is dedicated to the public domain under
 CC0 1.0 Universal. See /usr/share/doc/tvjp/CC0-1.0.txt (in the tvjp
 package) for the full license text.
EOF

# ---------------- build ----------------
echo "-- normalize permissions (umask may leave dirs 775 / files 664)"
find "$STAGE_TVJP" "$STAGE_DEBUG" -type d -exec chmod 755 {} +
find "$STAGE_TVJP" "$STAGE_DEBUG" -type f -perm /111 -exec chmod 755 {} +
find "$STAGE_TVJP" "$STAGE_DEBUG" -type f ! -perm /111 -exec chmod 644 {} +

echo "-- dpkg-deb -b"
dpkg-deb --root-owner-group -b "$STAGE_TVJP" "$OUT/tvjp_${DEB_VERSION}_amd64.deb"
dpkg-deb --root-owner-group -b "$STAGE_DEBUG" "$OUT/tvjp-debug_${DEB_VERSION}_all.deb"

echo "-- verify: no personal paths / hostname in staged text files"
# NOTE: "/home/muse/" (trailing slash) on purpose: CHANGELOG.md
# legitimately documents the remap work with the bare string
# "/home/muse" (no trailing slash), and that history must not be
# rewritten. A real leaked path always continues past the home dir.
if grep -rIn "ubuntu-sub\|/home/muse/\|/home/hatch" "$STAGE_TVJP" "$STAGE_DEBUG" --exclude="tvjp" --exclude="libtv_player.so" --exclude="chromedriver" --exclude="tvjp-gui-debug" 2>/dev/null; then
    echo "error: personal paths found in staged files" >&2
    exit 1
fi
echo "   ok"

ls -la "$OUT"/*.deb
echo "done: $OUT/tvjp_${DEB_VERSION}_amd64.deb $OUT/tvjp-debug_${DEB_VERSION}_all.deb"
