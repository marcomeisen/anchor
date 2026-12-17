#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."

usage() {
    echo 'Aufruf: bash Scripts/store-screenshots.sh all|ios|iphone|iphone-large|ipad|mac'
    echo 'all: 44 neue Aufnahmen (Deutsch/Englisch, iPhone, großes iPhone, iPad und Mac).'
    echo 'Einzelgeräte erzeugen nur Vorschau-Teilsätze; für die Verteilung all oder ios + mac verwenden.'
}

selection="${1:-}"
case "$selection" in
    all|ios|iphone|iphone-large|ipad|mac) ;;
    -h|--help) usage; exit 0 ;;
    *) usage >&2; exit 2 ;;
esac
if [[ "$#" != 1 ]]; then usage >&2; exit 2; fi
if [[ "$(uname -s)" != Darwin ]]; then
    echo 'Echte App-Aufnahmen benötigen macOS mit Xcode. Es wurden keine Bilder erzeugt oder ersetzt.' >&2
    exit 1
fi
for tool in xcodebuild xcrun sips ruby git plutil swift; do
    if ! command -v "$tool" >/dev/null 2>&1; then
        echo "Für die Bildschirmfotos fehlt: $tool." >&2
        exit 1
    fi
done
if ! xcodebuild -version >/dev/null 2>&1; then
    echo 'Vollständiges Xcode aktivieren und einmal öffnen, bevor Bildschirmfotos aufgenommen werden.' >&2
    exit 1
fi

output="${ANCHORIT_RELEASE_OUTPUT:-$PWD/build/release}"
mkdir -p "$output"
output="$(cd "$output" && pwd)"
published_images="$output/Screenshots"
work="$(mktemp -d "$output/screenshots.XXXXXX")"
# Erst nach einem vollständigen Aufnahmesatz werden Bilder und Manifest übernommen.
# Die Bild-Hashes lassen auch eine unterbrochene Übernahme zuverlässig erkennen.
images="$work/Screenshots"
mkdir -p "$images/de" "$images/en"
project=(-project Anchor.xcodeproj -scheme Anchor)
bundle_id=com.marcomeisen.Anchor
simulator=
cleanup() {
    local status="$?"
    trap - EXIT
    if [[ -n "$simulator" ]]; then
        xcrun simctl shutdown "$simulator" 2>/dev/null || true
        xcrun simctl delete "$simulator" 2>/dev/null || true
    fi
    exit "$status"
}
trap cleanup EXIT

source_fingerprint() {
    ruby -rdigest -ropen3 -e '
      paths, error, status = Open3.capture3("git", "ls-files", "--cached", "--others", "--exclude-standard", "-z", "--",
                                           "Anchor", "Anchor.xcodeproj", "Scripts/store-screenshots.sh",
                                           "Scripts/frame-screenshots.swift")
      abort error unless status.success?
      digest = Digest::SHA256.new
      paths.split("\0").uniq.sort.select { |path| File.file?(path) }.each do |path|
        digest.update("#{path}\0#{Digest::SHA256.file(path).hexdigest}\n")
      end
      puts digest.hexdigest
    '
}
source_commit="$(git rev-parse HEAD)"
source_fingerprint_before="$(source_fingerprint)"
capture_day="$(date +%F)"

# Die Überschrift über jedem Bild — die Geschichte in Reihenfolge: setzen, heute, Woche,
# Rückblick, nach Anker, Archiv. Auf dem Mac ohne Setzen und Rückblick (Blätter, kein Fenster).
caption() {
    local language="$1" name="$2"
    case "$language/$name" in
        de/1-setzen)      echo 'Höchstens vier Dinge, die diese Woche zählen.' ;;
        de/2-heute)       echo 'Dein Tag, verankert in deiner Woche.' ;;
        de/3-woche|de/1-raster) echo 'Die ganze Woche auf einem Blatt.' ;;
        de/4-rueckblick)  echo 'Am Sonntag entscheidest du, was gehalten hat.' ;;
        de/5-woche-anker|de/3-woche-anker) echo 'Aufgaben, geordnet nach dem, was zählt.' ;;
        de/6-archiv|de/4-archiv) echo 'Dein Jahr in Wochen.' ;;
        en/1-setzen)      echo 'Up to four things that matter this week.' ;;
        en/2-heute)       echo 'Your day, anchored in your week.' ;;
        en/3-woche|en/1-raster) echo 'Your whole week on one page.' ;;
        en/4-rueckblick)  echo 'On Sunday, you decide what held.' ;;
        en/5-woche-anker|en/3-woche-anker) echo 'Tasks, grouped by what matters.' ;;
        en/6-archiv|en/4-archiv) echo 'Your year in weeks.' ;;
        *) echo "Keine Überschrift für $language/$name." >&2; return 1 ;;
    esac
}

