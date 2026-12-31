#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP="$ROOT/build/RAMBar.app"
CONTENTS="$APP/Contents"
INSTALL=0

case "${1:-}" in
  "")
    ;;
  --install)
    INSTALL=1
    ;;
  -h|--help)
    echo "Usage: $0 [--install]"
    echo "  --install  Copy build/RAMBar.app to /Applications/RAMBar.app"
    exit 0
    ;;
  *)
    echo "error: unknown argument: $1" >&2
    echo "Usage: $0 [--install]" >&2
    exit 2
    ;;
esac

if ! command -v swiftc >/dev/null 2>&1; then
  echo "error: swiftc not found. Install Xcode Command Line Tools: xcode-select --install" >&2
  exit 1
fi

rm -rf "$APP"
mkdir -p "$CONTENTS/MacOS" "$CONTENTS/Resources"
cp "$ROOT/Info.plist" "$CONTENTS/Info.plist"
cp "$ROOT/Resources/AppIcon.icns" "$CONTENTS/Resources/AppIcon.icns"
swiftc -O -module-cache-path "$ROOT/build/module-cache" \
  "$ROOT/main.swift" -o "$CONTENTS/MacOS/RAMBar"
codesign --force --sign - "$APP"
echo "Built $APP"

if [[ "$INSTALL" -eq 1 ]]; then
  DEST="/Applications/RAMBar.app"
  if [[ -d "$DEST" ]]; then
    if pgrep -x RAMBar >/dev/null 2>&1; then
      echo "error: RAMBar is running. Quit it before installing." >&2
      exit 1
    fi
    rm -rf "$DEST"
  fi
  cp -R "$APP" "$DEST"
  echo "Installed $DEST"
fi
