#!/bin/bash
# gui-debug.sh — Xvfb-based GUI debug harness for tvjp.
#
# Agent debugging for the tvjp GUI: start Xvfb + window manager, run
# tvjp detached, take screenshots, click at measured coordinates, and
# collect a failure bundle. Run ON the machine with the display (via
# SSH); the script itself never SSHes anywhere.
#
#   scripts/gui-debug.sh start [--display :98]   start Xvfb + xfwm4 (reuse if running)
#   scripts/gui-debug.sh run [tvjp args...]      run tvjp detached (DISPLAY, chromedriver, RUST_LOG, TVJP_DEBUG_STATE)
#   scripts/gui-debug.sh shot <name>             full-screen screenshot to shots/<name>.png
#   scripts/gui-debug.sh click <x> <y> [--root|--window]
#                                                 click; --root = screenshot coords (default),
#                                                 --window = client-area coords (frame offset applied)
#   scripts/gui-debug.sh status                  processes, /tmp usage, offsets, log tail, debug state
#   scripts/gui-debug.sh wayland                 Wayland session + embedded-server status (debug-state file + tvjp --wayland-status)
#   scripts/gui-debug.sh stop                    stop only the PIDs this harness started (never pkill -f)
#   scripts/gui-debug.sh calibrate [--verify]    measure the frame offset; --verify clicks the スポーツ genre
#                                                 radio and checks the debug-state file
#   scripts/gui-debug.sh dump [name]             collect screenshot + logs + processes + diagnostics into dumps/<ts>
#
# Coordinate model (measured 2026-12-19, see SPEC.md):
#   - xdotool mousemove/click coordinates ARE root coordinates.
#   - maim full-screen screenshots ARE root coordinates.
#   - the cursor drawn by maim sits on the true pointer (tip within ~4px).
#   - xdotool getwindowgeometry is WRONG: it reports the window position
#     plus the frame extents again (client (5,29) reported as (10,58)).
#     Never use it for click math. Use xwininfo (true position) and
#     _NET_FRAME_EXTENTS from xprop (the frame offset), both measured
#     live by `calibrate`. The offset is environment-specific (window
#     manager theme), so it is never hardcoded: TVJP_GUI_OFFSET="X,Y"
#     (or TVJP_GUI_Y_OFFSET for Y only) overrides the measurement.
#
# State lives in /tmp/tvjp-gui-debug/ (state file, shots, logs, dumps).
# Killing is always by PID from the state file. pkill -f is never used:
# its pattern matches the agent's own SSH command line and kills the
# session.
set -u
# set -e is deliberately NOT used: each command reports its own
# failure and exits nonzero; the harness must survive a failed
# sub-command to print status.

STATE_DIR="${TVJP_GUI_DEBUG_DIR:-/tmp/tvjp-gui-debug}"
STATE_FILE="$STATE_DIR/state"
SHOT_DIR="$STATE_DIR/shots"
LOG_DIR="$STATE_DIR/logs"
DUMP_DIR="$STATE_DIR/dumps"
DEFAULT_DISPLAY=":98"

# --- state file (KEY=VALUE) -------------------------------------------
state_get() { # state_get KEY -> value or empty
    local key="$1"
    [ -f "$STATE_FILE" ] || return 0
    grep -E "^${key}=" "$STATE_FILE" 2>/dev/null | tail -1 | cut -d= -f2-
}
state_set() { # state_set KEY VALUE (upsert)
    local key="$1" value="$2"
    mkdir -p "$STATE_DIR"
    touch "$STATE_FILE"
    if grep -qE "^${key}=" "$STATE_FILE" 2>/dev/null; then
        sed -i "s|^${key}=.*|${key}=${value}|" "$STATE_FILE"
    else
        echo "${key}=${value}" >> "$STATE_FILE"
    fi
}
state_del() { # state_del KEY
    [ -f "$STATE_FILE" ] || return 0
    sed -i "/^$1=/d" "$STATE_FILE"
}

# --- helpers ------------------------------------------------------------
log() { echo "[gui-debug] $*"; }
die() { echo "[gui-debug] ERROR: $*" >&2; exit 1; }
need() { command -v "$1" >/dev/null 2>&1 || die "missing tool: $1"; }

