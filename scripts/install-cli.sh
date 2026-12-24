#!/bin/bash
# Links the copete command into ~/.local/bin, or into the folder given.
set -euo pipefail
tool="$(cd "$(dirname "$0")/.." && pwd)/dist/Copete.app/Contents/Helpers/copete"
target="${1:-$HOME/.local/bin}"

if [[ ! -x "$tool" ]]; then
    echo "The command is not built: run ./scripts/build-app.sh first" >&2
    exit 1
fi
if [[ -e "$target/copete" && ! -L "$target/copete" ]]; then
    echo "$target/copete already exists and is not a link: not replaced" >&2
    exit 1
fi
mkdir -p "$target"
ln -sfn "$tool" "$target/copete"
echo "Installed $target/copete"
case ":$PATH:" in *":$target:"*) ;; *) echo "Add $target to your PATH to use it" ;; esac
