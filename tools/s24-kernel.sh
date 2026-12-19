#!/system/bin/sh
# Rifà a mano il prelink del kernel come "Update the kernel" dell'app, in una cartella di prova (il kernel in uso non
# si tocca), per leggere le righe d'errore che l'app non mostra. Da root:  su -c "sh s24-kernel.sh"
# Scrive /sdcard/Download/s24-kernel-HHMM.txt
S=/data/local/tmp/oneios; R=$S/runtime; T=/data/local/tmp/s24-prelink-test
O=/sdcard/Download/s24-kernel-$(date +%H%M).txt
{
echo "== runtime"; cat $R/runtime.json 2>/dev/null | head -c 3000; echo
echo "== kernel del runtime"; ls -la $R/kernel $R/kernel/* 2>/dev/null
echo "== cartelle kb (kernelcache di Apple)"; for d in $S/kb $S/kb-*; do [ -d "$d" ] && { echo "$d:"; ls -la "$d"; }; done
echo "== kernel.kc in uso"; ls -la $S/image/kernel.kc* 2>/dev/null
for b in 24B156 24A446; do
  K=$R/kernel/xnu.macho; [ $b = 24A446 ] && [ -f $R/kernel/24A446/xnu.macho ] && K=$R/kernel/24A446/xnu.macho
  L=$R/lib/kb/$b
  for d in $S/kb-$b $S/kb; do
    C=$d/kernelcache.macho; [ -f "$C" ] || continue
    echo; echo "=== prova: kernel $K, coppie $L, kernelcache $C"
    rm -rf $T; mkdir -p $T
    M=""; for f in $L/lead.json $L/user.json; do [ -f $f ] && M="$M --more-reviewed $f"; done
    $R/bin/oneios-tool prelink build --kernel $K --kernelcache $C --profile $L/profile.toml --reviewed $L/reviewed.json $M \
      --pairs $L/pairs.json --stubs $L/stubs.json --xnuprelink $L/match --out $T --no-git > $T.log 2>&1
    echo "uscita: $?"; tail -n 80 $T.log; rm -f $T.log; ls -la $T 2>/dev/null | head
  done
done
rm -rf $T
} > $O 2>&1
chmod 644 $O; am broadcast -a android.intent.action.MEDIA_SCANNER_SCAN_FILE -d "file://$O" >/dev/null 2>&1
grep -E "^=== prova|uscita|error|Error|fail" $O | head -n 20; echo "FILE: $O"
