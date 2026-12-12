#!/usr/bin/env bash
# Build croaqd-x86_64.AppImage.
#
#   packaging/build-appimage.sh            build into dist/
#   APPIMAGETOOL=/path/to/tool ...          use a local appimagetool
#
# Steps: compile with -O1 (optimised, bounds checks kept), relink with the
# glibc compatibility shim, lay out the AppDir, then pack it.
#
# Run packaging/build-raylib.sh once first for a raylib with both X11 and
# Wayland (croaqd --wayland); the vendor package's library has X11 only.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
PKG="$ROOT/packaging"
WORK="$ROOT/build/appimage"
APPDIR="$WORK/croaqd.AppDir"
DIST="$ROOT/dist"
VERSION="$(sed -n 's/.*"version": *"\([^"]*\)".*/\1/p' project.json)"

echo "==> compiling croaqd $VERSION (-O1)"
c3c build croaqd -O1 --keep-obj --obj-out "$WORK/obj"

echo "==> relinking with glibc shim"
mkdir -p "$WORK"
cc -O2 -fno-builtin -c "$PKG/glibc_compat.c" -o "$WORK/glibc_compat.o"
WRAPS=(acosf asinf sqrtf logf log atan2f fmodf hypotf powf fmod hypot pow
       __isoc23_strtol __isoc23_strtoul __isoc23_sscanf)
WRAP_FLAGS=()
for s in "${WRAPS[@]}"; do WRAP_FLAGS+=("-Wl,--wrap=$s"); done
cc -o "$WORK/croaqd" -pthread "$WORK"/obj/*.o "$WORK/glibc_compat.o" \
   "${WRAP_FLAGS[@]}" -Wl,--gc-sections -s -Wl,-z,relro,-z,now,-z,noexecstack \
   -Llib/raylib6.c3l/linux-x64 -Llib/tinyfiledialogs.c3l/linux-x64 \
   -lraylib -lraygui -lX11 -lXrandr -lXinerama -lXi -lXcursor -ltinyfiledialogs -lm -ldl

MAXV="$(objdump -T "$WORK/croaqd" | grep -o 'GLIBC_[0-9.]*' | sort -uV | tail -1)"
echo "    highest glibc symbol: $MAXV"
case "$MAXV" in
  GLIBC_2.3[5-9]*|GLIBC_2.[4-9]*) echo "error: binary needs $MAXV; add the symbol to glibc_compat.c" >&2
                                   objdump -T "$WORK/croaqd" | grep -E 'GLIBC_2\.(3[5-9]|[4-9])' >&2; exit 1;;
esac

echo "==> laying out AppDir"
rm -rf "$APPDIR"
mkdir -p "$APPDIR/usr/bin" "$APPDIR/usr/share/applications" \
         "$APPDIR/usr/share/icons/hicolor/256x256/apps"
cp "$WORK/croaqd" "$APPDIR/usr/bin/croaqd"
cp -r resources "$APPDIR/usr/resources"
rm -f "$APPDIR/usr/resources/.gitkeep"
cp "$PKG/croaqd.desktop" "$APPDIR/croaqd.desktop"
cp "$PKG/croaqd.desktop" "$APPDIR/usr/share/applications/"
cp "$PKG/croaqd.png" "$APPDIR/croaqd.png"
cp "$PKG/croaqd.png" "$APPDIR/usr/share/icons/hicolor/256x256/apps/"
ln -s croaqd.png "$APPDIR/.DirIcon"
cp "$PKG/AppRun" "$APPDIR/AppRun"
chmod +x "$APPDIR/AppRun"

echo "==> packing"
# A pinned appimagetool release, checked against its published SHA-256 before
# it runs. To update, change both lines (the digest is on the release page).
TOOL_VERSION="1.9.1"
TOOL_SHA256="ed4ce84f0d9caff66f50bcca6ff6f35aae54ce8135408b3fa33abfc3cb384eb0"
TOOL="${APPIMAGETOOL:-$(command -v appimagetool || echo "$WORK/appimagetool-$TOOL_VERSION-x86_64.AppImage")}"
if [ ! -x "$TOOL" ]; then
  curl -fL --retry 3 -o "$TOOL.part" \
    "https://github.com/AppImage/appimagetool/releases/download/$TOOL_VERSION/appimagetool-x86_64.AppImage"
  if ! echo "$TOOL_SHA256  $TOOL.part" | sha256sum -c --quiet -; then
    echo "error: the downloaded appimagetool doesn't match its checksum; not running it" >&2
    rm -f "$TOOL.part"
    exit 1
  fi
  mv "$TOOL.part" "$TOOL"
  chmod +x "$TOOL"
fi
mkdir -p "$DIST"
OUT="$DIST/croaqd-$VERSION-x86_64.AppImage"
# When the tool is itself an AppImage, --appimage-extract-and-run avoids
# needing FUSE to start it.
EXTRA=()
case "$TOOL" in *.AppImage) EXTRA=(--appimage-extract-and-run);; esac
ARCH=x86_64 VERSION="$VERSION" "$TOOL" "${EXTRA[@]}" --no-appstream "$APPDIR" "$OUT"
echo "==> $OUT"
