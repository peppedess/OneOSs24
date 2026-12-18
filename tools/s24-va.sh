# S24: le mappature GPU dell'ospite (righe "gpu: va" di xnuhost) e i page fault del kernel, in un file solo.
# Da root, dopo la prova:  su -c "sh $HOME/s24-va.sh"
L=/data/local/tmp/oneios/session/xnuhost.log
D=/sdcard/Download/s24-dmesg-live.txt
O=/sdcard/Download/s24-va-$(date +%H%M).txt
{
  echo "== page fault (dmesg)"
  grep -a -A8 "page fault" $D | grep -aE "page fault|address|client ID|PERMISSION|RW:"
  echo "== reset (dmesg)"
  grep -ac "GPU reset(" $D
  echo "== mappature (xnuhost)"
  grep -a "gpu: va \|gpu: amdgpu: context .*GEM_VA" $L
} > $O 2>&1
gzip -f $O
ls -la $O.gz
