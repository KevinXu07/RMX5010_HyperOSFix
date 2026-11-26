#!/usr/bin/env bash
# Build a recovery-flashable zip that writes partition images from the full
# package to the current slot's logical partitions
# (patches/recovery-zip/META-INF/com/google/android/update-binary).
#
#   scripts/build_recovery_zip.sh [-o out.zip] [-t title] PART [PART ...]
#
# Name only the partitions that changed since the last published update zip
# (e.g. `product`); each is taken from out/full_image_haotian/images/PART.img
# (override the folder with IMAGES=).
# Images over 4 GiB (product) need ZIP64; Python's zipfile writes it and
# Skyward's unzip (Rust zip crate) reads it.  The zip is written next to the
# output under a temporary name and renamed once complete.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
IMAGES="${IMAGES:-$ROOT/out/full_image_haotian/images}"
OUT=""; TITLE=""
while getopts "o:t:" opt; do
  case $opt in
    o) OUT=$OPTARG ;;
    t) TITLE=$OPTARG ;;
    *) echo "usage: $0 [-o out.zip] [-t title] PART [PART ...]" >&2; exit 2 ;;
  esac
done
shift $((OPTIND - 1))
PARTS=("$@")
[ ${#PARTS[@]} -gt 0 ] || { echo "usage: $0 [-o out.zip] [-t title] PART [PART ...]" >&2; exit 2; }

ARGS=(); NAME=""
for p in "${PARTS[@]}"; do
  img="$IMAGES/$p.img"
  [ -f "$img" ] || { echo "missing $img" >&2; exit 1; }
  sha=$(sha256sum "$img" | cut -c1-64)
  ARGS+=("$p" "$img" "$sha" "$(stat -c %s "$img")")
  NAME="${NAME}_${p}_${sha:0:8}"
  echo "$p ${sha:0:8} $(stat -c %s "$img")"
done
OUT="${OUT:-$ROOT/out/RMX5010_OS4.0.4.0${NAME}_recovery.zip}"
TITLE="${TITLE:-RMX5010 HyperOS OS4.0.4.0 卡刷更新（${PARTS[*]}）}"

python3 - "$ROOT/patches/recovery-zip" "$OUT" "$TITLE" "${ARGS[@]}" <<'PY'
import os, sys, zipfile
src, out, title, *rest = sys.argv[1:]
images = [rest[i:i + 4] for i in range(0, len(rest), 4)]
parts = " ".join(p for p, _, _, _ in images)
cases = "\n".join(
    f"    {p}) SHA={sha}; SIZE={size}; SHORT={sha[:8]} ;;" for p, _, sha, size in images)
tmp = out + ".tmp"
with zipfile.ZipFile(tmp, "w", zipfile.ZIP_DEFLATED, compresslevel=6, allowZip64=True) as z:
    for rel in ("META-INF/com/google/android/update-binary",
                "META-INF/com/google/android/updater-script"):
        s = open(os.path.join(src, rel), encoding="utf-8").read()
        s = s.replace("@PARTS@", parts).replace("@CASES@", cases).replace("@TITLE@", title)
        assert not any(t in s for t in ("@PARTS@", "@CASES@", "@TITLE@")), rel
        zi = zipfile.ZipInfo(rel, (2026, 11, 25, 0, 0, 0))
        zi.external_attr = 0o100755 << 16
        zi.compress_type = zipfile.ZIP_DEFLATED
        z.writestr(zi, s.encode("utf-8"))
    for p, img, _, _ in images:
        z.write(img, p + ".img")
        print("added", p + ".img", flush=True)
os.replace(tmp, out)
print(out, os.path.getsize(out))
PY
sha256sum "$OUT"
