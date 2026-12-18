#!/bin/bash
# Mesa di iOS 16.5 (libOneiOSRadeonAir, OneiOSRadeonMetal/GL) per l'S24, con le patch di s24/mesa/, in WSL.
#   bash s24-mesa.sh setup          pacchetti, OneiOS v0.1.93, SDK iPhoneOS16.5, Mesa cecc0e9, ld64 con TAPI
#   bash s24-mesa.sh stubs IMG      gli stub di 20F66 dalla systemos.img dell'immagine iOS 16.5 del telefono
#   bash s24-mesa.sh build          Mesa + AIR + GL per arm64-apple-ios16.5 e i due bundle
#   bash s24-mesa.sh addon OLD      il gpuaddon nuovo: OLD (kernel.kc.gpuaddon del telefono) con i bundle rifatti
# Log in ~/oneios-build/s24-mesa-<passo>.log. Ogni passo finisce con "=== OK: ... ===" o "=== FERMATO: ... ===".
set -uo pipefail
B=$HOME/oneios-build; O=$B/oi93; SDK=$B/sdk/iPhoneOS16.5.sdk
FORK=https://raw.githubusercontent.com/peppedess/OneOSs24/oneios
mkdir -p "$B"
step=${1:-}; shift || true
exec > >(tee "$B/s24-mesa-$step.log") 2>&1
ok() { echo "=== OK: $* ==="; exit 0; }
die() { echo "=== FERMATO: $* (log: $B/s24-mesa-$step.log) ==="; exit 1; }
llvm_path() { [ -d /usr/lib/llvm-19/bin ] && export PATH=/usr/lib/llvm-19/bin:$PATH; export PATH=$HOME/.cargo/bin:$PATH; }
patches() {
  for p in $(curl -fsSL "https://api.github.com/repos/peppedess/OneOSs24/contents/s24/mesa?ref=oneios" | grep -o '"name": *"[^"]*\.patch"' | cut -d'"' -f4); do
    curl -fsSL "https://api.github.com/repos/peppedess/OneOSs24/contents/s24/mesa/$p?ref=oneios" -H 'Accept: application/vnd.github.raw' \
      -o "$O/userland/metal-amd/patches/mesa/$p" || die "patch $p"
    echo "patch: $p"
  done
}
env_ios() {
  llvm_path
  export IOS_SDK=$SDK IOS_TBD=$O/out/ios16-tbd IOS_MIN=16.5 IOS_TARGET=arm64-apple-ios16.5 JOBS=$(nproc)
}
case "$step" in
setup)
  sudo apt-get update -q || die "apt update"
  sudo apt-get install -y -q clang-19 lld-19 llvm-19 llvm-19-dev libclang-19-dev meson ninja-build bison flex \
    python3-mako python3-yaml python3-packaging cmake pkg-config libssl-dev libxml2-dev uuid-dev zlib1g-dev \
    patchelf curl git xz-utils || die "apt install"
  llvm_path
  clang --version | head -1
  command -v cargo >/dev/null || die "manca cargo (rustup)"
  if [ ! -d "$O/.git" ]; then
    git clone --depth 1 --branch v0.1.93 https://github.com/akshaynexus/OneiOS "$O" || die "clone OneiOS"
  fi
  if [ ! -f "$SDK/SDKSettings.json" ] && [ ! -f "$SDK/SDKSettings.plist" ]; then
    rm -rf "$B/sdk/theos"; mkdir -p "$B/sdk"
    git clone -q --depth 1 --filter=blob:none --sparse https://github.com/theos/sdks.git "$B/sdk/theos" || die "clone sdks"
    git -C "$B/sdk/theos" sparse-checkout set iPhoneOS16.5.sdk || die "sparse sdk"
    rm -rf "$SDK"; mv "$B/sdk/theos/iPhoneOS16.5.sdk" "$SDK" || die "SDK"
  fi
  echo "SDK: $SDK ($(ls "$SDK" | tr '\n' ' '))"
  cd "$O" || die "cd"
  scripts/setup/get-references.sh mesa-droidvm Jesvi-iOS || die "Mesa (get-references mesa-droidvm Jesvi-iOS)"
  patches
  env_ios
  # cctools-port (ld64) vuole libdispatch: Ubuntu non la impacchetta, la si compila da swift-corelibs-libdispatch.
  echo "libdispatch: header $(ls /usr/include/dispatch/dispatch.h /usr/local/include/dispatch/dispatch.h 2>/dev/null | tr '\n' ' ')lib $(ldconfig -p | grep -o '/[^ ]*libdispatch.so[^ ]*' | tr '\n' ' ')"
  if ! ldconfig -p | grep -q 'libdispatch\.so ' || ! ldconfig -p | grep -q 'libBlocksRuntime\.so '; then
    rm -rf "$B/libdispatch"
    git clone -q --depth 1 --branch swift-6.0.3-RELEASE https://github.com/swiftlang/swift-corelibs-libdispatch.git \
      "$B/libdispatch" || die "clone libdispatch"
    cmake -S "$B/libdispatch" -B "$B/libdispatch/build" -G Ninja -DCMAKE_C_COMPILER=clang -DCMAKE_CXX_COMPILER=clang++ \
      -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX=/usr/local -DBUILD_TESTING=OFF || die "cmake libdispatch"
    ninja -C "$B/libdispatch/build" || die "build libdispatch"
    sudo ninja -C "$B/libdispatch/build" install || die "install libdispatch"
    sudo ldconfig
    ldconfig -p | grep -E 'libdispatch|libBlocksRuntime' || die "libdispatch non trovata da ldconfig"
  fi
  # Un ld64 con TAPI già fatto nella checkout di prima (~/oneios-build/OneiOS): lo si riusa.
  OLDTC=$B/OneiOS/out/ios-toolchain
  if [ ! -x out/ios-toolchain/cctools/bin/ld ] && [ -x "$OLDTC/cctools/bin/ld" ] &&
     "$OLDTC/cctools/bin/ld" -v 2>&1 | grep -q 'TAPI support'; then
    rm -rf out/ios-toolchain; mkdir -p out; cp -a "$OLDTC" out/ios-toolchain && echo "ld64: copiato da $OLDTC"
  fi
  # Una libdispatch fuori dai percorsi del linker (la toolchain di prima): resa visibile in /usr/local/lib.
  for l in libdispatch.so libBlocksRuntime.so; do
    f=$(ldconfig -p | grep -o "/[^ ]*/$l\$" | head -1)
    if [ -n "$f" ] && [ ! -e /usr/local/lib/$l ] && [ ! -e /usr/lib/x86_64-linux-gnu/$l ]; then
      sudo ln -sf "$f" /usr/local/lib/$l && echo "collegata $f"
    fi
  done
  sudo ldconfig
  if [ ! -x out/ios-toolchain/cctools/bin/ld ]; then
    scripts/setup/ios-toolchain.sh --ld || die "ld64 (ios-toolchain.sh --ld)"
  fi
  out/ios-toolchain/cctools/bin/ld -v 2>&1 | head -2
  . scripts/lib/oneios-tool.sh && oneios_tool "$O" || die "oneios-tool"
  echo "oneios-tool: $ONEIOS_TOOL"
  ok "setup"
  ;;
