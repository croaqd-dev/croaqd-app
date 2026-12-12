// glibc_compat.c: lets the AppImage run on older Linux systems.
//
// Building on a new distro makes the linker pick the newest glibc symbol
// versions (e.g. atan2f@GLIBC_2.43). Older systems refuse to start the
// binary because they lack those versions. build-appimage.sh relinks with
// -Wl,--wrap=<sym> for each symbol below, so calls go to __wrap_<sym>,
// which forwards to the oldest version glibc still exports.
//
// Result: the highest glibc version required is 2.34
// (Ubuntu 22.04+, Debian 12+, Fedora 35+, RHEL 9+).
#include <stdarg.h>

// Bind <name>_old to a specific (old) version of the glibc symbol <name>.
#define OLD(name, ver) __asm__(".symver " #name "_old, " #name "@" ver);

#define MATH1(T, name)                                      \
    T name##_old(T);                                        \
    OLD(name, "GLIBC_2.2.5")                                \
    T __wrap_##name(T a) { return name##_old(a); }
#define MATH2(T, name)                                      \
    T name##_old(T, T);                                     \
    OLD(name, "GLIBC_2.2.5")                                \
    T __wrap_##name(T a, T b) { return name##_old(a, b); }

MATH1(float, acosf)
MATH1(float, asinf)
MATH1(float, sqrtf)
MATH1(float, logf)
MATH1(double, log)
MATH2(float, atan2f)
MATH2(float, fmodf)
MATH2(float, hypotf)
MATH2(float, powf)
MATH2(double, fmod)
MATH2(double, hypot)
MATH2(double, pow)

// C23 variants (glibc 2.38) differ only in accepting 0b binary prefixes.
long strtol_old(const char *, char **, int);
OLD(strtol, "GLIBC_2.2.5")
unsigned long strtoul_old(const char *, char **, int);
OLD(strtoul, "GLIBC_2.2.5")
int __isoc99_vsscanf_old(const char *, const char *, va_list);
OLD(__isoc99_vsscanf, "GLIBC_2.7")

long __wrap___isoc23_strtol(const char *s, char **end, int base) { return strtol_old(s, end, base); }
unsigned long __wrap___isoc23_strtoul(const char *s, char **end, int base) { return strtoul_old(s, end, base); }
int __wrap___isoc23_sscanf(const char *s, const char *fmt, ...)
{
    va_list ap;
    va_start(ap, fmt);
    int n = __isoc99_vsscanf_old(s, fmt, ap);
    va_end(ap);
    return n;
}
