# Text stack dependencies on the Miyoo Mini toolchain

Findings from inspecting the union-miyoomini-toolchain sysroot
(`miyoomini-toolchain-buildroot-aarch64` v0.0.3, path
`/opt/miyoomini-toolchain/arm-linux-gnueabihf/libc/usr`).

## FreeType — available, no work needed

```
usr/include/freetype2/          ft2build.h, freetype/*.h  (incl. ftcolor.h)
usr/lib/libfreetype.so.6.17.1   -> FreeType 2.10.4
usr/lib/libfreetype.a           static archive also present
usr/lib/pkgconfig/freetype2.pc
```

2.10.4 covers everything bebook's text engine needs: `FT_LOAD_TARGET_LIGHT`
(vertical-only hinting, the correct pairing with fractional pen positioning),
the autofit/CFF stem-darkening controls, and 26.6 fixed-point metrics.

## HarfBuzz — absent, must be built

There is no HarfBuzz anywhere in the sysroot. (`plugin/include/graphite.h` is a
GCC compiler-internals header and unrelated.) There is also no meson/ninja/pkg-config
in the sysroot, so HarfBuzz has to be built with the container's own Debian tooling
against the cross toolchain.

## Decision: static-link both

Since `libfreetype.a` is present and HarfBuzz has to be built anyway, link **both
statically** into `bebook` rather than bundling `.so`s in `App/BeBook/lib/`.

Rationale: the app currently relies on the *firmware's* SDL/SDL_ttf, which drag in
the firmware's own `libfreetype.so.6`. Bundling a second FreeType and relying on
`LD_LIBRARY_PATH` ordering to win is the exact soname-clash failure this plan
flagged as the main risk. Static linking removes the ambiguity entirely, and costs
roughly 800KB (FreeType) + ~1.5MB (HarfBuzz) of binary size — irrelevant against
the 64MB image cache the app already budgets.

HarfBuzz should be configured minimally — no glib, no ICU, no cairo, no graphite,
FreeType enabled — which keeps it dependency-free apart from libstdc++ (already
linked).

## Note on why HarfBuzz is worth the build

FreeType's `FT_Get_Kerning` reads only the legacy `kern` table. Verified against
fonts on hand:

```
DejaVuSans.ttf     kern:True   GPOS:True
DejaVuSerif.ttf    kern:True   GPOS:True
Quicksand-*.ttf    kern:False  GPOS:True
NewYork.ttf        kern:False  GPOS:True
SFNS.ttf           kern:False  GPOS:True
```

DejaVu ships both tables, so kerning happens to work today. Essentially every
modern OFL text face ships kerning **only** in GPOS, so switching to a better body
font without a shaper would silently produce *worse* spacing than today.