stubs)
  IMG=${1:?manca il percorso della systemos.img}
  cd "$O" || die "cd"; env_ios
  . scripts/lib/oneios-tool.sh && oneios_tool "$O" || die "oneios-tool"
  if [ ! -d out/ios16-cache ] || [ -z "$(ls out/ios16-cache 2>/dev/null)" ]; then
    "$ONEIOS_TOOL" image apfs-copy "$IMG" System/Library/Caches/com.apple.dyld out/ios16-cache || die "apfs-copy"
  fi
  ls -la out/ios16-cache | head
  "$ONEIOS_TOOL" ios tbds --cache out/ios16-cache --out out/ios16-tbd || die "tbds"
  [ -f out/ios16-tbd/usr/lib/libSystem.B.tbd ] || die "stub senza libSystem"
  echo "stub: $(find out/ios16-tbd -name '*.tbd' | wc -l)"
  ok "stubs"
  ;;
build)
  cd "$O" || die "cd"; env_ios
  patches
  ls userland/metal-amd/patches/mesa/
  userland/metal-amd/build.sh mesa || die "Mesa (metal-amd/build.sh mesa)"
  userland/metal-amd/air/build.sh plugin out/metal-amd/build-ios || die "plugin (air/build.sh plugin)"
  ls -la out/metal-amd/OneiOSRadeonMetal.bundle out/metal-amd/gl 2>/dev/null
  cat out/metal-amd/OneiOSRadeonMetal.check.txt 2>/dev/null | tail -3
  ok "build"
  ;;
addon)
  OLD=${1:?manca il kernel.kc.gpuaddon del telefono}
  cd "$O" || die "cd"; env_ios
  . scripts/lib/oneios-tool.sh && oneios_tool "$O" || die "oneios-tool"
  GL=$(ls -d out/metal-amd/gl/OneiOSRadeonGL.bundle 2>/dev/null)
  mkdir -p "$B/s24-addon"
  "$ONEIOS_TOOL" ios addon "$B/s24-addon/kernel.kc.gpuaddon" --merge "$OLD" --replace \
    --metal out/metal-amd/OneiOSRadeonMetal.bundle ${GL:+--gl "$GL"} || die "ios addon"
  ls -la "$B/s24-addon"; cat "$B/s24-addon/kernel.kc.gpuaddon.cdhashes"
  ok "addon: $B/s24-addon/kernel.kc.gpuaddon"
  ;;
update)
  # Patch nuove dal fork, Mesa, addon dall'addon originale OLD, e sul telefono (adb con root): tutto in fila.
  OLD=${1:?manca il kernel.kc.gpuaddon originale del telefono}
  bash "$0" build || die "build"
  bash "$0" addon "$OLD" || die "addon"
  for t in s24-addon-place s24-addon-manifest; do
    curl -fsSL "https://api.github.com/repos/peppedess/OneOSs24/contents/tools/$t.sh?ref=oneios" -H 'Accept: application/vnd.github.raw' -o "$B/$t.sh" || die "$t.sh"
  done
  bash "$B/s24-addon-place.sh"; bash "$B/s24-addon-manifest.sh" || die "addon sul telefono"
  ok "update"
  ;;
*) echo "uso: bash s24-mesa.sh setup | stubs IMG | build | addon OLD | update OLD"; exit 2 ;;
esac
