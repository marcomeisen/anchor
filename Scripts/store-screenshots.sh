#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."
output="${ANCHORIT_RELEASE_OUTPUT:-$PWD/build/release}"
mkdir -p "$output"
output="$(cd "$output" && pwd)"
images="$output/Screenshots"
work="$(mktemp -d "$output/screenshots.XXXXXX")"
project=(-project Anchor.xcodeproj -scheme Anchor)
bundle_id=com.marcomeisen.Anchor
simulator=
trap 'if [[ -n "$simulator" ]]; then xcrun simctl shutdown "$simulator" 2>/dev/null || true; xcrun simctl delete "$simulator"; fi' EXIT

build() {
    if ! xcodebuild "${project[@]}" "$@" > "$work/xcodebuild.log" 2>&1; then
        tail -45 "$work/xcodebuild.log" >&2
        return 1
    fi
}

capture_simulator() {
    local device="$1" type="$2" language locale section screen layout name
    simulator="$(xcrun simctl create "Anchorit Store $device" "$type" "${ANCHORIT_SIMULATOR_RUNTIME:-com.apple.CoreSimulator.SimRuntime.iOS-26-5}")"
    xcrun simctl boot "$simulator"
    xcrun simctl bootstatus "$simulator" -b
    xcrun simctl ui "$simulator" appearance light
    xcrun simctl status_bar "$simulator" override --time '9:41' --dataNetwork wifi --wifiMode active \
        --wifiBars 3 --cellularMode active --cellularBars 4 --batteryState discharging --batteryLevel 100
    xcrun simctl install "$simulator" "$output/DerivedData/Screenshots-iOS/Build/Products/Debug-iphonesimulator/Anchorit.app"

    for language in de en; do
        locale=de_DE
        if [[ "$language" == en ]]; then locale=en_US; fi
        mkdir -p "$images/$language"
        for section in '1-heute today byDay' '2-woche week byDay' '3-woche-anker week byAnchor' \
                       '4-setzen setzen byDay' '5-rueckblick review byDay' '6-archiv archive byDay'; do
            read -r name screen layout <<< "$section"
            xcrun simctl launch --terminate-running-process "$simulator" "$bundle_id" \
                -AnchoritUITest -AnchoritDemoData -AnchoritTab "$screen" -weekLayout "$layout" \
                -AppleLanguages "($language)" -AppleLocale "$locale"
            sleep 5
            xcrun simctl io "$simulator" screenshot "$work/screen.png"
            sips -s format jpeg "$work/screen.png" --out "$images/$language/$device-$name.jpg" >/dev/null
        done
    done
    xcrun simctl shutdown "$simulator"
    xcrun simctl delete "$simulator"
    simulator=
}

case "${1:-}" in
    ios|iphone|ipad)
        build -destination 'generic/platform=iOS Simulator' -derivedDataPath "$output/DerivedData/Screenshots-iOS" \
            ARCHS=arm64 CODE_SIGNING_ALLOWED=NO build
        if [[ "$1" != ipad ]]; then capture_simulator iphone com.apple.CoreSimulator.SimDeviceType.iPhone-17-Pro-Max; fi
        if [[ "$1" != iphone ]]; then capture_simulator ipad com.apple.CoreSimulator.SimDeviceType.iPad-Pro-13-inch-M5-12GB; fi
        ;;
    mac)
        derived="$output/DerivedData/Screenshots-macOS"
        build -destination 'platform=macOS' -derivedDataPath "$derived" CODE_SIGNING_ALLOWED=NO build
        executable="$derived/Build/Products/Debug/Anchorit.app/Contents/MacOS/Anchorit"
        for language in de en; do
            locale=de_DE
            if [[ "$language" == en ]]; then locale=en_US; fi
            mkdir -p "$images/$language"
            for section in '1-heute today byDay' '2-raster week byDay' '3-woche-anker week byAnchor' '4-archiv archive byDay'; do
                read -r name screen layout <<< "$section"
                destination="$images/$language/mac-$name.jpg"
                staged="$work/mac-$language-$name.jpg"
                ruby -rtimeout -e '
                  ENV["ANCHORIT_STORE_SCREENSHOT_PATH"] = ARGV.shift
                  pid = Process.spawn(*ARGV)
                  begin
                    Timeout.timeout(20) { Process.wait(pid) }
                  rescue Timeout::Error
                    Process.kill("TERM", pid) rescue Errno::ESRCH
                    Process.wait(pid)
                    abort "Anchorit hat im Aufnahmemodus kein Fenster geöffnet."
                  end
                  exit($?.exitstatus || 1)
                ' "$staged" "$executable" -AnchoritUITest -AnchoritDemoData -AnchoritTab "$screen" \
                    -weekLayout "$layout" -sidebarVisible YES -AppleLanguages "($language)" -AppleLocale "$locale"
                if [[ ! -s "$staged" ]]; then echo "Keine Mac-Aufnahme für $language/$name." >&2; exit 1; fi
                mv "$staged" "$destination"
            done
        done
        ;;
    *)
        echo 'Aufruf: bash Scripts/store-screenshots.sh ios|iphone|ipad|mac' >&2
        exit 2
        ;;
esac

echo "Bildschirmfotos: $images"
