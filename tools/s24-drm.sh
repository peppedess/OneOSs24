#!/system/bin/sh
# Diagnosi per iKernel sull'S24 Exynos (da root, con One UI accesa): chi tiene lo schermo (DRM), come si chiama il
# composer di Samsung, quali card DRM ci sono e dove sono i log dello switch. Scrive /sdcard/Download/s24-drm-HHMM.txt
O=/sdcard/Download/s24-drm-$(date +%H%M).txt
{
echo "== servizi display (init.svc)"; getprop | grep -iE "init\.svc\..*(composer|surfaceflinger|display|hwc|gralloc|allocator)"
echo "== .rc che nominano il composer"
for f in /system/etc/init/*.rc /vendor/etc/init/*.rc /odm/etc/init/*.rc /system_ext/etc/init/*.rc; do
  [ -f "$f" ] && grep -l -iE "composer|hwc" "$f" 2>/dev/null; done | while read f; do echo "--- $f"; grep -n -iE "^service|critical|class|user|group|disabled|oneshot" "$f" | head -20; done
echo "== /dev/dri"; ls -la /dev/dri
echo "== connettori"; for c in /sys/class/drm/card*-*; do [ -e "$c/status" ] && echo "$c: $(cat $c/status) $(cat $c/enabled 2>/dev/null) modes: $(head -3 $c/modes 2>/dev/null | tr '\n' ' ')"; done
echo "== driver delle card"; for c in /sys/class/drm/card[0-9]; do echo "$c: $(readlink $c/device/driver)"; done
echo "== chi ha aperto /dev/dri/card*"
for p in /proc/[0-9]*; do for fd in $p/fd/*; do l=$(readlink $fd 2>/dev/null); case "$l" in /dev/dri/card*) echo "$(cat $p/comm 2>/dev/null)[${p#/proc/}] -> $l";; esac; done; done | sort | uniq -c
echo "== log dello switch e della sessione (ultimi 30 minuti)"
find /data/local/tmp/oneios /data/local/tmp -maxdepth 4 -type f \( -name "*switch*" -o -name "*outcome*" -o -name "*.log" \) -mmin -60 2>/dev/null | head -30
for f in $(find /data/local/tmp/oneios -maxdepth 4 -type f -name "*switch*" -mmin -60 2>/dev/null | head -5); do echo "===== $f"; tail -n 120 "$f"; done
} > $O 2>&1
chmod 644 $O; echo "$O"
