#!/data/data/com.termux/files/usr/bin/sh
# Dopo una sessione iOS, tornati in One UI: raccoglie i log (s24-log.sh) e li carica nel repository privato
# peppedess/s24-logs, dove Claude li legge da solo. Da Termux, non da root:
#   curl -fsSL https://raw.githubusercontent.com/peppedess/OneOSs24/oneios/tools/s24-dopo.sh | sh
# Serve una volta il token in ~/.s24-token (fine-grained, solo peppedess/s24-logs, Contents: read and write).
RAW=https://raw.githubusercontent.com/peppedess/OneOSs24/oneios
REPO=peppedess/s24-logs
D=$HOME/s24-log-out; rm -rf "$D"
cd "$HOME" || exit 1
curl -fsSL -o s24-log.sh "$RAW/tools/s24-log.sh?$(date +%s)" || { echo "=== FERMATO: download s24-log.sh ==="; exit 1; }
su -c "sh $HOME/s24-log.sh $D" || { echo "=== FERMATO: s24-log.sh ==="; exit 1; }
if [ ! -s "$HOME/.s24-token" ]; then
  echo "=== LOG SALVATI IN Download (manca ~/.s24-token: mandali a mano) ==="; exit 0
fi
TOK=$(cat "$HOME/.s24-token")
P=$(date +%Y-%m-%d)/$(date +%H%M)
ok=0; ko=0
for f in "$D"/*; do
  n=$(basename "$f")
  { printf '{"message":"log %s","content":"' "$P/$n"; base64 -w0 "$f"; printf '"}'; } > "$D/.body"
  code=$(curl -s -o "$D/.resp" -w '%{http_code}' -X PUT -H "Authorization: Bearer $TOK" -H "Accept: application/vnd.github+json" \
    --data-binary @"$D/.body" "https://api.github.com/repos/$REPO/contents/$P/$n")
  if [ "$code" = 201 ] || [ "$code" = 200 ]; then ok=$((ok+1)); echo "caricato: $P/$n"; else ko=$((ko+1)); echo "NON caricato: $n (HTTP $code)"; head -c 300 "$D/.resp"; echo; fi
done
rm -f "$D/.body" "$D/.resp"
if [ $ko = 0 ]; then echo "=== FATTO: $ok file in $REPO/$P. Scrivi a Claude \"fatto\" ==="; else echo "=== $ko file non caricati: i log sono comunque in Download ==="; fi
