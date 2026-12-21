#!/system/bin/sh
# Da root, PRIMA dello Switch: registra durante la sessione iOS il logcat e il dmesg della fotocamera (provider
# Samsung, RTA/AWB, giroscopio, ISP Pablo), che dopo il ritorno a One UI non ci sono più. I file vanno in
# /data/local/tmp/oneios/logs/ (s24-camlog.log, s24-camdmesg.log), che s24-log mette in s24-altri.
# Si ferma da solo dopo 20 minuti, e ogni file si ferma a 8 MB.  Uso: su -c "sh s24-camlog.sh"
D=/data/local/tmp/oneios/logs; mkdir -p $D
pkill -f s24-camlog-run 2>/dev/null
cat > /data/local/tmp/s24-camlog-run.sh <<'IN'
D=/data/local/tmp/oneios/logs
P='camera|exynoscam|unihal|pablo|irta|imagerta|rtaproc|awb|gyro|sensorndk|sensormanager|asensor|is-sensor|is_sensor|csis|3aa|isp|oneios-camera'
: > $D/s24-camlog.log; : > $D/s24-camdmesg.log
echo "--- logcat da $(date +%T)" >> $D/s24-camlog.log
timeout 1200 logcat -b main,system,crash -v threadtime -T 1 2>&1 | grep --line-buffered -iE "$P" | head -c 8000000 >> $D/s24-camlog.log &
echo "--- dmesg da $(date +%T)" >> $D/s24-camdmesg.log
timeout 1200 dmesg -w 2>&1 | grep --line-buffered -iE "$P" | head -c 8000000 >> $D/s24-camdmesg.log &
wait
IN
setsid nohup sh /data/local/tmp/s24-camlog-run.sh s24-camlog-run </dev/null >/dev/null 2>&1 &
sleep 2; head -2 $D/s24-camlog.log; echo "registrazione fotocamera avviata"
