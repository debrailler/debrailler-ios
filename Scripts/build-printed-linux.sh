#!/usr/bin/env bash
set -euo pipefail
app_root=$(cd "$(dirname "$0")/.." && pwd)
core_root=${DEBRAILLER_CORE_ROOT:-"$app_root/../debrailler-core"}
exec "$core_root/Scripts/build-printed-linux.sh" "$@"
