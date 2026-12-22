#!/system/bin/sh
# Log della sessione iOS sull'S24 (da lanciare come root, con iOS spento):
#   /sdcard/Download/s24-log-HHMM.txt   riassunto: GPU, crash, riavvii di SpringBoard/backboardd, prestazioni
#   /sdcard/Download/s24-full-HHMM.txt  il log di xnuhost (gli ultimi 15 MB)
#   /sdcard/Download/s24-ios-HHMM.txt   il log di iOS (os_log, gli ultimi 12 MB), se c'è
S=/data/local/tmp/oneios/session; L=$S/xnuhost.log
T=$(date +%H%M)
O=/sdcard/Download/s24-log-$T.txt
F=/sdcard/Download/s24-full-$T.txt
[ -r "$L" ] || { echo "manca $L (serve root: su -c)"; exit 1; }
{
echo "== versione xnuhost"; sha256sum /data/local/tmp/oneios/runtime/bin/xnuhost
echo "== config"; cat /data/local/tmp/oneios/config/xnuhost.conf
echo "== durata log"; head -n 1 $L | cut -c1-120; tail -n 1 $L | cut -c1-120
echo "== GPU vista dal guest"
grep -E "the guest is told|gfx [0-9]+[.][0-9]+" $L | head -n 3 | cut -c1-400
grep -E "GATE (preflight|open)" $L | head -n 6 | cut -c1-200
echo "== conteggi"
echo "invii falliti: $(grep -c 'submission failed' $L)"
echo "crash totali: $(grep -c 'crashed:' $L)"
echo "fence timeout: $(grep -oE 'fence timeouts [+][1-9][0-9]*' $L | wc -l)"
echo "framebuffer aperto (avvii di backboardd): $(grep -c 'framebuffer opened by backboardd' $L)"
echo "== chi va in crash"; grep -oE "crashed: [^.]+" $L | sort | uniq -c | sort -rn | head -n 15
echo "== cronologia processi (crash, uscite, riavvii UI)"
grep -E "crashed:|sheng-exit: |Process\[|framebuffer opened|GATE open|guest ready|jetsam|watchdog|SIGSEGV|SIGBUS|SIGKILL" $L | grep -v "native-sandbox-grant" | cut -c1-260 | tail -n 120
echo "== errori GPU"; grep -iE "amdgpu.*(fail|refused|error|EINVAL)|GPU hang|ring.*timeout|guilty|copy failed" $L | cut -c1-200 | sort | uniq -c | sort -rn | head -n 20
echo "== processi che ripartono"
echo "avvii di bluetoothd: $(grep -c 'bluetoothd gets BT_HCI_TRANSPORT' $L)"
echo "corpse (crash/kill): $(grep -c 'EXC_CORPSE_NOTIFY' $L)"
echo "crash per pc:"; grep -oE "trap kind [0-9]+ signal [0-9]+ far 0x[0-9a-f]+" $L | sort | uniq -c | sort -rn | head -n 8
grep -E "oneios-kill:" $L | sed -E 's/^\[ *[0-9.]+\] guest +//; s/\[[0-9]+\]//g' | sort | uniq -c | sort -rn | head -n 10
grep -E "tasks: 60 s:" $L | cut -c1-200
echo "== idle polling"; grep -E "idle vCPU polls|idle polling" $L | cut -c1-300
echo "== risvegli e RPC (oneios-perf)"; grep -E "oneios-perf: +(wake|rpc)" $L | tail -n 24 | cut -c1-400
echo "== fault e lock TLB (oneios-perf)"; grep -E "oneios-perf: 30 s:" $L | tail -n 6 | cut -c1-700
echo "== frame"; grep "frame: 10 s" $L | tail -n 12 | cut -c1-200
echo "== CPU iOS"; grep "oneios-cpu: " $L | tail -n 12 | cut -c1-300
echo "== host GPU"; grep -E "gpu: [0-9]+ s host" $L | tail -n 8 | cut -c1-300
echo "== termiche (zone e cooling, per il sensore SoC sull'Exynos)"
for z in /sys/class/thermal/thermal_zone*; do echo "${z##*/} $(cat $z/type 2>/dev/null) $(cat $z/temp 2>/dev/null)"; done
for c in /sys/class/thermal/cooling_device*; do echo "${c##*/} $(cat $c/type 2>/dev/null) $(cat $c/cur_state 2>/dev/null)/$(cat $c/max_state 2>/dev/null)"; done
echo "== scanout ebusy"; grep -E "ikernel: scanout: [0-9]+ frames flipped" $L | tail -n 20 | cut -c1-200
echo "== benchmark (s24-bench: fasi, e scanout/termiche nella stessa finestra)"
BL=/data/local/tmp/oneios/logs/s24-bench.log
if [ -s $BL ]; then
  cat $BL | tail -n 40
  t0=$(grep -m1 "phase idle start" $BL | sed 's/^\[ *\([0-9]*\)\..*/\1/'); t1=$(grep "s24-bench done" $BL | tail -n 1 | sed 's/^\[ *\([0-9]*\)\..*/\1/')
  [ -n "$t0" ] && awk -v a=$((t0 - 20)) -v b=$((${t1:-$t0} + 30)) '{t=$2; sub(/\].*/,"",t); if (t+0 >= a && t+0 <= b && /ikernel: scanout: [0-9]+ frames|thermal: |cpu: [0-9]+ s:|jetsam|s24 reclaim/ && !/sample-ms/) print}' $L | cut -c1-220
else echo "nessun benchmark"; fi
echo "== fotocamera (link, helper, HAL, pipeline)"
grep -E "ikernel: camera:|xnuhost . camera:|oneios-camera: (hal|role|start|stream|err|warn|fail)|pipeline refused|cameracaptured|Camera.app" $L | grep -vE "video-mode-v1|photo-mode-v1|fps-range-v1|delivery \(an upper" | tail -n 80 | cut -c1-300
echo "== crash dei servizi Android (tombstone delle ultime 3 ore, le righe chiave)"
for t in $(ls -t /data/tombstones/tombstone_[0-9]* 2>/dev/null | grep -v "\.pb$" | head -n 6); do
  [ -n "$(find $t -mmin -180 2>/dev/null)" ] || continue
  echo "--- $t $(date -r $t +%H:%M:%S 2>/dev/null)"
  grep -m1 -E "^Cmdline:" $t; grep -m1 -E "^pid: " $t; grep -m1 -E "^signal " $t; grep -m1 -E "^Abort message" $t
  sed -n '/^backtrace:/,/^$/p' $t | head -n 30 | cut -c1-220
done
# Il logcat di Android: su questo S24 /system/bin/logcat è coperto da un bind mount di un altro programma (un file
# di un tool di root su /data, "Usage: logcat <COMMAND>", 22/12; lo stesso caso dell'S24 FE in oneos_switch.sh).
# Se serve, il vero logcat gira in un mount namespace suo (slave di quello di One UI) con quel mount tolto.
lc() {
  if grep -q -F ' /system/bin/logcat ' /proc/self/mountinfo 2>/dev/null; then
    /system/bin/unshare -m /system/bin/sh -c 'mount -o rslave none / || exit 1; umount -l /system/bin/logcat 2>/dev/null; exec /system/bin/logcat "$@"' logcat "$@"
  else
    /system/bin/logcat "$@"
  fi
}
echo "== logcat crash"; lc -b crash -d -t 120 2>/dev/null | cut -c1-260
echo "== logcat fotocamera (le ultime righe del provider)"; lc -b main,system -d 2>/dev/null | grep -iE "camera.provider|CamX|ExynosCamera|libexynoscamera|camera3|CameraProvider|SecCamera|IRTA|Gyro|sensorndk|SensorManager" | tail -n 60 | cut -c1-260
echo "== dmesg fotocamera"; dmesg 2>/dev/null | grep -iE "\[@\]|pablo|camera|csis|is_sensor|is-dvfs" | tail -n 60 | cut -c1-220
echo "== coda xnuhost"; tail -n 80 $L | cut -c1-300
} > $O 2>&1
tail -c 15000000 $L > $F
I=/sdcard/Download/s24-ios-$T.txt
# il log di iOS ruota (ioslog.log.1 il pezzo prima, ioslog.prev.log la sessione prima): i pezzi in ordine, poi gli ultimi 12 MB
{ for f in $S/ioslog.log.1 $S/ioslog.log; do [ -r $f ] && cat $f; done; } | tail -c 12000000 > $I
[ -s $I ] || { echo "(log di iOS vuoto: file in $S)"; ls -la $S/ | grep -i log; } >> $O
# gli altri log della sessione (iKernel, gpuhost, display, switch): gli ultimi 2 MB di ciascuno, in un file
A=/sdcard/Download/s24-altri-$T.txt
{ for f in $S/*.log $S/*.txt /data/local/tmp/oneios/logs/*.log; do
    [ -f "$f" ] || continue; case "$f" in */xnuhost.log|*/ioslog*) continue;; esac
    echo "===== $f ($(stat -c %s "$f") byte, $(stat -c %y "$f" | cut -c1-19))"; tail -c 2000000 "$f"; echo
  done; } > $A 2>/dev/null
