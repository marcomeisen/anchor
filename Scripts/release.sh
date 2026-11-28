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
        "${store[@]}" preflight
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
                if [[ ! -d "$archive" ]]; then
                    run_xcode "$platform-archive" "${project[@]}" -destination "$destination" -configuration Release \
                        -derivedDataPath "$output/DerivedData/$platform" -archivePath "$archive" \
                        MARKETING_VERSION="$version" CURRENT_PROJECT_VERSION="$build" \
                        -allowProvisioningUpdates ${auth[@]+"${auth[@]}"} archive
                fi
                "${store[@]}" archive "$platform" "$archive" "$version" "$build"
            done
        else
            "${store[@]}" upload-check "$version" "$build"
            for platform in iOS macOS; do
                archive="$root/$platform.xcarchive"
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
        echo 'Aufruf: bash Scripts/release.sh checks|verify|preflight|archive|upload' >&2
        exit 2
        ;;
esac
