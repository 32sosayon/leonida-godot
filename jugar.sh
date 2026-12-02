#!/usr/bin/env sh
set -eu
cd -- "$(dirname -- "$0")"
if [ -z "${GODOT:-}" ]; then
    if command -v godot4 >/dev/null 2>&1; then
        GODOT=godot4
    elif command -v godot >/dev/null 2>&1; then
        GODOT=godot
    else
        printf '%s\n' 'No encontré Godot. Instala Godot 4 o indica su ruta con GODOT.' >&2
        exit 127
    fi
fi
"$GODOT" --headless --path . --import
exec "$GODOT" --path . -- "$@"
