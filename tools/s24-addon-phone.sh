#!/data/data/com.termux/files/usr/bin/sh
# Installa sul telefono, senza PC, il gpuaddon di una release mesa-s24-* del fork: image/kernel.kc.gpuaddon, le sue
# CDHash in overlay/userland/owner-trust.json, le due voci di manifest.json, e image.sha256 / image.ids come fa
# `oneios-tool phone addon`. Prima salva una copia di tutto in /data/local/tmp/oneios-addon-backup-<data>.
#   sh s24-addon-phone.sh TAG            (da Termux, non da root: chiede su da solo; iOS deve essere chiuso)
set -e
T=${1:?manca il tag, es. mesa-s24-0.1.93-1}
R=https://github.com/peppedess/OneOSs24/releases/download/$T
W=$HOME/s24-addon; rm -rf "$W"; mkdir -p "$W"; cd "$W"
command -v python3 >/dev/null || pkg install -y python
for f in kernel.kc.gpuaddon kernel.kc.gpuaddon.cdhashes SHA256SUMS; do curl -fsSL -o $f "$R/$f"; done
sha256sum -c SHA256SUMS
S=/data/local/tmp/oneios/image
su -c "cat $S/overlay/userland/owner-trust.json" > trust.old
su -c "cat $S/manifest.json" > manifest.old
python3 - <<'PY'
import hashlib, json, os
add = [l.split()[0].lower() for l in open("kernel.kc.gpuaddon.cdhashes") if l.strip() and not l.startswith("#")]
t = json.load(open("trust.old"))
old = set(h.lower() for h in t["cdhashes"])
t["cdhashes"] = sorted(old | set(add))
open("owner-trust.json", "w").write(json.dumps(t, indent=2) + "\n")
def fact(p):
    b = open(p, "rb").read(); return hashlib.sha256(b).hexdigest(), len(b)
m = json.load(open("manifest.old"))
for f in m.get("files", []):
    for path, local in (("kernel.kc.gpuaddon", "kernel.kc.gpuaddon"), ("overlay/userland/owner-trust.json", "owner-trust.json")):
        if f.get("path") == path:
            f["sha256"], f["size"] = fact(local)
            print("manifest:", path, f["size"], f["sha256"][:16])
open("manifest.json", "w").write(json.dumps(m, indent=2) + "\n")
print(f"owner-trust: {len(add)} CDHash dell'addon, {len(set(add) - old)} nuove")
PY
cat > place.sh <<'SH'
set -e
cd /data/local/tmp/oneios
B=/data/local/tmp/oneios-addon-backup-$(date +%Y%m%d-%H%M%S); mkdir -p $B
cp -p image/kernel.kc.gpuaddon image/manifest.json image/overlay/userland/owner-trust.json image.sha256 image.ids $B/ 2>/dev/null || true
put() { # $1 file locale, $2 percorso in image/
  f=image/$2; mkdir -p "$(dirname "$f")"
  cp "$1" "$f.part"; chown root:root "$f.part"; chmod 0644 "$f.part"; mv -f "$f.part" "$f"
  s=$(sha256sum "$f" | cut -d' ' -f1); i=$(stat -c '%d:%i:%s:%Y' "$f")
  awk -v p="$2" -v s="$s" '$2 == p { print s "  " p; d = 1; next } { print } END { if (!d) print s "  " p }' image.sha256 > image.sha256.new && mv -f image.sha256.new image.sha256
  awk -v p="$2" -v i="$i" '$2 == p { print i " " p; d = 1; next } { print } END { if (!d) print i " " p }' image.ids > image.ids.new && mv -f image.ids.new image.ids
  echo "staged $s  $f"
}
W=$1
put $W/kernel.kc.gpuaddon kernel.kc.gpuaddon
put $W/owner-trust.json overlay/userland/owner-trust.json
put $W/manifest.json manifest.json
chmod 0600 image.sha256 image.ids; sync
echo "backup: $B"
SH
su -c "sh $W/place.sh $W"
echo "=== ADDON INSTALLATO: $T ==="
