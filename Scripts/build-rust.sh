#!/usr/bin/env bash
# Xcode links the Rust ABI built from the sibling Core checkout.
set -euo pipefail
app_root=$(cd "$(dirname "$0")/.." && pwd)
core_root=${DEBRAILLER_CORE_ROOT:-"$app_root/../debrailler-core"}
if [[ ! -x "$core_root/Scripts/build-rust.sh" ]]; then
    echo "error: Debrailler Core is missing. Place the reviewed Core checkout beside this app." >&2
    exit 1
fi
"$core_root/Scripts/build-rust.sh" "$@"

# Resolve Swift and Clang availability checks with Xcode's runtime before
# Rust std can provide its weak implementation and metadata-reading fallback.
runtime=$(xcrun --sdk "$PLATFORM_NAME" clang -arch "${ARCHS%% *}" -print-libgcc-file-name)
if [[ ! -f "$runtime" ]]; then
    echo "error: Missing Xcode runtime for $PLATFORM_NAME: $runtime" >&2
    exit 1
fi
printf '%s\n' "$runtime" > "$DERIVED_FILE_DIR/Availability.LinkFileList"

# Package the same target's complete notices next to the offline Credits summary.
export PATH="${CARGO_HOME:-$HOME/.cargo}/bin:$PATH"
/usr/bin/python3 -B "$app_root/Scripts/rust-notices.py" --archive "$SCRIPT_OUTPUT_FILE_2"
