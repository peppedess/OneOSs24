#!/system/bin/sh
# Da root, con One UI accesa: perche durante iOS lo swap (zram) non viene usato. Scrive /sdcard/Download/s24-swap-HHMM.txt
O=/sdcard/Download/s24-swap-$(date +%H%M).txt
{
echo "== vm"; for k in swappiness watermark_scale_factor min_free_kbytes extra_free_kbytes vfs_cache_pressure page-cluster; do echo "$k=$(cat /proc/sys/vm/$k 2>/dev/null)"; done
echo "== swap"; cat /proc/swaps; for f in comp_algorithm disksize mm_stat; do echo "zram0 $f: $(cat /sys/block/zram0/$f 2>/dev/null)"; done
echo "== cgroup mounts"; mount | grep -E "cgroup|memcg"
echo "== memcg v1 (/dev/memcg)"; for d in /dev/memcg /dev/memcg/apps /dev/memcg/system; do [ -d $d ] && echo "$d: swappiness=$(cat $d/memory.swappiness 2>/dev/null) limit=$(cat $d/memory.limit_in_bytes 2>/dev/null) soft=$(cat $d/memory.soft_limit_in_bytes 2>/dev/null)"; done
echo "== cgroup v2 root"; ls /sys/fs/cgroup | head -40; cat /sys/fs/cgroup/cgroup.subtree_control 2>/dev/null
echo "== app OneOS e la shell"; for p in $(pidof com.fahadali.oneos) $$; do echo "--- $p $(cat /proc/$p/comm)"; cat /proc/$p/cgroup; done
echo "== oneios_session"; ls /sys/fs/cgroup/oneios_session 2>/dev/null | head -30
echo "== processi Samsung di memoria"; ps -A -o NAME 2>/dev/null | grep -iE "lmkd|kswapd|perf|mars|chimera|memory|swap|kperfmon|oom" | sort | uniq -c
echo "== getprop memoria"; getprop | grep -iE "swap|zram|lmk|ram_plus|ramplus|memory|chimera" | head -40
} > $O 2>&1
chmod 644 $O; echo $O