# Is PID alive? (kill -0, no signal sent)
alive() { [ -n "${1:-}" ] && kill -0 "$1" 2>/dev/null; }

# Resolve the display in use: state file, then $DISPLAY, then default.
display() {
    local d
    d="$(state_get DISPLAY)"
    [ -n "$d" ] && { echo "$d"; return; }
    [ -n "${DISPLAY:-}" ] && { echo "$DISPLAY"; return; }
    echo "$DEFAULT_DISPLAY"
}

# Find the tvjp window id (first match on title).
tvjp_window() {
    DISPLAY="$(display)" xdotool search --name "TVJP - Television Viewer" 2>/dev/null | head -1
}

# --- offset measurement -------------------------------------------------
# measure_offset: set OFFSET_X / OFFSET_Y / CLIENT_X / CLIENT_Y in the
# state file. Priority: TVJP_GUI_OFFSET="X,Y" (or TVJP_GUI_Y_OFFSET
# for Y only) > _NET_FRAME_EXTENTS via xprop > xdotool-minus-xwininfo
# (xdotool double-counts the frame offset, so the difference IS the
# frame offset) > 0,0. CLIENT_X/Y is the client area's root position
# from xwininfo (the true position, not xdotool's).
measure_offset() {
    local win ox oy cx cy
    win="$(tvjp_window)"
    if [ -z "$win" ]; then
        log "no tvjp window found; offset left unset (run the app first)"
        return 1
    fi
    if [ -n "${TVJP_GUI_OFFSET:-}" ]; then
        ox="${TVJP_GUI_OFFSET%%,*}"
        oy="${TVJP_GUI_OFFSET##*,}"
        log "offset override from TVJP_GUI_OFFSET: $ox,$oy"
    elif [ -n "${TVJP_GUI_Y_OFFSET:-}" ]; then
        ox="0"; oy="$TVJP_GUI_Y_OFFSET"
        log "offset override from TVJP_GUI_Y_OFFSET: y=$oy"
    else
        # Primary: _NET_FRAME_EXTENTS = left, right, top, bottom.
        # The window manager sets it a moment after the window
        # appears, so retry briefly; xprop prints "<atom>:  not
        # found." until then, which must not be mistaken for numbers.
        local ext i
        ext=""
        for i in $(seq 1 10); do
            ext="$(DISPLAY="$(display)" xprop -id "$win" _NET_FRAME_EXTENTS 2>/dev/null | sed 's/.*= //; s/,//g')"
            if echo "$ext" | grep -qE '^[0-9]+ [0-9]+ [0-9]+ [0-9]+$'; then
                ox="$(echo "$ext" | awk '{print $1}')"
                oy="$(echo "$ext" | awk '{print $3}')"
                break
            fi
            ext=""
            sleep 0.5
        done
        if [ -n "$ext" ]; then
            log "offset measured via _NET_FRAME_EXTENTS: $ox,$oy"
        else
            # Fallback: xdotool reports true + extents, xwininfo reports
            # true; the difference is the extents.
            local dx dy ix iy
            dx="$(DISPLAY="$(display)" xdotool getwindowgeometry --shell "$win" 2>/dev/null | grep '^X=' | cut -d= -f2)"
            dy="$(DISPLAY="$(display)" xdotool getwindowgeometry --shell "$win" 2>/dev/null | grep '^Y=' | cut -d= -f2)"
            ix="$(DISPLAY="$(display)" xwininfo -id "$win" 2>/dev/null | grep 'Absolute upper-left X' | awk '{print $NF}')"
            iy="$(DISPLAY="$(display)" xwininfo -id "$win" 2>/dev/null | grep 'Absolute upper-left Y' | awk '{print $NF}')"
            if [ -n "$dx" ] && [ -n "$ix" ] && [ -n "$dy" ] && [ -n "$iy" ]; then
                ox=$((dx - ix)); oy=$((dy - iy))
                log "offset measured via xdotool-minus-xwininfo: $ox,$oy"
            else
                ox="0"; oy="0"
                log "offset measurement failed; using 0,0 (override with TVJP_GUI_OFFSET)"
            fi
        fi
    fi
    # Client origin in root coordinates (xwininfo absolute position).
    # Retry briefly: a just-mapped window may not answer yet.
    local i
    for i in $(seq 1 10); do
        cx="$(DISPLAY="$(display)" xwininfo -id "$win" 2>/dev/null | grep 'Absolute upper-left X' | awk '{print $NF}')"
        cy="$(DISPLAY="$(display)" xwininfo -id "$win" 2>/dev/null | grep 'Absolute upper-left Y' | awk '{print $NF}')"
        [ -n "$cx" ] && [ -n "$cy" ] && break
        sleep 0.5
    done
    state_set OFFSET_X "$ox"
    state_set OFFSET_Y "$oy"
    state_set CLIENT_X "${cx:-0}"
    state_set CLIENT_Y "${cy:-0}"
    state_set WINDOW_ID "$win"
    log "window $win client origin=(${cx:-?},${cy:-?}) frame offset=($ox,$oy)"
    return 0
}