[ -s $A ] || { rm -f $A; A=; }
# s24 reclaim: se xnuhost non ha rimesso la swappiness (uscita brusca), la riporta a 100
[ "$(cat /proc/sys/vm/swappiness 2>/dev/null)" = 200 ] && echo 100 > /proc/sys/vm/swappiness
# il frame grezzo di iKernel (con config/s24-dump): compresso, poi tolto dalla sessione
G=; GT=
if [ -f $S/s24-frame.raw ]; then
  G=/sdcard/Download/s24-frame-$T.raw.gz; GT=/sdcard/Download/s24-frame-$T.txt
  gzip -c $S/s24-frame.raw > $G && cp $S/s24-frame.txt $GT 2>/dev/null; rm -f $S/s24-frame.raw $S/s24-frame.txt
fi
for f in $O $F $I $A $G $GT; do [ -n "$f" ] || continue; chmod 644 $f; am broadcast -a android.intent.action.MEDIA_SCANNER_SCAN_FILE -d "file://$f" >/dev/null 2>&1; done
# s24-dopo.sh: una copia anche nella cartella di Termux ($1), dell'utente di Termux, da caricare su GitHub
if [ -n "$1" ]; then mkdir -p "$1"; for f in $O $F $I $A $G $GT; do [ -n "$f" ] && cp $f "$1/"; done; chown -R $(stat -c %u:%g "$(dirname "$1")") "$1"; fi
echo; grep -A3 "== conteggi" $O; grep -A3 "== processi che ripartono" $O | cut -c1-160
echo; echo "FILE da mandare (cartella Download):"; ls -la $O $F $I $A
