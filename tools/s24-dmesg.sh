#!/system/bin/sh
# Registra il dmesg della GPU durante una sessione iOS.  su -c "sh s24-dmesg.sh start|stop"
P=/data/local/tmp/s24-dmesg.pid; O=/sdcard/Download/s24-dmesg-live.txt
case "$1" in
start)
  [ -f $P ] && kill $(cat $P) 2>/dev/null
  dmesg -c >/dev/null 2>&1 || true   # svuota il buffer: nel file solo la sessione nuova
  ( dmesg -w | grep --line-buffered -vE 'SHUB|Input Booster|servicemanager|audit:|cs35l43|abox|dapm' > $O ) &
  echo $! > $P; sleep 1
  kill -0 $(cat $P) 2>/dev/null && echo "avviato (file: $O)" || echo "non partito"
  ;;
stop)
  [ -f $P ] && { pkill -P $(cat $P) 2>/dev/null; kill $(cat $P) 2>/dev/null; rm -f $P; }
  echo "fermato: $(wc -l < $O) righe in $O"
  ;;
*) echo "uso: start | stop" ;;
esac
