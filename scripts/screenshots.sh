#!/bin/zsh
# App Store screenshots of Vagoo, in Italian, on invented data (Vagoo/Preview/ScreenshotMode.swift). It builds the
# app, runs it on the simulators below and saves the pictures for App Store Connect, titled and in their bezel, in
# Images/Screenshots/<device>.
# Usage: scripts/screenshots.sh [pro] [open]    (both by default; open: the iPhone Duo, unfolded)
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BUNDLE="com.francescoparadis.Rail"
BUILD="${TMPDIR:-/tmp}/vagoo-screenshots"
IPHONE="Screenshots"             # an iPhone 18 Pro
DUO="[Francesco] iPhone Duo"
export BEZELS="$HOME/Library/Caches/vagoo-bezels"
DEVICES=($argv); (( $#DEVICES )) || DEVICES=(pro open)

# scene | line 1 | line 2 (the wide pictures have both on one); a part between *stars* is New York italic
phone=(
    "1|Mai più|*sorprese*"
    "2|Tutto sotto|*controllo*"
    "3|Importa tutto|dalle *mail*"
    "4|Fai una ricerca|*intelligente*"
    "5|Tieni sott’occhio|l’intera *stazione*"
    "6|Aggiungi gli|*abbonamenti*"
    "7|*Profilo,*|tutto tuo!"
)
# opened out, the list always has a journey beside it
duo=("8${phone[1]#1}" $phone[2] "10${phone[3]#3}" $phone[4,7])

# Apple's bezels (Apple Design Resources), downloaded the first time: their licence allows them in marketing
# images, not in a public repository.
fetch_bezel() {    # <dmg> <path in the dmg> <saved name>
    [[ -f "$BEZELS/$3" ]] && return
    local work=$(mktemp -d)
    curl -sfL -o "$work/bezel.dmg" "https://devimages-cdn.apple.com/design/resources/download/$1"
    mkdir "$work/mount"
    # "yes" accepts the licence; fed in rather than piped, so pipefail does not trip on it
    hdiutil attach -nobrowse -readonly -mountpoint "$work/mount" "$work/bezel.dmg" < <(yes) >/dev/null 2>&1
    mkdir -p "$BEZELS"
    cp "$work/mount/$2" "$BEZELS/$3"
    hdiutil detach "$work/mount" >/dev/null 2>&1
}
fetch_bezel "Bezel-iPhone-18.dmg" "PNG/iPhone 18 Pro/iPhone 18 Pro - Silver - Portrait.png" "iPhone 18 Pro - Silver.png"
fetch_bezel "Bezel-iPhone-Duo.dmg" "PNG/iPhone Duo - Star White - Inner Open Landscape.png" "iPhone Duo Open - Star White.png"
fetch_bezel "Bezel-iPhone-Duo.dmg" "PNG/iPhone Duo - Night Sky - Inner Open Landscape.png" "iPhone Duo Open - Night Sky.png"

mkdir -p "$BUILD"
cd "$ROOT"
swiftc -O scripts/thumbnail.swift -o "$BUILD/thumbnail" &
swiftc scripts/press.swift -o "$BUILD/press" &
xcodebuild -project Vagoo.xcodeproj -scheme Vagoo -configuration Debug ONLY_ACTIVE_ARCH=YES ARCHS=arm64 -quiet \
    -destination "generic/platform=iOS Simulator" -derivedDataPath "$BUILD/ios" build 2>&1 | grep ": error:" || true
wait

simulator() {    # <name> <device> <scene lines…>
    local name="$1" device="$2" udid line scene clock n=0 display=(); shift 2
    udid=$(xcrun simctl list devices available | grep -F "    $name (" | grep -oE '[0-9A-F-]{36}' | head -1)
    [[ -n "$udid" ]] || { echo "No simulator called $name"; return 1; }
    local own="$BUILD/$device"; mkdir -p "$own" "$ROOT/Images/Screenshots/$device"
    settings() { xcrun simctl spawn "$udid" defaults "$@"; }
    restart() { sleep 1; xcrun simctl shutdown "$udid"; xcrun simctl boot "$udid"; xcrun simctl bootstatus "$udid" -b >/dev/null; }
    xcrun simctl boot "$udid" 2>/dev/null || true
    xcrun simctl bootstatus "$udid" -b >/dev/null
    # An English region, so the status bar reads 9:41 rather than 09:41
    settings export -g - > "$own/settings.plist"
    settings delete -g AppleICUForce24HourTime 2>/dev/null || true
    settings write -g AppleLocale en_US
    settings export -g - | cmp -s - "$own/settings.plist" || restart
    local look=$(xcrun simctl ui "$udid" appearance)
    xcrun simctl ui "$udid" appearance light
    # Every permission, so no question covers a screen
    xcrun simctl install "$udid" "$BUILD/ios/Build/Products/Debug-iphonesimulator/Vagoo.app"
    xcrun simctl privacy "$udid" grant all "$BUNDLE" 2>/dev/null || true
    # The Duo, opened: its large display is the third.
    if [[ $device == "iPhone Duo/Open" ]]; then
        open -g "devices://device/open?id=$udid"
        "$BUILD/press" "$name" Open 90
        display=(--display=3)
    fi
    status() {
        xcrun simctl status_bar "$udid" override --time "$1" --dataNetwork wifi --wifiMode active --wifiBars 3 \
            --cellularMode active --cellularBars 4 --batteryState discharging --batteryLevel 100
    }
    launch() {
        xcrun simctl launch --terminate-running-process "$udid" "$BUNDLE" -rail-screenshot "$1" \
            -AppleLanguages "(it)" -AppleLocale it_IT >/dev/null
    }
    # The first launch after an install is slow: once for nothing.
    launch 1; sleep 12
    for line in "$@"; do
        n=$((n + 1)); scene="${line%%|*}"
        launch "$scene"
        # The journeys (2, 10) and the board (5) are timed from now, so their status bar tells the real time. The
        # journeys also wait for their tracks, the board for its live departures.
        if [[ $scene == (2|5|10) ]]; then clock=$(date +%-H:%M); else clock="9:41"; fi
        status "$clock"
        case $scene in 2) sleep 25 ;; 8|10) sleep 45 ;; 5) sleep 14 ;; *) sleep 15 ;; esac
        # An account's alert asks for its password now and then, sometimes one over another.
        [[ $device == "iPhone Duo"* ]] && while "$BUILD/press" "$name" "Not Now" 0 >/dev/null || "$BUILD/press" "$name" "Non ora" 0 >/dev/null; do sleep 1; done
        xcrun simctl io "$udid" screenshot $display "$own/$n.png" >/dev/null 2>&1
        local parts=("${(@s:|:)line}")
        "$BUILD/thumbnail" "$device" "$own/$n.png" "$ROOT/Images/Screenshots/$device/$n.png" "$parts[2]" "$parts[3]" >/dev/null
    done
    xcrun simctl terminate "$udid" "$BUNDLE" 2>/dev/null || true
    xcrun simctl status_bar "$udid" clear
    xcrun simctl ui "$udid" appearance "$look"
    # My own simulator goes back as it was; "Screenshots" is there for this.
    if [[ $name != "$IPHONE" ]]; then
        "$BUILD/press" "$name" Closed || true
        settings import -g - < "$own/settings.plist"
        sleep 1; xcrun simctl shutdown "$udid"
    fi
    echo "$device done"
}

(( $DEVICES[(I)pro] )) && simulator "$IPHONE" "iPhone Pro" "$phone[@]" &
(( $DEVICES[(I)open] )) && simulator "$DUO" "iPhone Duo/Open" "$duo[@]" &
wait