# --- commands -----------------------------------------------------------
cmd_start() {
    need Xvfb; need xfwm4; need xdotool; need xwininfo; need xprop; need maim
    local requested=""
    while [ $# -gt 0 ]; do
        case "$1" in
            --display) requested="${2:-}"; shift 2 ;;
            --display=*) requested="${1#--display=}"; shift ;;
            *) requested="$1"; shift ;;
        esac
    done
    local disp
    if [ -n "$requested" ]; then
        disp=":${requested#:}"
    else
        disp="$(display)"
    fi
    local xvfb_pid wm_pid recorded
    xvfb_pid="$(state_get XVFB_PID)"
    wm_pid="$(state_get XFWM_PID)"
    recorded="$(state_get DISPLAY)"
    if alive "$xvfb_pid" && alive "$wm_pid" && [ -n "$recorded" ]; then
        if [ -z "$requested" ] || [ "$recorded" = "$disp" ]; then
            log "display $recorded already running (Xvfb $xvfb_pid, xfwm4 $wm_pid); reusing"
        else
            log "display $recorded already running (requested $disp is taken); reusing $recorded (run 'stop' first to switch)"
        fi
        echo "DISPLAY=$recorded"
        return 0
    fi
    local num="${disp#:}"
    # Pick a free display if the requested one is taken.
    while [ -e "/tmp/.X${num}-lock" ]; do
        num=$((num + 1))
        disp=":${num}"
    done
    log "starting Xvfb on $disp"
    mkdir -p "$LOG_DIR"
    setsid nohup Xvfb "$disp" -screen 0 1280x720x24 > "$LOG_DIR/xvfb${disp}.log" 2>&1 < /dev/null &
    xvfb_pid=$!
    local i
    for i in $(seq 1 20); do
        [ -e "/tmp/.X${num}-lock" ] && break
        sleep 0.5
    done
    # Record state only once Xvfb is actually up: a failed start must
    # not poison the state file with a bogus DISPLAY.
    if [ -e "/tmp/.X${num}-lock" ]; then
        state_set DISPLAY "$disp"
        state_set XVFB_PID "$xvfb_pid"
    else
        die "Xvfb did not come up on $disp (see $LOG_DIR/xvfb${disp}.log)"
    fi
    log "starting xfwm4 on $disp"
    setsid nohup env DISPLAY="$disp" xfwm4 --display="$disp" > "$LOG_DIR/xfwm4${disp}.log" 2>&1 < /dev/null &
    wm_pid=$!
    state_set XFWM_PID "$wm_pid"
    sleep 2
    alive "$xvfb_pid" || die "Xvfb died (pid $xvfb_pid)"
    alive "$wm_pid" || die "xfwm4 died (pid $wm_pid)"
    log "display $disp ready (Xvfb $xvfb_pid, xfwm4 $wm_pid)"
    echo "DISPLAY=$disp"
}

