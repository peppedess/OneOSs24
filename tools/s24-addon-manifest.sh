#!/bin/bash
# Il manifest.json dell'immagine sul telefono registra anche kernel.kc.gpuaddon (l'app ce l'ha messo col posizionamento
# dell'addon A56), ma `oneios-tool phone manifest` non aggiorna le voci dei sidecar: qui la voce prende size e sha256
# del gpuaddon già sul telefono, e manifest.json, image.sha256 e image.ids vengono aggiornati come fa lo strumento.
set -uo pipefail
B=$HOME/oneios-build; T=$B/oi93/tools/oneios-tool/target/release/oneios-tool; S=/data/local/tmp/oneios
die() { echo "=== FERMATO: $* ==="; exit 1; }
adb shell su -c id | grep -q 'uid=0' || die "adb shell su non è root"
D=$(mktemp -d)
adb exec-out su -c "cat $S/image/manifest.json" > "$D/manifest.json" || die "manifest.json"
read -r SHA SIZE < <(adb shell su -c "'sha256sum $S/image/kernel.kc.gpuaddon; stat -c %s $S/image/kernel.kc.gpuaddon'" | tr -d '\r' | awk 'NR==1{s=$1} NR==2{print s, $1}')
echo "gpuaddon sul telefono: $SIZE byte, $SHA"
[ -n "$SHA" ] && [ -n "$SIZE" ] || die "gpuaddon sul telefono"
python3 - "$D/manifest.json" "$SHA" "$SIZE" <<'PY' || die "manifest.json nuovo"
import json, sys
p, sha, size = sys.argv[1], sys.argv[2], int(sys.argv[3])
m = json.load(open(p))
n = 0
for f in m.get("files", []):
    if f.get("path") == "kernel.kc.gpuaddon":
        print("prima:", f.get("size"), f.get("sha256")); f["sha256"] = sha; f["size"] = size; n += 1
if n != 1: sys.exit(f"voci kernel.kc.gpuaddon: {n}")
open(p, "w").write(json.dumps(m, indent=2) + "\n")
print("dopo:", size, sha)
PY
cat > "$D/place.sh" <<'SH'
set -e
cd /data/local/tmp/oneios
f=image/manifest.json
cp /data/local/tmp/s24-manifest.json "$f.part"; chown root:root "$f.part"; chmod 0644 "$f.part"; mv -f "$f.part" "$f"
s=$(sha256sum "$f" | cut -d' ' -f1); i=$(stat -c '%d:%i:%s:%Y' "$f")
awk -v s="$s" '$2 == "manifest.json" { print s "  manifest.json"; next } { print }' image.sha256 > image.sha256.new
mv -f image.sha256.new image.sha256
awk -v i="$i" '$2 == "manifest.json" { print i " manifest.json"; next } { print }' image.ids > image.ids.new
mv -f image.ids.new image.ids
chmod 0600 image.sha256 image.ids
rm -f /data/local/tmp/s24-manifest.json /data/local/tmp/s24-place.sh; sync
echo "staged $s  $f"
SH
adb push "$D/manifest.json" /data/local/tmp/s24-manifest.json >/dev/null || die "push manifest"
adb push "$D/place.sh" /data/local/tmp/s24-place.sh >/dev/null || die "push script"
adb shell su -c "'sh /data/local/tmp/s24-place.sh'" || die "aggiornamento sul telefono"
rm -rf "$D"
"$T" phone image-check && echo "=== ADDON INSTALLATO ===" || die "image-check"
