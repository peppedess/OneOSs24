set -e
cd /tmp/hb
BUILD=/tmp/hb SRC=/tmp/mesa HERE=/tmp/st t=/tmp/st/out
mkdir -p $t
obj=src/gallium/targets/oneios-radeonsi/liboneios_radeonsi.so.p/oneios_radeonsi.c.o
cmd=$(ninja -t commands "$obj" | tail -1)
flags=$(printf '%s\n' "$cmd" | tr ' ' '\n' | grep -E '^-(I|D|std=|f)' | grep -v -e '-fdiagnostics' -e '-fvisibility' | sed "s|^-I\([^/]\)|-I$BUILD/\1|")
link_cmd=$(ninja -t commands src/gallium/targets/oneios-radeonsi/liboneios_radeonsi.so | tail -1)
libs=$(printf '%s\n' "$link_cmd" | tr ' ' '\n' | grep -E '^(src/.*\.a|/.*\.so(\.[0-9]+)*|-l.*|-pthread)$' | grep -v -E 'libdrm\.so|^-ldrm$' | sed "s|^src/|$BUILD/src/|")
objs=""
: > $t/build.log
for src in $HERE/s24_test.c $SRC/src/oneios/oneios_drm.c $SRC/src/gallium/targets/oneios-radeonsi/oneios_radeonsi.c $SRC/src/virtio/vdrm/vdrm.c $SRC/src/virtio/vdrm/vdrm_darwin.c $SRC/src/amd/common/virtio/amdgpu_virtio.c $SRC/src/amd/common/virtio/amdgpu_virtio_bo.c $SRC/src/amd/common/virtio/amdgpu_virtio_device.c $SRC/src/gallium/winsys/amdgpu/drm/amdgpu_winsys.c /tmp/compat/stubs.c; do
  o="$t/$(basename $src).o"
  cc -c -o "$o" -g -O1 -Wall -Wno-unused-parameter -Werror=implicit-function-declaration $flags -include /tmp/compat/compat.h -DHAVE_VDRM_DARWIN -DHAVE_AMDGPU_VIRTIO -DENABLE_DRM_AMDGPU -I$HERE/fake-iokit -I$SRC/src/oneios -I$SRC/src -I$SRC/src/amd/common -I$SRC/src/virtio -I$SRC/src/gallium/targets/oneios-radeonsi -I$SRC/src/gallium/winsys/amdgpu/drm -I/usr/include/libdrm "$src" >> $t/build.log 2>&1 || { echo "FAIL $src"; grep -m8 error $t/build.log; exit 1; }
  objs="$objs $o"
done
c++ -o $t/s24_test -Wl,--allow-multiple-definition $objs -Wl,--start-group $libs -Wl,--end-group $(pkg-config --libs libdrm_amdgpu) -lpthread -lm -ldl >> $t/build.log 2>&1 || { grep -m10 -E "error|undefined" $t/build.log; exit 1; }
echo LINKED