# Rohaufnahme → Store-Bild mit Überschrift, gleiche Pixelgröße, JPEG ohne Alphakanal.
frame() {
    local raw="$1" target="$2" language="$3" name="$4" text
    text="$(caption "$language" "$name")"
    swift Scripts/frame-screenshots.swift "$raw" "$target" "$text"
}

build() {
    local platform="$1"
    shift
    if ! xcodebuild "${project[@]}" "$@" > "$work/xcodebuild-$platform.log" 2>&1; then
        tail -45 "$work/xcodebuild-$platform.log" >&2
        return 1
    fi
}

prepare_simulators() {
    local minimum_ios
    minimum_ios="$(ruby -e 'puts File.read("Anchor.xcodeproj/project.pbxproj")[/IPHONEOS_DEPLOYMENT_TARGET = ([^;]+);/, 1]')"
    xcrun simctl list runtimes -j > "$work/runtimes.json"
    runtime="$(ruby -rjson -e '
      rows = JSON.parse(File.read(ARGV[0])).fetch("runtimes")
      requested = ENV["ANCHORIT_SIMULATOR_RUNTIME"]
      minimum = ARGV[1].split(".").map(&:to_i)
      available = rows.select do |row|
        row["isAvailable"] && row["identifier"].include?(".iOS-") &&
          (row.fetch("version").split(".").map(&:to_i) <=> minimum) >= 0
      end
      chosen = if requested && !requested.empty?
        available.find { |row| row["identifier"] == requested }
      else
        available.max_by { |row| row.fetch("version").split(".").map(&:to_i) }
      end
      abort "Kein verfügbarer iOS-Simulator ab #{ARGV[1]}. Runtime in Xcode → Settings → Components installieren." unless chosen
      puts chosen.fetch("identifier")
    ' "$work/runtimes.json" "$minimum_ios")"
    xcrun simctl list devicetypes -j > "$work/devicetypes.json"
    ruby -rjson -e '
      present = JSON.parse(File.read(ARGV.shift)).fetch("devicetypes").map { |row| row.fetch("identifier") }
      missing = ARGV - present
      abort "Simulator-Gerätetyp fehlt: #{missing.join(", ")}. Xcode aktualisieren." unless missing.empty?
    ' "$work/devicetypes.json" "${simulator_types[@]}"
}

capture_simulator() {
    local device="$1" type="$2" language locale section screen layout name sidebar
    local settle_seconds=40
    simulator="$(xcrun simctl create "Anchorit Store $device" "$type" "$runtime")"
    xcrun simctl boot "$simulator"
    xcrun simctl bootstatus "$simulator" -b
    xcrun simctl ui "$simulator" appearance light
    xcrun simctl status_bar "$simulator" override --time '9:41' --dataNetwork wifi --wifiMode active \
        --wifiBars 3 --cellularMode active --cellularBars 4 --batteryState discharging --batteryLevel 100
    xcrun simctl install "$simulator" "$output/DerivedData/Screenshots-iOS/Build/Products/Debug-iphonesimulator/Anchorit.app"

    for language in de en; do
        locale=de_DE
        if [[ "$language" == en ]]; then locale=en_US; fi
        for section in '1-setzen setzen byDay' '2-heute today byDay' '3-woche week byDay' \
                       '4-rueckblick review byDay' '5-woche-anker week byAnchor' '6-archiv archive byDay'; do
            read -r name screen layout <<< "$section"
            sidebar=YES
            # Im iPad-Hochformat brauchen die Wochenansichten die volle Breite.
            if [[ "$device" == ipad && "$screen" != today && "$screen" != archive ]]; then sidebar=NO; fi
            xcrun simctl launch --terminate-running-process "$simulator" "$bundle_id" \
                -AnchoritUITest -AnchoritDemoData -AnchoritTab "$screen" -weekLayout "$layout" -sidebarVisible "$sidebar" \
                -AppleLanguages "($language)" -AppleLocale "$locale" -appearanceMode light
            # Frische Simulatoren können nach dem ersten Start Systemhinweise einblenden.
            sleep "$settle_seconds"
            settle_seconds=5
            # Ein langsamer Start zeigt nach der Wartezeit manchmal noch die leere Startfläche. Sie
            # komprimiert auf einen Bruchteil einer echten Ansicht; dann warten und neu aufnehmen.
            for attempt in 1 2 3 4 5 6; do
                xcrun simctl io "$simulator" screenshot "$work/screen.png"
                pixels=$(sips -g pixelWidth -g pixelHeight "$work/screen.png" | awk '/pixel/ { product = product ? product * $2 : $2 } END { print product }')
                if (( $(stat -f %z "$work/screen.png") * 100 >= pixels * 3 )); then break; fi
                if (( attempt == 6 )); then echo "Leere Aufnahme: $language/$device-$name" >&2; exit 1; fi
                sleep 5
            done
            frame "$work/screen.png" "$images/$language/$device-$name.jpg" "$language" "$name"
            echo "Aufgenommen: $language/$device-$name.jpg"
        done
    done
    xcrun simctl shutdown "$simulator"
    xcrun simctl delete "$simulator"
    simulator=
}