cmd_run() {
    need xdotool
    local disp bin logf pid
    disp="$(display)"
    bin="${TVJP_BIN:-$(command -v tvjp || echo "$HOME/.local/bin/tvjp")}"
    [ -x "$bin" ] || die "tvjp binary not found: $bin (set TVJP_BIN)"
    local ts
    ts="$(date +%Y%m%d-%H%M%S)"
    logf="$LOG_DIR/tvjp-$ts.log"
    mkdir -p "$LOG_DIR"
    log "starting tvjp on $disp (log $logf)"
    # The harness enables the debug-state file by default so the app
    # state is readable without screenshots; an explicit
    # TVJP_DEBUG_STATE in the environment wins.
    TVJP_DEBUG_STATE="${TVJP_DEBUG_STATE:-1}" \
    RUST_LOG="${RUST_LOG:-info}" \
    TVJP_CHROMEDRIVER="${TVJP_CHROMEDRIVER:-$HOME/.local/bin/chromedriver}" \
    DISPLAY="$disp" \
    setsid nohup "$bin" "$@" > "$logf" 2>&1 < /dev/null &
    pid=$!
    state_set TVJP_PID "$pid"
    state_set TVJP_LOG "$logf"
    state_set DISPLAY "$disp"
    # Wait for the window (up to 30s).
    local i win
    for i in $(seq 1 30); do
        win="$(tvjp_window)"
        if [ -n "$win" ]; then
            log "tvjp window $win up (pid $pid)"
            measure_offset || true
            echo "TVJP_PID=$pid"
            echo "WINDOW_ID=$win"
            echo "LOG=$logf"
            return 0
        fi
        alive "$pid" || die "tvjp died during startup (see $logf)"
        sleep 1
    done
    die "tvjp window did not appear in 30s (pid $pid, log $logf)"
}

cmd_shot() {
    need maim
    local name="${1:-shot}"
    mkdir -p "$SHOT_DIR"
    local out="$SHOT_DIR/${name}.png"
    DISPLAY="$(display)" maim "$out" || die "maim failed"
    echo "$out"
}

cmd_click() {
    need xdotool
    local x="${1:-}" y="${2:-}" mode="${3:---root}"
    [ -n "$x" ] && [ -n "$y" ] || die "usage: click <x> <y> [--root|--window]"
    local rx ry
    if [ "$mode" = "--window" ]; then
        local cx cy
        cx="$(state_get CLIENT_X)"; cy="$(state_get CLIENT_Y)"
        if [ -z "$cx" ] || [ -z "$cy" ]; then
            measure_offset || die "cannot measure the window offset (run calibrate first)"
            cx="$(state_get CLIENT_X)"; cy="$(state_get CLIENT_Y)"
        fi
        rx=$((cx + x)); ry=$((cy + y))
        log "window-relative ($x,$y) -> root ($rx,$ry) [client origin ($cx,$cy)]"
    elif [ "$mode" = "--root" ]; then
        rx="$x"; ry="$y"
    else
        die "unknown click mode: $mode (use --root or --window)"
    fi
    DISPLAY="$(display)" xdotool mousemove "$rx" "$ry" click 1
    echo "clicked root ($rx,$ry)"
}

# Wayland / embedded-server summary from the debug-state file
# (chrome.embedded_wayland + web_tile). Under Xvfb there is no
# Wayland session, so this prints "(none ...)": that is the expected
# negative result there; on a Wayland desktop it shows the live
# server state (socket, clients, toplevel, sizes, frame serial).
wayland_summary() {
    local ds="$HOME/.cache/tvjp/debug-state.json"
    if [ -f "$ds" ]; then
        TVJP_DS="$ds" python3 - <<'PYEOF' 2>/dev/null || tail -c 300 "$ds"
import json, os
d = json.load(open(os.environ["TVJP_DS"]))
ew = (d.get("chrome") or {}).get("embedded_wayland")
wt = d.get("web_tile") or {}
if ew:
    print("embedded_wayland: socket=%s clients=%s toplevel_mapped=%s" % (ew.get("socket"), ew.get("clients"), ew.get("toplevel_mapped")))
    print("  target=%s configured=%s frame=%s last_pointer=%s frame_serial=%s" % (ew.get("target_size"), ew.get("configured_size"), ew.get("frame_size"), ew.get("last_pointer"), ew.get("frame_serial")))
    print("  socket_path=%s" % ew.get("socket_path"))
    print("  web_tile: %sx%s frame_serial=%s" % (wt.get("width"), wt.get("height"), wt.get("frame_serial")))
else:
    print("embedded_wayland: (none — X11 session, or wayland feature off)")
PYEOF
    else
        echo "(no debug-state file; run with TVJP_DEBUG_STATE=1)"
    fi
}

