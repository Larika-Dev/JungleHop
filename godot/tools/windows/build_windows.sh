#!/usr/bin/env bash
# Build a Windows release of Cathedral Mount that is as AV/SmartScreen-friendly
# as possible without a certificate, and signs it when a certificate is set up.
#
#   godot/tools/windows/build_windows.sh <out_dir> [version]
#
# Produces <out_dir>/CathedralMount-<version>-windows.zip containing:
#   CathedralMount/CathedralMount.exe   (version info, publisher, icon; signed if configured)
#   CathedralMount/CathedralMount.pck   (game data, kept separate from the exe)
#   CathedralMount/README-FIRST.txt
# plus SHA256SUMS.txt next to the zip.
#
# Signing is skipped unless one of these is set (see sign.sh):
#   Azure Artifact Signing:  AZURE_SIGNING_ENDPOINT, AZURE_SIGNING_ACCOUNT, AZURE_SIGNING_PROFILE
#                            + AZURE_TENANT_ID / AZURE_CLIENT_ID / AZURE_CLIENT_SECRET
#   PFX / OV certificate:    SIGN_PFX (+ SIGN_PFX_PASSWORD)
#
# Env: GODOT (default: godot on PATH).
set -euo pipefail

OUT=${1:?usage: build_windows.sh <out_dir> [version]}
HERE=$(cd "$(dirname "$0")" && pwd)
PROJ=$(cd "$HERE/../.." && pwd)
GODOT=${GODOT:-godot}
VERSION=${2:-v$(sed -n 's/^config\/version="\(.*\)"/\1/p' "$PROJ/project.godot")}

STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT
mkdir -p "$STAGE/CathedralMount" "$OUT"

echo "== Exporting $VERSION"
"$GODOT" --headless --path "$PROJ" --import >/dev/null 2>&1 || true
"$GODOT" --headless --path "$PROJ" --export-release "Windows Desktop" "$STAGE/CathedralMount/CathedralMount.exe"
test -s "$STAGE/CathedralMount/CathedralMount.exe"
test -s "$STAGE/CathedralMount/CathedralMount.pck"

if [[ -n "${AZURE_SIGNING_ENDPOINT:-}" || -n "${SIGN_PFX:-}" ]]; then
  echo "== Signing"
  "$HERE/sign.sh" "$STAGE/CathedralMount/CathedralMount.exe"
else
  echo "== No certificate configured: exe left unsigned"
fi

cp "$HERE/README-FIRST.txt" "$STAGE/CathedralMount/README-FIRST.txt"

ZIP="$OUT/CathedralMount-$VERSION-windows.zip"
rm -f "$ZIP"
(cd "$STAGE" && zip -q -r -9 "$ZIP" CathedralMount)
(cd "$OUT" && sha256sum "$(basename "$ZIP")" > SHA256SUMS.txt && cat SHA256SUMS.txt)
echo "== Done: $ZIP"
