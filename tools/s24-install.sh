#!/system/bin/sh
# Installa xnuhost e gpuctl di una release xnuhost-s24-* del fork e imposta la configurazione GPU.
#   su -c "sh s24-install.sh TAG [apps|tutti]"
# apps  = Metal solo alle app (stabile: chronod resta sulla CPU)
# tutti = Metal a tutti i processi (per le prove)
set -e
T=${1:?manca il tag, es. xnuhost-s24-0.1.93-4}; M=${2:-apps}
R=https://github.com/peppedess/OneOSs24/releases/download/$T
W=/data/local/tmp/s24-dl; rm -rf $W; mkdir -p $W; cd $W
CURL=$(command -v curl || echo /data/data/com.termux/files/usr/bin/curl)
for f in xnuhost gpuctl SHA256SUMS; do $CURL -fsSL -o $f "$R/$f"; done
sha256sum -c SHA256SUMS
cp xnuhost /data/local/tmp/xnuhost-new; cp gpuctl /data/local/tmp/gpuctl-new
chmod 755 /data/local/tmp/xnuhost-new /data/local/tmp/gpuctl-new
sh /data/local/tmp/oneios-patch.sh
C=/data/local/tmp/oneios/config/xnuhost.conf
sed -i '/^gpu=/d;/^ram-heap=/d;/^boot-args-add=/d' $C
echo ram-heap=1 >> $C
[ "$M" = apps ] && echo boot-args-add=droidvm-gpu-clients=@apps >> $C
echo "--- $C"; cat $C
echo "=== PRONTO: $T ($M) ==="
