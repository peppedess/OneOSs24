#!/system/bin/sh
# Da root: dopo aver sostituito file in /data/local/tmp/oneios/runtime, aggiorna runtime.sha256 e runtime.ids
# (che lo switch controlla) per quei file. Uso: sh s24-restamp.sh bin/ikernel-gpuhost [altri nomi]
S=/data/local/tmp/oneios
for n in "$@"; do
  f=$S/runtime/$n
  [ -f "$f" ] || { echo "restamp: manca $f"; exit 1; }
  chown 0:0 "$f"; chmod 755 "$f"
  h=$(sha256sum "$f" | cut -d' ' -f1); i=$(stat -c '%d:%i:%s:%Y' "$f")
  for k in sha256:$h ids:$i; do
    L=$S/runtime.${k%%:*}; v=${k#*:}
    [ -f "$L" ] || continue
    awk -v n="$n" -v v="$v" 'BEGIN{d=0} $2==n {print v" "n; d=1; next} {print} END{if(!d) print v" "n}' "$L" > "$L.new" &&
      cat "$L.new" > "$L" && rm -f "$L.new"
  done
  echo "restamp: $n $h"
done
