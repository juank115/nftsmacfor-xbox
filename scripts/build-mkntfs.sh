#!/bin/zsh
# Compila mkntfs (ntfs-3g, GPLv2) universal y estático, sin FUSE, en vendor/
set -euo pipefail
ROOT="${0:A:h:h}"
VER=2022.10.3
URL="https://download.tuxera.com/opensource/ntfs-3g_ntfsprogs-$VER.tgz"
SHA=f20e36ee68074b845e3629e6bced4706ad053804cbaf062fbae60738f854170c
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
curl -fsSL -o "$WORK/src.tgz" "$URL"
echo "$SHA  $WORK/src.tgz" | shasum -a 256 -c -
tar xzf "$WORK/src.tgz" -C "$WORK"
SRC="$WORK/ntfs-3g_ntfsprogs-$VER"
mkdir "$WORK/build" && cd "$WORK/build"
CFLAGS="-O2 -arch arm64 -arch x86_64 -mmacosx-version-min=14.0 -Wno-implicit-function-declaration" \
LDFLAGS="-arch arm64 -arch x86_64 -mmacosx-version-min=14.0" \
"$SRC/configure" --disable-ntfs-3g --disable-crypto --disable-shared --enable-static \
  --without-uuid --without-hd --disable-dependency-tracking > configure.log
make -j8 -C libntfs-3g > make.log 2>&1
make -j8 -C ntfsprogs mkntfs >> make.log 2>&1
mkdir -p "$ROOT/vendor"
cp ntfsprogs/mkntfs "$ROOT/vendor/mkntfs"
cp "$SRC/COPYING" "$ROOT/vendor/COPYING-ntfs-3g.txt"
printf 'mkntfs de ntfs-3g %s (GPLv2)\nCódigo fuente: %s\nSHA-256: %s\nCompilado sin modificaciones con scripts/build-mkntfs.sh\n' "$VER" "$URL" "$SHA" > "$ROOT/vendor/ORIGEN-mkntfs.txt"
echo "Listo: $ROOT/vendor/mkntfs"