cmd_status() {
    local disp
    disp="$(display)"
    echo "DISPLAY=$disp"
    echo "--- processes (state file + live check) ---"
    local name pid
    for name in XVFB_PID XFWM_PID TVJP_PID; do
        pid="$(state_get "$name")"
        if [ -n "$pid" ]; then
            if alive "$pid"; then echo "$name=$pid (alive)"; else echo "$name=$pid (dead)"; fi
        else
            echo "$name=(not recorded)"
        fi
    done
    echo "--- live counts ---"
    for name in tvjp tv-viewer chrome chromedriver Xvfb xfwm4; do
        echo "$name: $(pgrep -x "$name" 2>/dev/null | wc -l)"
    done
    echo "--- offsets ---"
    echo "frame offset: ($(state_get OFFSET_X),$(state_get OFFSET_Y)) client origin: ($(state_get CLIENT_X),$(state_get CLIENT_Y)) window: $(state_get WINDOW_ID)"
    echo "--- /tmp ---"
    df -h /tmp | awk 'NR==1 || NR==2'
    echo "--- debug state ---"
    local ds="$HOME/.cache/tvjp/debug-state.json"
    if [ -f "$ds" ]; then
        python3 -c "import json,sys; d=json.load(open('$ds')); print('channel:', d.get('channel_1seg') or d.get('channel_web')); print('genre:', d.get('genre_filter'), '| status:', d.get('status')); print('fps:', d.get('fps'), '| playing:', d.get('playing'))" 2>/dev/null || tail -c 500 "$ds"
    else
        echo "(no debug-state file; run with TVJP_DEBUG_STATE=1)"
    fi
    echo "--- wayland ---"
    wayland_summary
    echo "--- tvjp log tail ---"
    local logf
    logf="$(state_get TVJP_LOG)"
    if [ -n "$logf" ] && [ -f "$logf" ]; then tail -15 "$logf"; else echo "(no log recorded)"; fi
}

cmd_wayland() {
    echo "--- Wayland session ---"
    echo "WAYLAND_DISPLAY=${WAYLAND_DISPLAY:-<unset>} (outer session; the embedded server uses its own socket)"
    echo "XDG_SESSION_TYPE=${XDG_SESSION_TYPE:-<unset>}"
    echo "XDG_RUNTIME_DIR=${XDG_RUNTIME_DIR:-<unset>}"
    echo "DISPLAY=${DISPLAY:-<unset>}"
    local rt="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
    echo "--- embedded-server sockets in $rt ---"
    ls -l "$rt"/tvjp-wayland-* 2>/dev/null || echo "(none)"
    echo "--- tvjp --wayland-status ---"
    local bin
    bin="${TVJP_BIN:-$(command -v tvjp || echo "$HOME/.local/bin/tvjp")}"
    if [ -x "$bin" ]; then
        "$bin" --wayland-status || echo "(tvjp --wayland-status failed)"
    else
        echo "(tvjp binary not found: $bin; set TVJP_BIN)"
    fi
    echo "--- live state (debug-state file) ---"
    wayland_summary
}

cmd_stop() {
    local pid
    # tvjp first (SIGTERM = graceful exit, Drop kills its Chrome).
    pid="$(state_get TVJP_PID)"
    if alive "$pid"; then
        log "stopping tvjp (pid $pid)"
        kill "$pid" 2>/dev/null || true
        local i
        for i in $(seq 1 10); do alive "$pid" || break; sleep 0.5; done
        if alive "$pid"; then log "tvjp still alive; SIGKILL"; kill -9 "$pid" 2>/dev/null || true; fi
    fi
    for name in XFWM_PID XVFB_PID; do
        pid="$(state_get "$name")"
        if alive "$pid"; then
            log "stopping $name (pid $pid)"
            kill "$pid" 2>/dev/null || true
        fi
    done
    sleep 1
    echo "--- leftovers (not killed; inspect by hand) ---"
    for name in tvjp tv-viewer chrome chromedriver; do
        local n
        n="$(pgrep -x "$name" 2>/dev/null | wc -l)"
        echo "$name: $n"
    done
    rm -f "$STATE_FILE"
    log "stopped; state file removed (shots/logs kept in $STATE_DIR)"
}

