#!/usr/bin/env bash
# Build a recovery-flashable zip that writes the package's system.img to the
# current slot's logical partition (patches/recovery-zip/update-binary).
#   scripts/build_system_recovery_zip.sh [system.img] [out.zip]
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
IMG="${1:-$ROOT/out/full_image_haotian/images/system.img}"
SHA=$(sha256sum "$IMG" | cut -c1-64)
SIZE=$(stat -c %s "$IMG")
OUT="${2:-$ROOT/out/RMX5010_OS4.0.4.0_system_${SHA:0:8}_recovery.zip}"
python3 - "$ROOT/patches/recovery-zip" "$IMG" "$OUT" "$SHA" "$SIZE" <<'PY'
import sys, zipfile, os
src, img, out, sha, size = sys.argv[1:]
with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED, compresslevel=6) as z:
    for rel in ("META-INF/com/google/android/update-binary",
                "META-INF/com/google/android/updater-script"):
        s = open(os.path.join(src, rel), encoding="utf-8").read()
        s = s.replace("@SHA256@", sha).replace("@SIZE@", size).replace("@SHORT@", sha[:8])
        assert not any(k in s for k in ("@SHA256@", "@SIZE@", "@SHORT@")), rel
        zi = zipfile.ZipInfo(rel, (2026, 11, 24, 0, 0, 0))
        zi.external_attr = 0o100755 << 16
        zi.compress_type = zipfile.ZIP_DEFLATED
        z.writestr(zi, s.encode("utf-8"))
    z.write(img, "system.img")
print(out, os.path.getsize(out))
PY
sha256sum "$OUT"
