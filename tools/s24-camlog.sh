#!/system/bin/sh
# Da root, PRIMA dello Switch: registra il logcat e il dmesg della fotocamera (provider Samsung, RTA/AWB,
# giroscopio, ISP Pablo) DURANTE la sessione iOS, che dopo il ritorno a One UI non ci sono più.
# /system/bin/logcat è coperto da un bind mount di un altro programma ("unexpected argument '-b'", 22/12): il vero
# logcat gira in un mount namespace suo con quel mount tolto.
# Aspetta che parta xnuhost (fino a 2 ore) e registra finché xnuhost non finisce (al massimo 40 minuti).
# I file vanno in /data/local/tmp/oneios/logs/ (s24-camlog.log, s24-camdmesg.log, s24-camlog-err.log), che s24-log
# mette in s24-altri; ogni file si ferma a 8 MB.  Uso: su -c "sh s24-camlog.sh"
D=/data/local/tmp/oneios/logs; mkdir -p $D
pkill -f s24-camlog-run 2>/dev/null
cat > /data/local/tmp/s24-camlog-run.sh <<'IN'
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
D=/data/local/tmp/oneios/logs
P='camera|exynoscam|unihal|pablo|irta|imagerta|rtaproc|awb|gyro|sensorndk|sensormanager|asensor|is-sensor|is_sensor|csis|3aa|isp|icpu|oneios-camera'
# Per il logcat solo i tag del provider e dei sensori: con "isp" e "camera" generici passavano display e
# CameraService di One UI, e il file arrivava a 8 MB prima che si aprisse la fotocamera (22/12 15:16).
PL='camera\.provider|CameraDevice|Samsung_Camera|CameraProvider|Unihal|IRTA|WNC|ExynosCamera|libexynoscamera|ImageRta|RtaProc|camera3|SensorManager|sensorndk|ASensor|AsensorManager|libIRTA|pablo|HWLoader|oneios'
# Il rumore del sensor hub e del sensore di luce (decine di righe al secondo) resta fuori.
N='\[SHUB\]|ALS_dbg|HicPutBuf|alloc camera heap|internal_subdev_alloc'
: > $D/s24-camlog.log; : > $D/s24-camdmesg.log; : > $D/s24-camlog-err.log
echo "--- in attesa di xnuhost da $(date +%T)" >> $D/s24-camlog-err.log
n=0
while ! pidof xnuhost >/dev/null 2>&1; do
  sleep 2; n=$((n + 1)); [ $n -lt 3600 ] || { echo "--- xnuhost non è partito in 2 ore" >> $D/s24-camlog-err.log; exit 0; }
done
echo "--- xnuhost partito alle $(date +%T): registro" >> $D/s24-camlog-err.log
echo "--- logcat da $(date +%T)" >> $D/s24-camlog.log
lc -b main,system,crash -v threadtime -T 1 2>>$D/s24-camlog-err.log | grep --line-buffered -E "$PL" | grep --line-buffered -vE "$N" | head -c 8000000 >> $D/s24-camlog.log &
echo "--- dmesg da $(date +%T)" >> $D/s24-camdmesg.log
/system/bin/dmesg -w 2>>$D/s24-camlog-err.log | grep --line-buffered -iE "$P" | grep --line-buffered -vE "$N" | head -c 8000000 >> $D/s24-camdmesg.log &
n=0
while pidof xnuhost >/dev/null 2>&1 && [ $n -lt 1200 ]; do sleep 2; n=$((n + 1)); done
echo "--- fine alle $(date +%T) (xnuhost $(pidof xnuhost >/dev/null 2>&1 && echo 'ancora attivo: 40 minuti passati' || echo finito))" >> $D/s24-camlog-err.log
pkill -f "logcat -b main,system,crash -v threadtime -T 1"; pkill -f "/system/bin/dmesg -w"
IN
setsid nohup sh /data/local/tmp/s24-camlog-run.sh s24-camlog-run </dev/null >/dev/null 2>&1 &
sleep 2; cat $D/s24-camlog-err.log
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
if lc -d -t 1 >/dev/null 2>&1; then echo "logcat: ok"; else echo "logcat: NON funziona ($(lc -d -t 1 2>&1 | head -n 1))"; fi
 echo "registrazione fotocamera pronta: parte da sola con xnuhost"
