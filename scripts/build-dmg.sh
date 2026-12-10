#!/bin/bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
./scripts/build-app.sh release
STAGE="$ROOT/build/dmg"
rm -rf "$STAGE" "$ROOT/build/GitTree.dmg"
mkdir -p "$STAGE"
cp -R "$ROOT/build/GitTree.app" "$STAGE/GitTree.app"
ln -s /Applications "$STAGE/Applications"
hdiutil create -volname "GitTree" -srcfolder "$STAGE" -ov -format UDZO "$ROOT/build/GitTree.dmg" >/dev/null
echo "Created $ROOT/build/GitTree.dmg"
