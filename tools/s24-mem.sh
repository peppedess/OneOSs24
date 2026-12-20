#!/system/bin/sh
# Da root, PRIMA dello Switch: registra la memoria durante la sessione iOS (ogni 5 s i totali, ogni 30 s i 25
# processi che ne usano di più). Il file va in /data/local/tmp/oneios/logs/s24-mem.log, che s24-dopo carica.
# Si ferma da solo dopo 20 minuti.  Uso: su -c "sh s24-mem.sh"
L=/data/local/tmp/oneios/logs/s24-mem.log; mkdir -p ${L%/*}
pkill -f s24-mem-run 2>/dev/null
cat > /data/local/tmp/s24-mem-run.sh <<'IN'
L=/data/local/tmp/oneios/logs/s24-mem.log
: > $L
n=0
while [ $n -lt 240 ]; do
  awk -v t="$(date +%T)" '/^(MemAvailable|MemFree|Cached|Shmem|AnonPages|SwapFree|SwapTotal|Mlocked|Unevictable|KReclaimable|SUnreclaim):/{v[$1]=int($2/1024)}
    END{printf "%s avail %d free %d cached %d shmem %d anon %d mlock %d swapfree %d/%d slab_unrecl %d\n", t, v["MemAvailable:"], v["MemFree:"], v["Cached:"], v["Shmem:"], v["AnonPages:"], v["Mlocked:"], v["SwapFree:"], v["SwapTotal:"], v["SUnreclaim:"]}' /proc/meminfo >> $L
  if [ $((n % 6)) = 0 ]; then
    echo "--- top RSS (MiB) $(date +%T), processi: $(ls -d /proc/[0-9]* | wc -l)" >> $L
    for f in /proc/[0-9]*/status; do awk '/^Name:/{n=$2} /^VmRSS:/{r=$2} /^RssShmem:/{s=$2} END{if(r>20000) printf "%6d %6d %s\n", r/1024, s/1024, n}' $f 2>/dev/null; done | sort -rn | head -25 >> $L
    cat /sys/block/zram0/mm_stat 2>/dev/null | awk '{printf "zram: orig %d MiB, compr %d MiB\n", $1/1048576, $2/1048576}' >> $L
  fi
  sleep 5; n=$((n + 1))
done
IN
setsid nohup sh /data/local/tmp/s24-mem-run.sh s24-mem-run </dev/null >/dev/null 2>&1 &
sleep 2; head -3 $L; echo "registrazione memoria avviata: ora premi Switch"
