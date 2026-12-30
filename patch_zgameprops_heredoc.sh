python3 - <<'ZGP_PATCH_EOF'
#!/usr/bin/env python3
"""zGameProps 3.0.0 local patcher.

Run from the root of your zGameProps repository (the folder holding module.prop
or config.conf). Writes the no-injection module files, removes the old Zygisk
sources and build files, and leaves an existing config.conf untouched.

    python3 patch_zgameprops.py          # apply
    python3 patch_zgameprops.py --check  # only show what would happen
"""
import os, sys, stat

ROOT = os.getcwd()
LEGACY = ['module.cpp', 'gamesprops.cpp', 'gamesprops.h', 'zygisk.hpp', 'Android.mk', 'Application.mk', 'build.sh', 'build.yml', 'release.yml']
FILES = {
    'README.md': r'''# zGameProps 3.0.0

Changes what a game sees as the device model, so games apply the graphics / FPS
preset of that model. **No Zygisk, no injection, no hooks.** Nothing is loaded
into the game process and its memory maps stay stock.

## How it works

A small root daemon (`daemon.sh`) watches for the processes of the packages listed
in `config.conf`. While one of them is running, it writes the matching profile into
the live property area with `resetprop -n`, so both Java (`Build.MODEL`) and native
code (`__system_property_get`) return the same values. When the last process of
that profile is gone, the original values are written back.

Log: `/data/adb/zgameprops/daemon.log`. Nothing is written to logcat.

Written for Android 10 through 17. If the daemon is killed while a game is
running, the stock values are restored the next time it starts, and always on reboot.

## Install

Requirement: a `resetprop` binary. KernelSU-Next ships one
(`/data/adb/ksu/bin/resetprop`); Magisk works too. Plain KernelSU without
`resetprop` is not supported.

- **KernelSU / Magisk (normal):** install `zGameProps.zip` in the manager and reboot.
- **KernelSU Jailbreak mode:** boot scripts do not run, so start it by hand from a
  root shell after each jailbreak:

  ```sh
  sh /data/adb/modules/zgameprops/zgp start
  ```

Other commands: `zgp stop`, `zgp status`.

## Using it

- **Normal launch:** open the game as usual. The daemon notices it, applies the
  profile and restarts the game once so it starts with the new values. The game
  runs for about a second with the real device values before that restart.
- **Launch without the restart:**

  ```sh
  sh /data/adb/modules/zgameprops/zgp launch <package>
  ```

  This applies the profile first and then starts the game.

## Limits you should know

- **The change is system-wide while a game is running.** Any app or service that
  starts during that time also sees the profile. Processes that were already
  running keep their old values, because Android caches build fields at startup.
- **One profile at a time.** If two games from different profiles run together,
  the second one only gets its own profile after the first one exits (it is then
  restarted once).
- **`resetprop` leaves a trace.** The modified properties differ from the ones
  loaded at boot (changed serial numbers). A check that inspects the property area
  itself can see that. This module does not hide it.
- **Pick a profile that matches your hardware.** The module changes model, brand,
  manufacturer and device. It does not change the SoC, GPU or board name, so a
  profile from a phone with a different chip set produces a device that cannot
  exist. Add `ro.build.fingerprint=<value>` (or any full property name) to a
  profile in `config.conf` if you want more fields to match.
- **Not tested against any game's anti-cheat.** There is no evidence either way
  on how any specific game treats this. Use at your own risk.

## Changes from 2.x

- Removed the Zygisk module, its native library and the build pipeline.
  The module is now plain shell and needs no compilation.
- Java and native reads now agree; 2.x only changed the Java `Build` fields.
''',
    'config.conf': r'''# zGameProps profiles.
#
# [profile.<name>]
# packages=comma separated package names
# BRAND, DEVICE, MANUFACTURER, MODEL  -> ro.product.brand / device / manufacturer / model
#
# Optional: any full property name is passed through as-is, e.g.
#   ro.build.fingerprint=...
#
# HOW TO PICK A PROFILE
# - Use a profile whose phone has the SAME chip (SoC) as yours. This module changes
#   the model name only; the SoC, GPU and board stay yours. A model that never shipped
#   with your chip is an impossible device and the easiest thing to notice.
# - Every profile has a comment line above it naming the phone and its chip.
# - If you add values, copy them from a real firmware dump of ONE device. Never mix
#   values from different phones, and never guess a fingerprint.
# - To move a game to another profile, cut its package name from one "packages="
#   line and paste it into the profile that matches your chip.
#
# One profile is active at a time, system-wide, while any of its games runs.

# Black Shark 4 (SD870)
[profile.BS4]
packages=com.proximabeta.mf.uamo
BRAND=blackshark
DEVICE=penrose
MANUFACTURER=blackshark
MODEL=SHARK PRS-A0

# POCO F5 (SD7+ Gen 2)
[profile.F5]
packages=com.dts.freefiremax,com.dts.freefireth,com.mobile.legends
BRAND=POCO
DEVICE=marble
MANUFACTURER=Xiaomi
MODEL=23049PCD8G

# Xiaomi 11T Pro (SD888)
[profile.MI11TP]
packages=com.ea.gp.apexlegendsmobilefps,com.levelinfinite.hotta.gp,com.supercell.clashofclans,com.vng.mlbbvn
BRAND=Xiaomi
DEVICE=vili
MANUFACTURER=Xiaomi
MODEL=2107113SI

# Xiaomi 13 Pro (SD8 Gen 2)
[profile.MI13P]
packages=com.levelinfinite.sgameGlobal,com.tencent.tmgp.sgame
BRAND=Xiaomi
DEVICE=nuwa
MANUFACTURER=Xiaomi
MODEL=2210132C

# OnePlus 8 Pro (SD865)
[profile.OP8P]
packages=com.netease.lztgglobal,com.riotgames.league.wildrift,com.riotgames.league.wildrifttw,com.riotgames.league.wildriftvn,com.riotgames.league.teamfighttactics,com.riotgames.league.teamfighttacticstw,com.riotgames.league.teamfighttacticsvn
BRAND=OnePlus
DEVICE=OnePlus8Pro
MANUFACTURER=OnePlus
MODEL=IN2020

# OnePlus 9 Pro (SD888)
[profile.OP9P]
packages=com.epicgames.fortnite,com.epicgames.portal,com.tencent.lolm
BRAND=OnePlus
DEVICE=OnePlus9Pro
MANUFACTURER=OnePlus
MODEL=LE2123

# ROG Phone 6 (SD8+ Gen 1)
[profile.ROG6]
packages=com.ea.gp.fifamobile,com.gameloft.android.ANMP.GloftA9HM,com.madfingergames.legends,com.pearlabyss.blackdesertm.gl,com.pearlabyss.blackdesertm
BRAND=asus
DEVICE=AI2201
MANUFACTURER=asus
MODEL=ASUS_AI2201

# ROG Phone 6D (Dimensity 9000+)
[profile.ROG6D]
packages=com.proxima.dfm
BRAND=asus
DEVICE=AI2203_C
MANUFACTURER=asus
MODEL=ASUS_AI2203_C

# Galaxy S24 Ultra (SM-S928B; Exynos 2400 or SD8 Gen 3 depending on region)
[profile.S24U]
packages=com.blizzard.diablo.immortal,com.pubg.imobile,com.pubg.krmobile,com.rekoo.pubgm,com.tencent.ig,com.tencent.tmgp.pubgmhd,com.vng.pubgmobile
BRAND=samsung
DEVICE=e3q
MANUFACTURER=samsung
MODEL=SM-S928B

# OnePlus 13 family (CPH2747); check the exact model before using
[profile.OP15]
packages=com.activision.callofduty.shooter,com.garena.game.codm,com.tencent.tmgp.kr.codm,com.vng.codmvn
BRAND=OnePlus
DEVICE=OP611FL1
MANUFACTURER=OnePlus
MODEL=CPH2747
''',
    'customize.sh': r'''#!/system/bin/sh
# zGameProps: no Zygisk, no injection. Needs a resetprop binary.
SKIPUNZIP=0

RP=""
[ -x /data/adb/ksu/bin/resetprop ] && RP=/data/adb/ksu/bin/resetprop
if [ -z "$RP" ] && command -v magisk >/dev/null 2>&1 && magisk resetprop ro.build.version.sdk >/dev/null 2>&1; then
    RP="magisk resetprop"
fi
if [ -z "$RP" ]; then
    abort "! No resetprop found. Install KernelSU-Next (or a KSU build that ships resetprop) or Magisk."
fi

if [ -f "$MODPATH/module.prop" ]; then
    sed -i "s|^description=.*|description=No-injection Build property spoof for games (resetprop swap daemon)|" "$MODPATH/module.prop"
fi

ui_print "- zGameProps 3.0.0 (no Zygisk, no injection)"
ui_print "- Property backend: $RP"
ui_print "- Properties are swapped SYSTEM-WIDE only while a target game is running."
ui_print "- A target game is restarted once on each launch so it reads the profile."
ui_print "- KernelSU Jailbreak mode: start it manually after jailbreaking:"
ui_print "    sh /data/adb/modules/zgameprops/zgp start"
ui_print "- Target packages:"
grep '^packages=' "$MODPATH/config.conf" | sed 's/^packages=//' | tr ',' '\n' | \
    while read -r pkg; do
        [ -n "$pkg" ] && ui_print "    * $pkg"
    done
''',
    'daemon.sh': r'''#!/system/bin/sh
# zGameProps daemon.
# Watches for target game processes. While one is running, the matching
# profile is applied to the live property area with resetprop (system-wide).
# When every process of that profile is gone, the stock values are restored.
#
# Nothing is injected into any process. The cost is that the swap is global
# for its duration, and a game must be (re)started after the swap.

MODDIR=$(cd "${0%/*}" && pwd)
CONF="$MODDIR/config.conf"
RUN=${ZGP_RUN:-/data/adb/zgameprops}
LOG="$RUN/daemon.log"
PIDF="$RUN/daemon.pid"
TICK=${ZGP_TICK:-0.5}
GRACE=5   # seconds a game must be gone before its profile is removed
NL="
"
TAB=$(printf '\t')
PS_CMD=${ZGP_PS:-"cat /proc/[0-9]*/cmdline 2>/dev/null | tr '\\0' '\\n'"}

RP=${ZGP_RESETPROP:-}
active=

log() { echo "$(date '+%m-%d %H:%M:%S') $*" >> "$LOG"; }

trim() {
    local s=$1
    s=${s#"${s%%[![:space:]]*}"}
    s=${s%"${s##*[![:space:]]}"}
    REPLY=$s
}

detect_rp() {
    [ -n "$RP" ] && return 0
    if [ -x /data/adb/ksu/bin/resetprop ]; then RP=/data/adb/ksu/bin/resetprop; return 0; fi
    if command -v magisk >/dev/null 2>&1 && magisk resetprop ro.build.version.sdk >/dev/null 2>&1; then
        RP=magisk; return 0
    fi
    RP=
    return 1
}

AM=/system/bin/am
[ -x "$AM" ] || AM=am
CMD=/system/bin/cmd
[ -x "$CMD" ] || CMD=cmd
MONKEY=/system/bin/monkey
[ -x "$MONKEY" ] || MONKEY=monkey

# rp <resetprop args...>
rp() {
    if [ "$RP" = magisk ]; then magisk resetprop "$@"; else "$RP" "$@"; fi
}

# get_prop <name>  -> REPLY (empty if the property does not exist)
get_prop() {
    REPLY=$(rp "$1" 2>/dev/null | head -n 1)
}

# Write pkg.<profile> (one package per line) and prof.<profile> (prop<TAB>value).
parse() {
    rm -f "$RUN"/pkg.* "$RUN"/prof.* 2>/dev/null
    local line raw k v sec=
    while IFS= read -r raw || [ -n "$raw" ]; do
        trim "$raw"; line=$REPLY
        case "$line" in ''|'#'*) continue ;; esac
        case "$line" in
            \[*\]) sec=${line#\[}; sec=${sec%\]}; sec=${sec#profile.}; continue ;;
        esac
        [ -n "$sec" ] || continue
        case "$line" in *=*) ;; *) continue ;; esac
        k=${line%%=*}; v=${line#*=}
        trim "$k"; k=$REPLY
        trim "$v"; v=$REPLY
        case "$k" in
            packages)
                echo "$v" | tr ',' '\n' | while IFS= read -r p; do
                    trim "$p"; [ -n "$REPLY" ] && echo "$REPLY"
                done >> "$RUN/pkg.$sec"
                ;;
            BRAND|DEVICE|MANUFACTURER|MODEL)
                echo "ro.product.$(echo "$k" | tr 'A-Z' 'a-z')$TAB$v" >> "$RUN/prof.$sec"
                ;;
            *.*) echo "$k$TAB$v" >> "$RUN/prof.$sec" ;;
        esac
    done < "$CONF"
}

# Refresh the global $running list: "<newline> name <newline> ..." for exact matching.
scan() {
    running="$NL$(eval "$PS_CMD" 2>/dev/null)$NL"
}

is_running() {
    case "$running" in *"$NL$1$NL"*) return 0 ;; esac
    return 1
}

# profile_for_pkg <pkg> -> REPLY (empty if not a target)
profile_for_pkg() {
    REPLY=
    local f
    for f in "$RUN"/pkg.*; do
        [ -f "$f" ] || continue
        if grep -qx -- "$1" "$f"; then REPLY=${f##*/pkg.}; return 0; fi
    done
}

# apply <profile>: capture stock values (system is stock at this point), then set the profile.
apply() {
    local n=$1 l p v s part pp
    [ -s "$RUN/prof.$n" ] || return 1
    : > "$RUN/stock.$n"
    while IFS= read -r l; do
        [ -n "$l" ] || continue
        p=${l%%"$TAB"*}; v=${l#*"$TAB"}
        get_prop "$p"; echo "$p$TAB${REPLY:--}" >> "$RUN/stock.$n"
        # Keep the per-partition copies consistent when the device defines them.
        case "$p" in
            ro.product.*)
                for part in system vendor odm product; do
                    pp=ro.product.$part.${p#ro.product.}
                    get_prop "$pp"
                    [ -n "$REPLY" ] && echo "$pp$TAB$REPLY" >> "$RUN/stock.$n"
                done ;;
        esac
    done < "$RUN/prof.$n"

    while IFS= read -r l; do
        [ -n "$l" ] || continue
        p=${l%%"$TAB"*}; v=${l#*"$TAB"}
        rp -n "$p" "$v" >/dev/null 2>&1 || log "failed to set $p"
    done < "$RUN/prof.$n"
    # Second pass: per-partition copies that exist on this device.
    while IFS= read -r l; do
        p=${l%%"$TAB"*}
        case "$p" in ro.product.*.*) ;; *) continue ;; esac
        # value of the matching top-level key, e.g. ro.product.system.model <- ro.product.model
        v=$(grep "^ro.product.${p#ro.product.*.}${TAB}" "$RUN/prof.$n" | head -n 1)
        [ -n "$v" ] || continue
        v=${v#*"$TAB"}
        rp -n "$p" "$v" >/dev/null 2>&1 || log "failed to set $p"
    done < "$RUN/stock.$n"

    # Read back every value; roll back if the property area did not take it.
    local ok=1
    while IFS= read -r l; do
        [ -n "$l" ] || continue
        p=${l%%"$TAB"*}; v=${l#*"$TAB"}
        get_prop "$p"
        [ "$REPLY" = "$v" ] || { log "verify failed: $p is '$REPLY'"; ok=; }
    done < "$RUN/prof.$n"
    if [ -z "$ok" ]; then restore "$n"; return 1; fi
    log "applied profile $n"
}

# restore <profile>
restore() {
    local n=$1 l p v
    [ -f "$RUN/stock.$n" ] || return 0
    while IFS= read -r l; do
        [ -n "$l" ] || continue
        p=${l%%"$TAB"*}; v=${l#*"$TAB"}
        if [ "$v" = - ]; then rp --delete "$p" >/dev/null 2>&1; else rp -n "$p" "$v" >/dev/null 2>&1; fi
    done < "$RUN/stock.$n"
    rm -f "$RUN/stock.$n"
    log "restored stock properties (profile $n)"
}

launch_pkg() {
    local pkg=$1 comp
    comp=$("$CMD" package resolve-activity --brief -c android.intent.category.LAUNCHER "$pkg" 2>/dev/null | tail -n 1)
    case "$comp" in
        */*) "$AM" start -n "$comp" >/dev/null 2>&1 ;;
        *)  "$MONKEY" -p "$pkg" -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1 ;;
    esac
}

profile_alive() {
    local n=$1 p
    while IFS= read -r p; do
        [ -n "$p" ] && is_running "$p" && return 0
    done < "$RUN/pkg.$n"
    return 1
}

cleanup() {
    [ -n "$active" ] && restore "$active"
    rm -f "$PIDF"
    exit 0
}

main() {
    mkdir -p "$RUN"
    if [ -f "$PIDF" ] && kill -0 "$(cat "$PIDF" 2>/dev/null)" 2>/dev/null; then
        log "another daemon is already running"; exit 0
    fi
    echo $$ > "$PIDF"
    detect_rp || { log "no resetprop available"; rm -f "$PIDF"; exit 1; }
    parse
    # If a previous daemon was killed while a profile was active, undo it now.
    for f in "$RUN"/stock.*; do
        [ -f "$f" ] || continue
        restore "${f##*/stock.}"
    done
    log "daemon started ($(ls "$RUN"/pkg.* 2>/dev/null | wc -l) profiles)"

    trap 'cleanup' INT TERM
    trap ':' USR1
    local n want p hold=0 last_alive=0
    : > "$RUN/allpkgs"
    cat "$RUN"/pkg.* 2>/dev/null >> "$RUN/allpkgs"
    while :; do
        scan
        # Launch request from "zgp launch <pkg>": apply now, then wait for the game.
        if [ -f "$RUN/request" ]; then
            want=$(cat "$RUN/request")
            if [ -z "$active" ]; then
                apply "$want" && active=$want
                [ -n "$active" ] && last_alive=$(date +%s)
            fi
            if [ "$active" = "$want" ]; then
                hold=$(( $(date +%s) + 30 ))
                echo "$want" > "$RUN/applied"
            else
                echo "busy" > "$RUN/applied"
            fi
        fi
        if [ -n "$active" ]; then
            if profile_alive "$active"; then
                hold=0
                last_alive=$(date +%s)
            elif [ "$(date +%s)" -ge "$((last_alive + GRACE))" ] && [ "$(date +%s)" -ge "$hold" ]; then
                restore "$active"
                active=
            fi
        fi
        if [ -z "$active" ] && [ -s "$RUN/allpkgs" ]; then
            want=
            while IFS= read -r p; do
                if is_running "$p"; then
                    profile_for_pkg "$p"
                    [ -s "$RUN/prof.$REPLY" ] && { want=$REPLY; break; }
                fi
            done < "$RUN/allpkgs"
            if [ -n "$want" ] && apply "$want"; then
                active=$want
                last_alive=$(date +%s)
                while IFS= read -r p; do
                    is_running "$p" || continue
                    "$AM" force-stop "$p" >/dev/null 2>&1
                    log "restarting $p with profile $active"
                    sleep 1
                    launch_pkg "$p"
                done < "$RUN/pkg.$active"
                # Wait for the relaunched game to be seen running. While waiting, the
                # profile is held even if the old process lingers or has not started yet.
                n=0
                while ! profile_alive "$active" || [ "$n" -lt 3 ]; do
                    n=$((n + 1))
                    if [ "$n" -ge 40 ]; then
                        log "game did not come back, rolling back"
                        restore "$active"; active=
                        break
                    fi
                    sleep 1
                    scan
                done
            fi
        fi
        sleep "$TICK" 2>/dev/null || sleep 1
    done
}

main
''',
    'module.prop': r'''id=zgameprops
name=zGameProps
version=3.0.0
versionCode=16
author=flixztried
description=No-injection Build property spoof for games (resetprop swap daemon)
''',
    'service.sh': r'''#!/system/bin/sh
# Started by the root manager on boot (not in KernelSU Jailbreak mode).
MODDIR=$(cd "${0%/*}" && pwd)
nohup sh "$MODDIR/daemon.sh" >/dev/null 2>&1 &
''',
    'zgp': r'''#!/system/bin/sh
# zGameProps control script. Needed in KernelSU Jailbreak mode, where boot
# scripts do not run. Usage (from a root shell):
#   sh /data/adb/modules/zgameprops/zgp start | stop | status | launch <package>
MODDIR=$(cd "${0%/*}" && pwd)
AM=/system/bin/am; [ -x "$AM" ] || AM=am
MONKEY=/system/bin/monkey; [ -x "$MONKEY" ] || MONKEY=monkey
RUN=${ZGP_RUN:-/data/adb/zgameprops}

is_up() { [ -f "$RUN/daemon.pid" ] && kill -0 "$(cat "$RUN/daemon.pid")" 2>/dev/null; }

case "$1" in
    start)
        if is_up; then echo "zGameProps: already running"; exit 0; fi
        mkdir -p "$RUN"
        nohup sh "$MODDIR/daemon.sh" >/dev/null 2>&1 &
        sleep 2
        is_up && echo "zGameProps: daemon started" || { echo "zGameProps: failed to start, see $RUN/daemon.log"; exit 1; }
        ;;
    stop)
        if is_up; then kill "$(cat "$RUN/daemon.pid")"; echo "zGameProps: stopped, stock properties restored"; else echo "zGameProps: not running"; fi
        ;;
    status)
        if is_up; then
            echo "zGameProps: running (pid $(cat "$RUN/daemon.pid"))"
            tail -n 5 "$RUN/daemon.log" 2>/dev/null
        else echo "zGameProps: not running"; fi
        ;;
    launch)
        # Apply the profile BEFORE the game process exists, so no restart is needed.
        pkg=$2
        prof=
        for f in "$RUN"/pkg.*; do
            [ -f "$f" ] && grep -qx -- "$pkg" "$f" && prof=${f##*/pkg.}
        done
        if [ -z "$prof" ]; then echo "zGameProps: $pkg is not in config.conf (or the daemon has never run)"; exit 1; fi
        if ! is_up; then sh "$MODDIR/zgp" start >/dev/null else exit 1; fi
        if [ -n "$(pidof "$pkg")" ]; then "$AM" force-stop "$pkg"; sleep 1; fi
        kill -USR1 "$(cat "$RUN/daemon.pid")" 2>/dev/null
        echo "$prof" > "$RUN/request"
        n=0
        while [ ! -f "$RUN/applied" ] && [ "$n" -lt 40 ]; do n=$((n + 1)); sleep 0.25; done
        if [ "$(cat "$RUN/applied" 2>/dev/null)" != "$prof" ]; then echo "zGameProps: could not apply profile $prof"; rm -f "$RUN/request"; exit 1; fi
        rm -f "$RUN/request" "$RUN/applied"
        "$MONKEY" -p "$pkg" -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1
        echo "zGameProps: launched $pkg with profile $prof"
        ;;
    *) echo "usage: zgp start|stop|status|launch <package>"; exit 1 ;;
esac
''',
    'META-INF/com/google/android/update-binary': r'''#!/sbin/sh
#################
# Initialization
#################
umask 022
ui_print() { echo "$1"; }
require_new_magisk() { ui_print "*******************************"; ui_print " Please install Magisk v20.4+! "; ui_print "*******************************"; exit 1; }
##############
# Environment
##############
OUTFD=$2
ZIPFILE=$3
mount /data 2>/dev/null
[ -f /data/adb/magisk/util_functions.sh ] || require_new_magisk
. /data/adb/magisk/util_functions.sh
[ $MAGISK_VER_CODE -lt 20400 ] && require_new_magisk
install_module
exit 0
''',
    'META-INF/com/google/android/updater-script': r'''#MAGISK
'''
}

