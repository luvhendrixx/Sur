#!/usr/bin/env sh
# Launch the standalone BluetoothSettingsWindow test harness.
set -eu

here=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
repo=$(CDPATH= cd -- "$here/../.." && pwd)

export QML_IMPORT_PATH="$repo/.config/quickshell-modules${QML_IMPORT_PATH:+:$QML_IMPORT_PATH}"

exec qs -p "$here"