capture_mac() {
    local derived executable language locale section name screen layout sidebar staged
    derived="$output/DerivedData/Screenshots-macOS"
    build macOS -destination 'platform=macOS' -derivedDataPath "$derived" -configuration Debug CODE_SIGNING_ALLOWED=NO build
    mac_info="$derived/Build/Products/Debug/Anchorit.app/Contents/Info.plist"
    executable="$derived/Build/Products/Debug/Anchorit.app/Contents/MacOS/Anchorit"
    for language in de en; do
        locale=de_DE
        if [[ "$language" == en ]]; then locale=en_US; fi
        # Ohne Seitenleiste passt im Raster auch die letzte Spalte ins Store-Format.
        for section in '1-raster week byDay NO' '2-heute today byDay YES' \
                       '3-woche-anker week byAnchor YES' '4-archiv archive byDay YES'; do
            read -r name screen layout sidebar <<< "$section"
            staged="$work/mac-raw-$language-$name.jpg"
            ruby -rtimeout -e '
              ENV["ANCHORIT_STORE_SCREENSHOT_PATH"] = ARGV.shift
              pid = Process.spawn(*ARGV)
              begin
                Timeout.timeout(25) { Process.wait(pid) }
              rescue Timeout::Error
                Process.kill("TERM", pid) rescue Errno::ESRCH
                Process.wait(pid)
                abort "Anchorit hat im Aufnahmemodus kein Fenster geöffnet."
              end
              exit($?.exitstatus || 1)
            ' "$staged" "$executable" -AnchoritUITest -AnchoritDemoData -AnchoritTab "$screen" \
                -weekLayout "$layout" -sidebarVisible "$sidebar" -AppleLanguages "($language)" -AppleLocale "$locale" -appearanceMode light
            if [[ ! -s "$staged" ]]; then echo "Keine Mac-Aufnahme für $language/$name." >&2; exit 1; fi
            frame "$staged" "$images/$language/mac-$name.jpg" "$language" "$name"
            echo "Aufgenommen: $language/mac-$name.jpg"
        done
    done
}

