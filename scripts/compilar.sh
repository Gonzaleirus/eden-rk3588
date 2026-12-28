#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# compilar.sh VARIANTE(base|lto)  -- corre dentro de un contenedor debian:trixie ARM64
set -euo pipefail
R=$(cd "$(dirname "$0")/.." && pwd); V=${1:-base}
set -a; . "$R/version.conf"; set +a
export DEBIAN_FRONTEND=noninteractive
apt-get update
apt-get install -y build-essential cmake ninja-build ccache git curl ca-certificates gnupg pkg-config python3 \
  glslang-tools nasm autoconf libtool qt6-base-dev qt6-base-private-dev qt6-charts-dev qt6-wayland \
  libsdl2-dev libavcodec-dev libavfilter-dev libavutil-dev libswscale-dev libssl-dev libusb-1.0-0-dev \
  libudev-dev libpulse-dev libasound2-dev libva-dev libvdpau-dev libvulkan-dev libxkbcommon-dev \
  libwayland-dev liblz4-dev libzstd-dev zlib1g-dev libenet-dev libhidapi-dev libopus-dev
curl -fsSL https://apt.llvm.org/llvm-snapshot.gpg.key -o /etc/apt/trusted.gpg.d/llvm.asc
echo "deb http://apt.llvm.org/trixie/ llvm-toolchain-trixie-$LLVM_VER main" > /etc/apt/sources.list.d/llvm.list
apt-get update
apt-get install -y clang-$LLVM_VER lld-$LLVM_VER llvm-$LLVM_VER

# codigo oficial limpio + nuestros parches encima
rm -rf /tmp/eden && git clone --depth 1 --branch "$EDEN_REF" "$EDEN_REPO" /tmp/eden && cd /tmp/eden
[ "$(git rev-parse HEAD)" = "$EDEN_COMMIT" ] || { echo "el commit no coincide: $(git rev-parse HEAD)"; exit 1; }
{ grep -vE '^\s*(#|$)' "$R/patches/series" || true; } | while read -r p; do echo "parche $p"; git apply --index "$R/patches/$p"; done

curl -fL "https://github.com/Eden-CI/PGO/releases/download/$PGO_TAG/eden.profdata" -o /tmp/eden.profdata
SUMA=$(sha256sum /tmp/eden.profdata | cut -d' ' -f1); echo "perfil PGO sha256=$SUMA"
[ -z "$PGO_SHA256" ] || [ "$SUMA" = "$PGO_SHA256" ] || { echo "el perfil cambio"; exit 1; }

F="$CPU_FLAGS -fprofile-use=/tmp/eden.profdata -Wno-backend-plugin -Wno-profile-instr-unprofiled -Wno-profile-instr-out-of-date"
LTO=OFF; [ "$V" = lto ] && LTO=ON
export CCACHE_DIR=${CCACHE_DIR:-/tmp/ccache} CCACHE_MAXSIZE=2G
cmake -S . -B build -G Ninja -DCMAKE_BUILD_TYPE=Release -DENABLE_LTO=$LTO \
  -DCMAKE_C_COMPILER=clang-$LLVM_VER -DCMAKE_CXX_COMPILER=clang++-$LLVM_VER \
  -DCMAKE_AR=/usr/bin/llvm-ar-$LLVM_VER -DCMAKE_RANLIB=/usr/bin/llvm-ranlib-$LLVM_VER \
  -DCMAKE_C_FLAGS="$F" -DCMAKE_CXX_FLAGS="$F" -DCMAKE_EXE_LINKER_FLAGS="-fuse-ld=lld-$LLVM_VER" \
  -DCMAKE_C_COMPILER_LAUNCHER=ccache -DCMAKE_CXX_COMPILER_LAUNCHER=ccache \
  -DCMAKE_JOB_POOLS=enlace=1 -DCMAKE_JOB_POOL_LINK=enlace \
  -DBUILD_TESTING=OFF -DYUZU_TESTS=OFF -DYUZU_CMD=OFF -DYUZU_ROOM_STANDALONE=OFF \
  -DENABLE_UPDATE_CHECKER=OFF -DENABLE_QT_TRANSLATION=OFF -DUSE_DISCORD_PRESENCE=OFF \
  -DYUZU_USE_BUNDLED_QT=OFF -DYUZU_USE_BUNDLED_SDL2=OFF -DYUZU_USE_BUNDLED_FFMPEG=OFF \
  -DYUZU_USE_BUNDLED_SIRIT=ON -DYUZU_DISABLE_LLVM=ON
cmake --build build --target yuzu -j3

# paquete autonomo: binario + bibliotecas que ROCKNIX no trae; graficos, wayland y glibc son los del sistema
P=/tmp/paquete/eden-propio; rm -rf /tmp/paquete; mkdir -p $P/bin $P/lib $P/plugins
cp build/bin/eden $P/bin/eden; llvm-strip-$LLVM_VER $P/bin/eden
Q=/usr/lib/aarch64-linux-gnu/qt6/plugins
for d in platforms wayland-shell-integration wayland-decoration-client wayland-graphics-integration-client imageformats iconengines tls; do
  [ -d $Q/$d ] && cp -a $Q/$d $P/plugins/
done
SISTEMA='^(ld-linux.*|libc|libm|libdl|librt|libpthread|libresolv|libstdc\+\+|libgcc_s|libvulkan|libwayland-[a-z]+|libdrm|libgbm|libEGL|libGLESv2|libmali)[.-]'
for f in $P/bin/eden $(find $P/plugins -name '*.so'); do ldd $f; done | awk '$2=="=>" && $3 ~ /^\// {print $1, $3}' | sort -u |
  while read -r n ruta; do echo "$n" | grep -qE "$SISTEMA" || cp -L "$ruta" "$P/lib/$n"; done
cat > $P/AppRun <<'FIN'
#!/bin/sh
D=$(dirname "$(readlink -f "$0")")
export LD_LIBRARY_PATH="$D/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}" QT_PLUGIN_PATH="$D/plugins"
exec "$D/bin/eden" "$@"
FIN
chmod +x $P/AppRun
{ cat "$R/version.conf"; echo "variante=$V"; clang-$LLVM_VER --version | head -1; echo "PGO_SHA256_usado=$SUMA"; dpkg -l | awk '/^ii/{print $2"="$3}' | grep -E '^(libqt6core|libsdl2|libavcodec|cmake)'; } > $P/RECETA.txt
mkdir -p "$R/salida"; tar -C /tmp/paquete -czf "$R/salida/eden-propio-$EDEN_REF-$V.tar.gz" eden-propio