def main():
    check = "--check" in sys.argv[1:]
    if not ({"module.prop", "config.conf"} & set(os.listdir(ROOT))) and "--force" not in sys.argv[1:]:
        sys.exit("This does not look like the zGameProps repo root (no module.prop or config.conf). "
                 "cd into the repo first, or pass --force.")
    for name in LEGACY:
        p = os.path.join(ROOT, name)
        if os.path.lexists(p):
            print("remove  " + name)
            if not check:
                os.remove(p)
    for name, content in sorted(FILES.items()):
        if name == "config.conf" and os.path.exists(os.path.join(ROOT, name)):
            print("keep    config.conf (existing profiles left untouched)")
            continue
        p = os.path.join(ROOT, name)
        os.makedirs(os.path.dirname(p), exist_ok=True)
        print("write   " + name)
        if not check:
            with open(p, "w", encoding="utf-8", newline="\n") as f:
                f.write(content)
    for name in ("daemon.sh", "zgp", "service.sh", "customize.sh",
                 "META-INF/com/google/android/update-binary"):
        p = os.path.join(ROOT, name)
        if os.path.exists(p) and not check:
            os.chmod(p, os.stat(p).st_mode | stat.S_IXUSR | stat.S_IXGRP | stat.S_IXOTH)
    if not check:
        print("Done. Zip the repository root to get the installable module:")
        print("  cd <repo> && zip -r zGameProps.zip module.prop customize.sh service.sh "
              "daemon.sh zgp config.conf META-INF README.md")

main()
ZGP_PATCH_EOF
