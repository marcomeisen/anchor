#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."
output="${ANCHORIT_RELEASE_OUTPUT:-$PWD/build/release}"
mkdir -p "$output"
output="$(cd "$output" && pwd)"
project=(-project Anchor.xcodeproj -scheme Anchor)
store=(ruby Scripts/app-store.rb)

run_xcode() {
    local log="$1"
    shift
    if ! xcodebuild "$@" > "$output/$log.log" 2>&1; then
        tail -45 "$output/$log.log" >&2
        return 1
    fi
    echo "Erfolgreich: $output/$log.log"
}

check_code() {
    swift -module-cache-path "$output/SwiftModuleCache" Scripts/design-guard.swift
    swift -module-cache-path "$output/SwiftModuleCache" Scripts/l10n-guard.swift
    plutil -lint Anchor/PrivacyInfo.xcprivacy Anchor/Anchor.entitlements Anchor/Info.plist AppStore/ExportOptions.plist
}

case "${1:-}" in
    checks)
        check_code
        ;;
    verify)
        check_code
        run_xcode macOS-tests "${project[@]}" -destination 'platform=macOS' \
            -derivedDataPath "$output/DerivedData/Tests-macOS" -only-testing:AnchorTests \
            CODE_SIGNING_ALLOWED=NO test
        run_xcode iOS-release "${project[@]}" -destination 'generic/platform=iOS' -configuration Release \
            -derivedDataPath "$output/DerivedData/iOS" CODE_SIGNING_ALLOWED=NO build
        run_xcode macOS-release "${project[@]}" -destination 'platform=macOS' -configuration Release \
            -derivedDataPath "$output/DerivedData/macOS" CODE_SIGNING_ALLOWED=NO build
        ;;
    preflight)
        check_code
        "${store[@]}" preflight "${2:-1.1}"
        ;;
    prepare-store)
        version="${2:-1.1}"
        if [[ "$(uname -s)" != Darwin ]]; then
            echo 'Die vollständige Vorbereitung benötigt einen Mac mit Xcode: Tests, echte Bildschirmfotos und Bildprüfung.' >&2
            exit 1
        fi
        # Texte früh prüfen; die Aufnahmen entstehen anschließend aus dem aktuellen Quellstand.
        "${store[@]}" metadata "$version"
        bash Scripts/release.sh verify
        bash Scripts/store-screenshots.sh all
        "${store[@]}" package "$version"
        echo "Fertig vorbereitet: $output/Store-$version"
        echo 'Als Nächstes Bilder ansehen und den vorgesehenen Build auf den Geräten abnehmen.'
        echo 'Es wurde kein Archiv hochgeladen und keine Version eingereicht.'
        ;;
    archive|upload)
        action="$1"
        version="${2:-}"
        build="${3:-}"
        if [[ ! "$version" =~ ^[0-9]+\.[0-9]+(\.[0-9]+)?$ || ! "$build" =~ ^[1-9][0-9]*$ ]]; then
            echo "Aufruf: bash Scripts/release.sh $action <Version> <Buildnummer>" >&2
            exit 2
        fi
        root="$output/$version-$build"
        mkdir -p "$root"
        fingerprint="$("${store[@]}" fingerprint)"
        auth=()
        if [[ -n "${ASC_ISSUER_ID:-}" && -n "${ASC_KEY_ID:-}" && -n "${ASC_KEY_PATH:-}" ]]; then
            auth=(-authenticationKeyIssuerID "$ASC_ISSUER_ID" -authenticationKeyID "$ASC_KEY_ID" -authenticationKeyPath "$ASC_KEY_PATH")
        fi
        if [[ "$action" == archive ]]; then
            check_code
            for platform in iOS macOS; do
                destination='platform=macOS'
                if [[ "$platform" == iOS ]]; then destination='generic/platform=iOS'; fi
                archive="$root/$platform.xcarchive"
                source_stamp="$root/$platform.source-fingerprint"
                if [[ -d "$archive" && (! -f "$source_stamp" || "$(cat "$source_stamp")" != "$fingerprint") ]]; then
                    echo "$archive hat keinen passenden Herkunftsnachweis. Einen neuen Build mit unbenutzter Nummer erstellen." >&2
                    exit 1
                fi
                if [[ ! -d "$archive" ]]; then
                    # Ein fehlgeschlagener oder währenddessen geänderter Build darf nie als geprüft gelten.
                    printf '%s\n' 'unverified' > "$source_stamp"
                    run_xcode "$platform-archive" "${project[@]}" -destination "$destination" -configuration Release \
                        -derivedDataPath "$output/DerivedData/$platform" -archivePath "$archive" \
                        MARKETING_VERSION="$version" CURRENT_PROJECT_VERSION="$build" \
                        -allowProvisioningUpdates ${auth[@]+"${auth[@]}"} archive
                fi
                "${store[@]}" archive "$platform" "$archive" "$version" "$build"
                if [[ "$("${store[@]}" fingerprint)" != "$fingerprint" ]]; then
                    printf '%s\n' 'unverified' > "$source_stamp"
                    echo 'Quellstand während des Archivlaufs geändert. Archiv nicht verwenden; neuen Build erstellen.' >&2
                    exit 1
                fi
                printf '%s\n' "$fingerprint" > "$source_stamp.tmp"
                mv -f "$source_stamp.tmp" "$source_stamp"
                git rev-parse HEAD > "$root/$platform.source-commit"
            done
        else
            "${store[@]}" upload-check "$version" "$build"
            for platform in iOS macOS; do
                archive="$root/$platform.xcarchive"
                source_stamp="$root/$platform.source-fingerprint"
                if [[ ! -f "$source_stamp" || "$(cat "$source_stamp")" != "$fingerprint" ]]; then
                    echo "$archive hat keinen passenden Herkunftsnachweis. Einen neuen Build mit unbenutzter Nummer erstellen." >&2
                    exit 1
                fi
                "${store[@]}" archive "$platform" "$archive" "$version" "$build"
                if "${store[@]}" uploaded "$platform" "$version" "$build"; then
                    echo "$platform $version ($build) ist bereits in App Store Connect."
                    continue
                else
                    status=$?
                    if [[ "$status" != 3 ]]; then exit "$status"; fi
                fi
                run_xcode "$platform-upload" -exportArchive -archivePath "$archive" \
                    -exportPath "$root/$platform-export" -exportOptionsPlist AppStore/ExportOptions.plist \
                    -allowProvisioningUpdates ${auth[@]+"${auth[@]}"}
            done
        fi
        ;;
    *)
        echo 'Aufruf: bash Scripts/release.sh checks|verify|preflight|prepare-store|archive|upload' >&2
        exit 2
        ;;
esac
