#!/usr/bin/env bash
# Build raylib 6.0 for Linux with both GLFW backends (X11 and Wayland) and
# install it into lib/raylib6.c3l/linux-x64/libraylib.a.
#
#   packaging/build-raylib.sh
#
# The prebuilt library in the raylib6 vendor package only has X11. GLFW 3.4
# can carry both and pick one when the app starts; it loads the Wayland
# libraries itself only when it uses them, so the binary doesn't link them.
#
# Build needs: cc, make, wayland-scanner, and the development headers for
# wayland-client, wayland-cursor, wayland-egl, wayland-protocols, xkbcommon
# and the X11 libraries (Xrandr, Xinerama, Xi, Xcursor).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
WORK="$ROOT/build/raylib"
DEST="$ROOT/lib/raylib6.c3l/linux-x64"

# A pinned release, checked against this SHA-256 before it's built. To update,
# change both lines and check the bindings in lib/raylib6.c3l still match.
RAYLIB_VERSION="6.0"
RAYLIB_SHA256="2b3ee1e2120c7a0796b33062c7e9a694dd8a8caa56a96319ac8c8ecf54a90d0b"

if [ ! -d "$DEST" ]; then
  echo "error: $DEST not found; install the raylib6 vendor package into lib/ first" >&2
  exit 1
fi

mkdir -p "$WORK"
cd "$WORK"
TARBALL="raylib-$RAYLIB_VERSION.tar.gz"
if [ ! -f "$TARBALL" ]; then
  echo "==> downloading raylib $RAYLIB_VERSION"
  curl -fsSL -o "$TARBALL.part" "https://github.com/raysan5/raylib/archive/refs/tags/$RAYLIB_VERSION.tar.gz"
  mv "$TARBALL.part" "$TARBALL"
fi
echo "$RAYLIB_SHA256  $TARBALL" | sha256sum -c -

rm -rf "raylib-$RAYLIB_VERSION"
tar xzf "$TARBALL"
SRC="raylib-$RAYLIB_VERSION/src"

# raylib only turns off GLFW's framebuffer scaling on Wayland when the build
# has no X11. With both backends in, decide when the app runs instead, so a
# scaled Wayland screen doesn't get a framebuffer bigger than the window.
sed -i 's|#if defined(_GLFW_WAYLAND) \&\& !defined(_GLFW_X11)\(.*\)$|#if defined(_GLFW_WAYLAND)\1\n        if (glfwGetPlatform() == GLFW_PLATFORM_WAYLAND)|' \
    "$SRC/platforms/rcore_desktop_glfw.c"
grep -q 'if (glfwGetPlatform() == GLFW_PLATFORM_WAYLAND)$' "$SRC/platforms/rcore_desktop_glfw.c" \
  || { echo "error: the Wayland scaling patch didn't apply; check rcore_desktop_glfw.c" >&2; exit 1; }

echo "==> building (X11 + Wayland)"
make -C "$SRC" -j"$(nproc)" PLATFORM=PLATFORM_DESKTOP RAYLIB_LIBTYPE=STATIC \
     GLFW_LINUX_ENABLE_X11=TRUE GLFW_LINUX_ENABLE_WAYLAND=TRUE >/dev/null

if [ -f "$DEST/libraylib.a" ] && [ ! -f "$DEST/libraylib.a.x11-only" ]; then
  cp "$DEST/libraylib.a" "$DEST/libraylib.a.x11-only"
fi
cp "$SRC/libraylib.a" "$DEST/libraylib.a"
echo "==> installed $DEST/libraylib.a ($(strings "$DEST/libraylib.a" | grep -m1 '^3\.4\.0 '))"
