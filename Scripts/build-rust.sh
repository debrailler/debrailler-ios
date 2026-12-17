#!/usr/bin/env bash
# Xcode links the Rust ABI built from the sibling Core checkout.
set -euo pipefail
app_root=$(cd "$(dirname "$0")/.." && pwd)
core_root=${DEBRAILLER_CORE_ROOT:-"$app_root/../debrailler-core"}
if [[ ! -x "$core_root/Scripts/build-rust.sh" ]]; then
    echo "error: Debrailler Core is missing. Place the reviewed Core checkout beside this app." >&2
    exit 1
fi
exec "$core_root/Scripts/build-rust.sh" "$@"
