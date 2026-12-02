#!/bin/sh
set -eu
cd -- "$(dirname -- "$0")"
if [ -z "${GODOT:-}" ]; then
    if command -v godot4 >/dev/null 2>&1; then
        GODOT=godot4
    elif command -v godot >/dev/null 2>&1; then
        GODOT=godot
    else
        printf '%s\n' 'Instala Godot 4.4 o posterior, o indica su ejecutable con GODOT.' >&2
        exit 127
    fi
fi
version=$("$GODOT" --version)
case "$version" in
    4.[0-3].*|0.*|1.*|2.*|3.*)
        printf 'Se requiere Godot 4.4 o posterior; detectado: %s\n' "$version" >&2
        exit 2 ;;
esac
"$GODOT" --headless --path . --import
if [ "${1:-}" = '--comprobar' ]; then
    shift
    exec "$GODOT" --headless --path . --quit-after 120 -- "$@"
fi
exec "$GODOT" --path . -- "$@"
