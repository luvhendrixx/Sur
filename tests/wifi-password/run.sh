#!/usr/bin/env sh
# Launch the standalone WifiPasswordWindow test harness.
set -eu

here=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
repo=$(CDPATH= cd -- "$here/../.." && pwd)

# Keep the normal module search path too, in case the shell imports anything else.
export QML_IMPORT_PATH="$repo/.config/quickshell-modules${QML_IMPORT_PATH:+:$QML_IMPORT_PATH}"

exec qs -p "$here"
