#!/data/data/com.termux/files/usr/bin/sh
# I benchmark del proprietario di OneiOS (bench/home.seq: gli swipe; bench/appspam.seq: apri e chiudi le app) sul
# telefono, senza PC. Da Termux, non da root (chiede su da solo), con iOS spento e PRIMA dello Switch:
#   curl -fsSL https://raw.githubusercontent.com/peppedess/OneOSs24/oneios/tools/s24-bench.sh | sh
# Scarica s24-bench (dalla build xnuhost-s24 del runtime installato) e i due .seq di OneiOS, e lo lascia in attesa.
# In iOS: sblocca, resta sulla PRIMA pagina della Home, premi VOLUME SU tre volte di fila e non toccare più nulla
# per circa due minuti e mezzo (20 s fermo, swipe 30 s, 20 s fermo, app 40 s, 20 s fermo).
# Il diario va in /data/local/tmp/oneios/logs/s24-bench.log, che s24-log riassume e s24-dopo carica.
set -e
FORK=peppedess/OneOSs24
API=https://api.github.com/repos/$FORK
S=/data/local/tmp/oneios
B=/data/local/tmp/s24-bench.d
fail() { echo "=== FERMATO: $* ==="; exit 1; }
W=$HOME/s24-bench; rm -rf "$W"; mkdir -p "$W"; cd "$W"

V=$(su -c "cat $S/runtime/runtime.json" | grep -m1 '"version"' | sed 's/.*"version": *"\([^"]*\)".*/\1/')
[ -n "$V" ] || fail "non trovo la versione del runtime"
tags() { curl -fsSL "$API/git/matching-refs/tags/$1?t=$(date +%s)" | grep -o "\"ref\": *\"refs/tags/[^\"]*\"" | sed 's|.*refs/tags/\([^"]*\)"$|\1|'; }
X=${S24_X:-$(tags "xnuhost-s24-$V-" | sort -t- -k4 -n | tail -n 1)}
[ -n "$X" ] || fail "nessuna build xnuhost-s24 per il runtime $V"
curl -fsSL -o s24-bench "https://github.com/$FORK/releases/download/$X/s24-bench" || fail "la build $X non ha s24-bench"
curl -fsSL -o SHA256SUMS "https://github.com/$FORK/releases/download/$X/SHA256SUMS"
grep " s24-bench$" SHA256SUMS | sha256sum -c - >/dev/null || fail "s24-bench scaricato male"
for f in home appspam; do
  curl -fsSL -o $f.seq "https://raw.githubusercontent.com/akshaynexus/OneiOS/main/bench/$f.seq?t=$(date +%s)" || fail "manca bench/$f.seq"
done
su -c "pkill -f s24-bench.d/s24-bench 2>/dev/null; mkdir -p $B $S/logs && cp $W/s24-bench $W/home.seq $W/appspam.seq $B/ && chmod 755 $B/s24-bench && : > $S/logs/s24-bench.log && setsid nohup $B/s24-bench -n 5 -i 20 $B/home.seq $B/appspam.seq </dev/null >/dev/null 2>&1 &"
sleep 2
su -c "cat $S/logs/s24-bench.log"
su -c "grep -q 'waiting: volume up' $S/logs/s24-bench.log" || fail "s24-bench non è partito"
echo "=== PRONTO ($X): premi Switch. In iOS: prima pagina della Home, VOLUME SU 3 volte, poi non toccare per 2,5 minuti ==="