cmd_calibrate() {
    need xdotool; need xwininfo; need xprop
    local verify=0
    [ "${1:-}" = "--verify" ] && verify=1
    measure_offset || die "calibrate failed: no tvjp window"
    if [ "$verify" -eq 1 ]; then
        # Click the スポーツ genre radio (client coords at the default
        # 960x640 window: genre row y≈11, スポーツ radio x≈220) and
        # check the debug-state file for the genre change, then restore
        # 総合 (x≈70). Layout-dependent; a FAIL here means "verify by
        # hand", not "the offset is wrong".
        local ds="$HOME/.cache/tvjp/debug-state.json"
        [ -f "$ds" ] || die "--verify needs the debug-state file (run with TVJP_DEBUG_STATE=1)"
        local fail=0 genre
        cmd_click 220 11 --window >/dev/null
        sleep 2
        genre="$(python3 -c "import json; print(json.load(open('$ds')).get('genre_filter',''))" 2>/dev/null)"
        if [ "$genre" = "スポーツ" ]; then
            log "verify PASS: genre_filter=スポーツ after click"
        else
            log "verify FAIL: genre_filter=$genre (expected スポーツ)"
            fail=1
        fi
        cmd_click 70 11 --window >/dev/null
        sleep 1
        genre="$(python3 -c "import json; print(json.load(open('$ds')).get('genre_filter',''))" 2>/dev/null)"
        if [ "$genre" = "総合" ]; then
            log "restored genre_filter=総合"
        else
            log "restore FAIL: genre_filter=$genre (expected 総合)"
            fail=1
        fi
        return $fail
    fi
    return 0
}

cmd_dump() {
    local name="${1:-}"
    local ts dumpdir
    ts="$(date +%Y%m%d-%H%M%S)"
    dumpdir="$DUMP_DIR/$ts${name:+-$name}"
    mkdir -p "$dumpdir"
    log "collecting debug bundle into $dumpdir"
    # Screenshot first, but a failed shot must not abort the bundle
    # (cmd_shot dies on failure; maim directly with || true here).
    mkdir -p "$SHOT_DIR"
    DISPLAY="$(display)" maim "$SHOT_DIR/dump-$ts.png" 2>/dev/null && cp "$SHOT_DIR/dump-$ts.png" "$dumpdir/shot.png" 2>/dev/null || true
    [ -f "$STATE_FILE" ] && cp "$STATE_FILE" "$dumpdir/state"
    local logf
    logf="$(state_get TVJP_LOG)"
    [ -n "$logf" ] && [ -f "$logf" ] && tail -200 "$logf" > "$dumpdir/tvjp.log"
    ps -eo pid,ppid,etime,args | grep -E "tvjp|chrome|chromedriver|Xvfb|xfwm4" | grep -v grep > "$dumpdir/processes.txt"
    df -h /tmp / > "$dumpdir/disk.txt"
    local bin
    bin="${TVJP_BIN:-$(command -v tvjp || echo "$HOME/.local/bin/tvjp")}"
    if [ -x "$bin" ]; then
        "$bin" --diagnostics > "$dumpdir/diagnostics.json" 2>"$dumpdir/diagnostics.err" || true
        "$bin" --wayland-status > "$dumpdir/wayland-status.json" 2>"$dumpdir/wayland-status.err" || true
    fi
    local ds="$HOME/.cache/tvjp/debug-state.json"
    [ -f "$ds" ] && cp "$ds" "$dumpdir/debug-state.json"
    echo "$dumpdir"
}

# --- main -----------------------------------------------------------------
cmd="${1:-help}"
case "$cmd" in
    start) shift; cmd_start "$@" ;;
    run) shift; cmd_run "$@" ;;
    shot) shift; cmd_shot "$@" ;;
    click) shift; cmd_click "$@" ;;
    status) cmd_status ;;
    wayland) cmd_wayland ;;
    stop) cmd_stop ;;
    calibrate) shift; cmd_calibrate "$@" ;;
    dump) shift; cmd_dump "$@" ;;
    help|--help|-h)
        sed -n '2,21p' "$0"
        ;;
    *)
        echo "unknown command: $cmd" >&2
        echo "usage: $0 {start|run|shot|click|status|wayland|stop|calibrate|dump|help}" >&2
        exit 2
        ;;
esac
