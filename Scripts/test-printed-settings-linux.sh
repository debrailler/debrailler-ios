#!/usr/bin/env bash
set -euo pipefail
library=$(realpath "${1:?usage: test-printed-settings-linux.sh PRINTED.so}")
ios=$(cd "$(dirname "$0")/.." && pwd)
core_root=${DEBRAILLER_CORE_ROOT:-"$ios/../debrailler-core"}
core_source="$core_root/Sources/DebraillerInference"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cp "$ios/Sources/PageRectification/Resources/reader-settings.json" "$work/"
swiftc -parse-as-library -I "$core_root/core/braille-ffi/include" -Xlinker "$library" \
    "$core_source/PrintedReaderBridge.swift" \
    "$ios/Sources/PageRectification/ReaderSettings.swift" \
    "$ios/Tests/PrintedSettingsLinux.swift" -o "$work/check-settings"
"$work/check-settings" "$core_source/Resources/document-settings.json"
swiftc -frontend -parse "$ios/App/Recognition/CoreMLHybridRecognizer.swift" "$core_source/CoreMLTileProvider.swift"
