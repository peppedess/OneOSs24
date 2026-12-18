#!/bin/bash
# Mette sul telefono il gpuaddon rifatto (~/oneios-build/s24-addon) con le sue CDHash in owner-trust.json, come
# `oneios-tool phone addon`, ma includendo nel nuovo manifest anche i file del kernel che l'app ha rifatto
# (kernel.kc, kernel.kc.hashes) e che il manifest.json del telefono non registra ancora.
set -uo pipefail
B=$HOME/oneios-build; T=$B/oi93/tools/oneios-tool/target/release/oneios-tool
ADD=$B/s24-addon/kernel.kc.gpuaddon; S=/data/local/tmp/oneios/image
die() { echo "=== FERMATO: $* ==="; exit 1; }
adb shell su -c id | grep -q 'uid=0' || die "adb shell su non è root"
D=$(mktemp -d); mkdir -p "$D/overlay/userland"
cp "$ADD" "$D/kernel.kc.gpuaddon" || die "addon"
adb shell su -c "'cat $S/overlay/userland/owner-trust.json'" > "$D/trust.old" || die "owner-trust"
python3 - "$D/trust.old" "$ADD.cdhashes" "$D/overlay/userland/owner-trust.json" <<'PY' || die "owner-trust nuovo"
import json, sys
t = json.load(open(sys.argv[1]))
add = [l.split()[0].lower() for l in open(sys.argv[2]) if l.strip() and not l.startswith('#')]
old = set(h.lower() for h in t["cdhashes"])
t["cdhashes"] = sorted(old | set(add))
open(sys.argv[3], "w").write(json.dumps(t, indent=2) + "\n")
print(f"owner-trust: {len(add)} CDHash dell'addon, {len(set(add) - old)} nuove")
PY
rm -f "$D/trust.old"
for f in kernel.kc kernel.kc.hashes; do
  adb shell su -c "'test -f $S/$f'" && { adb exec-out su -c "cat $S/$f" > "$D/$f" || die "$f"; }
  echo "$f: $(stat -c %s "$D/$f" 2>/dev/null) byte, telefono $(adb shell su -c "'stat -c %s $S/$f'" | tr -d '\r')"
done
find "$D" -type f | sed "s#$D/##"
"$T" phone manifest "$D" --stage || die "phone manifest"
rm -rf "$D"
"$T" phone image-check && echo "=== ADDON INSTALLATO ===" || die "image-check"
