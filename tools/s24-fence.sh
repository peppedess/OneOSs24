#!/system/bin/sh
# Diagnosi della sessione iOS sull'S24: GPU, fence, crash. Scrive /sdcard/Download/s24-fence-HHMM.txt
S=/data/local/tmp/oneios/session; L=$S/xnuhost.log
O=/sdcard/Download/s24-fence-$(date +%H%M).txt
{
echo "== versione xnuhost"; sha256sum /data/local/tmp/oneios/runtime/bin/xnuhost
echo "== config"; cat /data/local/tmp/oneios/config/xnuhost.conf
echo "== GPU vista dal guest"
grep -E "the guest is told|gfx [0-9]+[.][0-9]+" $L | head -n 3 | cut -c1-400
grep -E "RM I DEV screen|radeonsi|screen initialization" $L | head -n 5
echo "== conteggi"
echo "invii falliti: $(grep -c 'submission failed' $L)"
echo "fence BO host: $(grep -c 'one-page host BO' $L)"
echo "crash chronod: $(grep -c 'chronod.*CRASH' $L)"
echo "crash totali: $(grep -c 'crashed:' $L)"
echo "ReportCrash nei top: $(grep 'oneios-cpu: ' $L | grep -c ReportCrash)"
echo "fence timeout: $(grep -oE 'fence timeouts [+][1-9][0-9]*' $L | wc -l)"
echo "== chi va in crash"; grep -oE "crashed: [^.]+" $L | sort | uniq -c | sort -rn | head -n 15
echo "== errori GPU"; grep -iE "amdgpu.*(fail|refused|error|EINVAL)|GPU hang|ring.*timeout|guilty" $L | sort | uniq -c | sort -rn | head -n 20
echo "== report GPU del guest"; grep "oneios-gpu-report" $L | tail -n 10
echo "== host GPU"; grep -E "gpu: [0-9]+ s host" $L | tail -n 8
echo "== frame"; grep "frame: 10 s" $L | tail -n 8 | cut -c1-200
echo "== CPU iOS"; grep "oneios-cpu: " $L | tail -n 6
echo "== pipeline e crash GPU"; grep -E "RM [EFW] |PSO pipeline|CRASH|sheng-exc: pc=|sheng-ubt" $L | head -n 60
echo "== coda xnuhost"; tail -n 60 $L
} > $O 2>&1
head -n 45 $O; echo; echo "FILE: $O"
