#!/system/bin/sh
# Da root, PRIMA dello Switch: registra durante la sessione iOS cosa fa lo schermo (kernel: decon/dsim/pannello/
# backlight, e ogni 2 s i valori di sysfs). Il file finisce in /data/local/tmp/oneios/logs/s24-schermo.log, che
# s24-dopo carica da solo. Si ferma da solo dopo 15 minuti.  Uso: su -c "sh s24-schermo.sh"
L=/data/local/tmp/oneios/logs/s24-schermo.log; mkdir -p ${L%/*}
pkill -f "s24-schermo-run" 2>/dev/null
cat > /data/local/tmp/s24-schermo-run.sh <<'IN'
L=/data/local/tmp/oneios/logs/s24-schermo.log
: > $L
dmesg | tail -n 50 >> $L
echo "=== live $(date +%T)" >> $L
dmesg -w 2>/dev/null | grep --line-buffered -iE "decon|dsim|dpu|panel|lcd|backlight|bl_|brightness|drm|disp|ddi|mipi|te_|esd|fb|exynos" >> $L &
D=$!
n=0
while [ $n -lt 450 ]; do
  {
    printf '%s ' "$(date +%T)"
    for f in /sys/class/backlight/panel/brightness /sys/class/backlight/panel/actual_brightness /sys/class/backlight/panel/bl_power \
             /sys/class/drm/card1-DSI-1/dpms /sys/class/drm/card1-DSI-1/enabled /sys/class/lcd/panel/lcd_power /sys/class/lcd/panel/panel_state; do
      [ -e $f ] && printf '%s=%s ' "${f##*/}" "$(cat $f 2>/dev/null | head -c 40 | tr '\n' ' ')"
    done
    printf 'hwc=%s sf=%s xnu=%s\n' "$(getprop init.svc.vendor.hwcomposer-3)" "$(getprop init.svc.surfaceflinger)" "$(pidof xnuhost)"
  } >> $L
  sleep 2; n=$((n + 1))
done
kill $D
IN
setsid nohup sh /data/local/tmp/s24-schermo-run.sh s24-schermo-run </dev/null >/dev/null 2>&1 &
sleep 2; ls /sys/class/lcd/ 2>/dev/null; ls /sys/class/lcd/panel 2>/dev/null | head -40 | tr '\n' ' '; echo; tail -n 3 $L; echo "registrazione avviata: ora premi Switch"
