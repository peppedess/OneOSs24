#!/data/data/com.termux/files/usr/bin/sh
# Tutto quello che serve dopo un aggiornamento del runtime (o quando Claude cambia qualcosa), con iOS spento.
# Da Termux, non da root (chiede su da solo):
#   curl -fsSL https://raw.githubusercontent.com/peppedess/OneOSs24/oneios/tools/s24-tutto.sh | sh
# 1. legge la versione del runtime installato dall'app;
# 2. installa l'ultima build xnuhost-s24-<versione>-N del fork (GPU, idle-poll, profilo S24 Exynos dentro xnuhost;
#    ikernel-gpuhost e oneios-camera del fork nel runtime, con restamp);
# 3. rimette il gpuaddon dell'ultima release mesa-s24-* (la Mesa per l'Xclipse);
# 4. riscrive xnuhost.conf: toglie le righe che ora dà xnuhost e aggiunge quelle di s24/xnuhost-extra.conf del fork
#    (le prove del momento, decise da Claude).
set -e
FORK=peppedess/OneOSs24
RAW=https://raw.githubusercontent.com/$FORK/oneios
API=https://api.github.com/repos/$FORK
S=/data/local/tmp/oneios; C=$S/config/xnuhost.conf
W=$HOME/s24-tutto; rm -rf "$W"; mkdir -p "$W"; cd "$W"
fail() { echo "=== FERMATO: $* ==="; exit 1; }

V=$(su -c "cat $S/runtime/runtime.json" | grep -m1 '"version"' | sed 's/.*"version": *"\([^"]*\)".*/\1/')
[ -n "$V" ] || fail "non trovo la versione del runtime (l'app l'ha scaricato?)"
echo "runtime installato: $V"

# i tag per prefisso (matching-refs: tutti, anche quando le release delle APK sono centinaia)
tags() { curl -fsSL "$API/git/matching-refs/tags/$1?t=$(date +%s)" | grep -o "\"ref\": *\"refs/tags/[^\"]*\"" | sed 's|.*refs/tags/\([^"]*\)"$|\1|'; }
X=${S24_X:-$(tags "xnuhost-s24-$V-" | sort -t- -k4 -n | tail -n 1)}
[ -n "$X" ] || fail "per il runtime $V non c'è ancora una build xnuhost-s24: scrivi a Claude \"runtime $V\""
M=$(tags "mesa-s24-$V-" | sort -t- -k4 -n | tail -n 1)
[ -n "$M" ] || M=$(tags "mesa-s24-" | sort -t- -k3,3V -k4,4n | tail -n 1)
echo "xnuhost: $X"; echo "mesa:    $M"

# 2. xnuhost e gpuctl
R=https://github.com/$FORK/releases/download/$X
for f in xnuhost gpuctl SHA256SUMS; do curl -fsSL -o $f "$R/$f" || fail "download $f"; done
curl -fsSL -o ikernel-gpuhost "$R/ikernel-gpuhost" 2>/dev/null || sed -i '/ikernel-gpuhost/d' SHA256SUMS
curl -fsSL -o oneios-camera "$R/oneios-camera" 2>/dev/null || sed -i '/oneios-camera/d' SHA256SUMS
# Solo i file scaricati qui: la build porta anche s24-bench, che scarica s24-bench.sh.
grep -E " (xnuhost|gpuctl|ikernel-gpuhost|oneios-camera)$" SHA256SUMS > SHA256SUMS.qui
sha256sum -c SHA256SUMS.qui || fail "checksum di $X"
su -c "cp $W/xnuhost /data/local/tmp/xnuhost-new && cp $W/gpuctl /data/local/tmp/gpuctl-new && \
chmod 755 /data/local/tmp/xnuhost-new /data/local/tmp/gpuctl-new && sh /data/local/tmp/oneios-patch.sh" || fail "installazione di xnuhost"

# 2b. ikernel-gpuhost del fork (iKernel: lo schermo sull Exynos); l originale salvato una volta fuori dal runtime,
# poi runtime.sha256/runtime.ids aggiornati (lo switch rifiuta un file del runtime cambiato)
G=$S/runtime/bin/ikernel-gpuhost; O=/data/local/tmp/ikernel-gpuhost.orig
if [ -s ikernel-gpuhost ]; then
  curl -fsSL -o s24-restamp.sh "$RAW/tools/s24-restamp.sh" || fail "download s24-restamp.sh"
  su -c "rm -f $G.orig; [ -f $O ] || cp -p $G $O; cat $W/ikernel-gpuhost > $G && sh $W/s24-restamp.sh bin/ikernel-gpuhost" || fail "installazione di ikernel-gpuhost"
  echo "ikernel-gpuhost: del fork"
fi

# 2c. oneios-camera del fork (il giroscopio finto per libIRTA); l originale salvato una volta, poi il restamp
K=$S/runtime/bin/oneios-camera; KO=/data/local/tmp/oneios-camera.orig
if [ -s oneios-camera ]; then
  [ -s s24-restamp.sh ] || curl -fsSL -o s24-restamp.sh "$RAW/tools/s24-restamp.sh" || fail "download s24-restamp.sh"
  su -c "[ -f $KO ] || cp -p $K $KO; cat $W/oneios-camera > $K && sh $W/s24-restamp.sh bin/oneios-camera" || fail "installazione di oneios-camera"
  echo "oneios-camera: del fork"
fi

# 3. gpuaddon: solo per il motore hosted XNU, e solo se chiesto (S24_ADDON=1). Con iKernel non serve, e la Mesa
# del gpuaddon è fatta per il kernel hosted di 27.2.1: non va toccata un'immagine 27.3.
if [ "${S24_ADDON:-0}" = 1 ]; then
  curl -fsSL -o s24-addon-phone.sh "$RAW/tools/s24-addon-phone.sh" || fail "download s24-addon-phone.sh"
  sh s24-addon-phone.sh "$M" || fail "installazione del gpuaddon $M"
else
  echo "gpuaddon: saltato (serve solo a hosted XNU; S24_ADDON=1 per metterlo)"
fi

# 4. configurazione
curl -fsSL -o extra.conf "$RAW/s24/xnuhost-extra.conf" || : > extra.conf
su -c "sed -i -E '/^(gpu|ram-heap|boot-args-add|idle-poll-us|cpu-ui-hold-ms|cpu-fast-first|width|height|scale|hz|hw-backend-display|hw-backend-thermal|astc)=/d' $C && \
grep -v '^#' $W/extra.conf | grep -v '^\$' >> $C; true" || fail "configurazione"
echo "--- $C"; su -c "cat $C"
echo "=== PRONTO: $X, $M (runtime $V) ==="
