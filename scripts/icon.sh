#!/usr/bin/env bash
# Regenerates Support/AppIcon.icns, Support/AppIcon.png, the iPhone app icon and the website images
# from Design/AppIcon.svg. Needs a logged-in session (WebKit renders the SVG).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
swiftc -O scripts/render-svg.swift -o "$TMP/render-svg"

"$TMP/render-svg" Design/AppIcon.svg "$TMP/1024.png" 1024
cp "$TMP/1024.png" Support/AppIcon.png

SET="$TMP/AppIcon.iconset"
mkdir -p "$SET"
for s in 16 32 128 256 512; do
  sips -z $s $s "$TMP/1024.png" --out "$SET/icon_${s}x${s}.png" >/dev/null
  sips -z $((s * 2)) $((s * 2)) "$TMP/1024.png" --out "$SET/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$SET" -o Support/AppIcon.icns
echo "Wrote Support/AppIcon.icns"

# The iPhone icon: the same drawing full-bleed and opaque, square-cornered (iOS rounds the corners
# itself). The 824pt tile is blown up to fill 1024 and its rounding and shadow dropped.
sed -e 's/rx="185"/rx="0"/g' -e 's/ filter="url(#tile)"//' \
    -e 's|<!-- background -->|<g transform="translate(512 512) scale(1.2427) translate(-512 -512)"><!-- background -->|' \
    -e 's|</svg>|</g></svg>|' Design/AppIcon.svg > "$TMP/ios.svg"
"$TMP/render-svg" "$TMP/ios.svg" iOS/Cadence/Assets.xcassets/AppIcon.appiconset/AppIcon.png 1024 --opaque
echo "Wrote the iPhone app icon"

# Website (the gh-pages branch, checked out at $SITE, default site/: `git worktree add site gh-pages`).
SITE="${SITE:-site}"
if [ -f "$SITE/index.html" ] && [ -d "$SITE/assets" ]; then
  cp "$TMP/1024.png" "$SITE/assets/AppIcon.png"
  sips -z 512 512 "$TMP/1024.png" --out "$SITE/assets/icon-512.png" >/dev/null
  sips -z 192 192 "$TMP/1024.png" --out "$SITE/assets/icon-192.png" >/dev/null
  sips -z 180 180 "$TMP/1024.png" --out "$SITE/apple-touch-icon.png" >/dev/null
  sips -z 32 32 "$TMP/1024.png" --out "$SITE/favicon-32.png" >/dev/null
  sips -z 16 16 "$TMP/1024.png" --out "$TMP/favicon-16.png" >/dev/null
  # favicon.ico: the 16 and 32 PNGs packed into one ICO.
  python3 - "$TMP/favicon-16.png" "$SITE/favicon-32.png" "$SITE/favicon.ico" <<'PY'
import struct, sys
pngs = [open(f, "rb").read() for f in sys.argv[1:3]]
out = struct.pack("<HHH", 0, 1, len(pngs))
offset = 6 + 16 * len(pngs)
for size, data in zip((16, 32), pngs):
    out += struct.pack("<BBBBHHII", size, size, 0, 0, 1, 32, len(data), offset)
    offset += len(data)
open(sys.argv[3], "wb").write(out + b"".join(pngs))
PY
  echo "Wrote the website icons in $SITE"
else
  echo "No gh-pages checkout at $SITE; skipped the website icons (git worktree add site gh-pages)." >&2
fi
