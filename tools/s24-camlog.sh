#!/system/bin/sh
# Da root, PRIMA dello Switch: registra il logcat e il dmesg della fotocamera (provider Samsung, RTA/AWB,
# giroscopio, ISP Pablo) DURANTE la sessione iOS, che dopo il ritorno a One UI non ci sono più.
# Usa /system/bin/logcat: nel PATH di su c'è un altro logcat ("unexpected argument '-b'", 22/12).
# Aspetta che parta xnuhost (fino a 2 ore) e registra finché xnuhost non finisce (al massimo 40 minuti).
# I file vanno in /data/local/tmp/oneios/logs/ (s24-camlog.log, s24-camdmesg.log, s24-camlog-err.log), che s24-log
# mette in s24-altri; ogni file si ferma a 8 MB.  Uso: su -c "sh s24-camlog.sh"
D=/data/local/tmp/oneios/logs; mkdir -p $D
pkill -f s24-camlog-run 2>/dev/null
cat > /data/local/tmp/s24-camlog-run.sh <<'IN'
D=/data/local/tmp/oneios/logs
P='camera|exynoscam|unihal|pablo|irta|imagerta|rtaproc|awb|gyro|sensorndk|sensormanager|asensor|is-sensor|is_sensor|csis|3aa|isp|icpu|oneios-camera'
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
/system/bin/logcat -b main,system,crash -v threadtime 2>>$D/s24-camlog-err.log | grep --line-buffered -iE "$P" | grep --line-buffered -vE "$N" | head -c 8000000 >> $D/s24-camlog.log &
echo "--- dmesg da $(date +%T)" >> $D/s24-camdmesg.log
/system/bin/dmesg -w 2>>$D/s24-camlog-err.log | grep --line-buffered -iE "$P" | grep --line-buffered -vE "$N" | head -c 8000000 >> $D/s24-camdmesg.log &
n=0
while pidof xnuhost >/dev/null 2>&1 && [ $n -lt 1200 ]; do sleep 2; n=$((n + 1)); done
echo "--- fine alle $(date +%T) (xnuhost $(pidof xnuhost >/dev/null 2>&1 && echo 'ancora attivo: 40 minuti passati' || echo finito))" >> $D/s24-camlog-err.log
pkill -f "/system/bin/logcat -b main,system,crash -v threadtime"; pkill -f "/system/bin/dmesg -w"
IN
setsid nohup sh /data/local/tmp/s24-camlog-run.sh s24-camlog-run </dev/null >/dev/null 2>&1 &
sleep 2; cat $D/s24-camlog-err.log; echo "registrazione fotocamera pronta: parte da sola con xnuhost"