write_manifest() {
    local platform="$1" manifest_name="$2" info="$3" devices="$4" version build_number
    version="$(plutil -extract CFBundleShortVersionString raw -o - "$info")"
    build_number="$(plutil -extract CFBundleVersion raw -o - "$info")"
    ruby -rjson -rdigest -ropen3 -rtime -e '
      root, name, platform, source_commit, source_fingerprint, version, build, devices = ARGV
      specifications = {
        "iphone" => [[1206, 2622]], "iphone-large" => [[1320, 2868]],
        "ipad" => [[2064, 2752]], "mac" => [[1440, 900], [2880, 1800]]
      }
      files = %w[de en].flat_map do |locale|
        devices.split(",").flat_map do |device|
          suffixes = device == "mac" ? %w[1-raster 2-heute 3-woche-anker 4-archiv] :
            %w[1-setzen 2-heute 3-woche 4-rueckblick 5-woche-anker 6-archiv]
          suffixes.map do |suffix|
            relative = "#{locale}/#{device}-#{suffix}.jpg"
            path = File.join(root, relative)
            abort "Aufnahme fehlt: #{relative}" unless File.file?(path) && File.size?(path)
            properties, error, status = Open3.capture3("sips", "-g", "pixelWidth", "-g", "pixelHeight", "-g", "hasAlpha", path)
            abort "#{relative}: #{error}" unless status.success?
            size = %w[pixelWidth pixelHeight].map { |key| properties[/#{key}: (\d+)/, 1].to_i }
            unless specifications.fetch(device).include?(size) && properties.include?("hasAlpha: no")
              abort "#{relative}: #{size.join(" × ")} oder Alphakanal passt nicht zum Store-Format."
            end
            { "path" => relative, "sha256" => Digest::SHA256.file(path).hexdigest,
              "width" => size[0], "height" => size[1] }
          end
        end
      end
      manifest = { "formatVersion" => 1, "platform" => platform, "sourceCommit" => source_commit,
                   "sourceFingerprint" => source_fingerprint, "version" => version, "build" => build,
                   "capturedAt" => Time.now.utc.iso8601, "files" => files }
      File.write(File.join(root, name), JSON.pretty_generate(manifest) + "\n")
    ' "$images" "$manifest_name" "$platform" "$source_commit" "$source_fingerprint_before" "$version" "$build_number" "$devices"
}

publish_manifest() {
    local name="$1" relative target
    mkdir -p "$published_images/de" "$published_images/en"
    while IFS= read -r relative; do
        target="$published_images/$relative"
        cp "$images/$relative" "$target.tmp"
        mv -f "$target.tmp" "$target"
    done < <(ruby -rjson -e 'puts JSON.parse(File.read(ARGV[0])).fetch("files").map { |file| file.fetch("path") }' "$images/$name")
    # Das Manifest wird zuletzt atomar übernommen; Prüfer verifizieren jeden Bild-Hash.
    cp "$images/$name" "$published_images/$name.tmp"
    mv -f "$published_images/$name.tmp" "$published_images/$name"
}

simulator_devices=()
simulator_types=()
if [[ "$selection" == all || "$selection" == ios || "$selection" == iphone ]]; then
    simulator_devices+=(iphone)
    simulator_types+=(com.apple.CoreSimulator.SimDeviceType.iPhone-17-Pro)
fi
if [[ "$selection" == all || "$selection" == ios || "$selection" == iphone-large ]]; then
    simulator_devices+=(iphone-large)
    simulator_types+=(com.apple.CoreSimulator.SimDeviceType.iPhone-17-Pro-Max)
fi
if [[ "$selection" == all || "$selection" == ios || "$selection" == ipad ]]; then
    simulator_devices+=(ipad)
    simulator_types+=(com.apple.CoreSimulator.SimDeviceType.iPad-Pro-13-inch-M5-12GB)
fi
if [[ "$selection" != mac ]]; then
    prepare_simulators
    build iOS -destination 'generic/platform=iOS Simulator' -derivedDataPath "$output/DerivedData/Screenshots-iOS" \
        -configuration Debug ARCHS="$(uname -m)" CODE_SIGNING_ALLOWED=NO build
    ios_info="$output/DerivedData/Screenshots-iOS/Build/Products/Debug-iphonesimulator/Anchorit.app/Info.plist"
    for ((index=0; index<${#simulator_devices[@]}; index++)); do
        capture_simulator "${simulator_devices[$index]}" "${simulator_types[$index]}"
    done
fi
if [[ "$selection" == all || "$selection" == mac ]]; then capture_mac; fi

if [[ "$(source_fingerprint)" != "$source_fingerprint_before" || "$(date +%F)" != "$capture_day" ]]; then
    echo 'Quellstand oder Kalendertag hat sich während der Aufnahmen geändert. Bitte den vollständigen Lauf wiederholen.' >&2
    exit 1
fi

manifests=()
if [[ "$selection" == all || "$selection" == ios ]]; then
    write_manifest IOS manifest-ios.json "$ios_info" 'iphone,iphone-large,ipad'
    manifests+=(manifest-ios.json)
elif [[ "$selection" != mac ]]; then
    write_manifest IOS "manifest-$selection.json" "$ios_info" "$selection"
    manifests+=("manifest-$selection.json")
fi
if [[ "$selection" == all || "$selection" == mac ]]; then
    write_manifest MAC_OS manifest-macos.json "$mac_info" mac
    manifests+=(manifest-macos.json)
fi
for manifest in "${manifests[@]}"; do publish_manifest "$manifest"; done

echo "Neue Bildschirmfotos und Herkunftsnachweise: $published_images"
echo "Aufnahmeprotokolle: $work"
