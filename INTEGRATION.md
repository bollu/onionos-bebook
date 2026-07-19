# Integrating bebook into OnionOS

How to build bebook as part of the Onion tree, so it ships with a release rather than
being installed as a loose app.

Everything asserted here about the build was checked by running it: bebook
cross-compiles inside Onion's own toolchain image and produces an ARM32 binary with the
runtime dependencies listed below.

---

## The short version

bebook does **not** slot in the way `src/demoApp/` does, and should not be made to.
`demoApp` is a single C file that inherits its build from `src/common/config.mk`; bebook
is ~50 C++17 translation units across nested directories, with a vendored HarfBuzz and
its own dependency resolution. Onion already has a category for exactly this — the
`external:` target, which builds `DinguxCommander`, `Terminal` and `SearchFilter` by
invoking each project's own Makefile.

So: **add bebook as a `third-party/` submodule and build it from `external:`**, using
`demoApp`'s packaging conventions (`config.json`, `launch.sh`, a folder under
`static/packages/`) but not its Makefile conventions.

---

## Why not the `demoApp` / `apps:` path

`src/common/config.mk` collects sources with

```make
CFILES   := $(foreach dir, $(SOURCES), $(wildcard $(dir)/*.c))
CPPFILES := $(foreach dir, $(SOURCES), $(wildcard $(dir)/*.cpp))
```

`SOURCES` defaults to `.`, so a nested tree means enumerating every directory by hand.
Beyond that, four things in bebook have no expression in that shared config:

| bebook needs | `config.mk` provides |
| --- | --- |
| `-std=c++17` | `CXXFLAGS := $(CFLAGS)`, no standard selected (GCC 8.3 defaults to gnu++14) |
| FreeType, libzip, libxml2 include paths | `-I../../include -I../common` only |
| A separate compile rule for the HarfBuzz amalgamation, without `-pedantic-errors` and without `-MMD` | one uniform `%.o: %.cpp` rule |
| `-Wl,-rpath` pointing at its own bundled libs | `-Wl,-rpath=/mnt/SDCARD/.tmp_update/lib` |

Forcing these into `config.mk` would mean either special-casing bebook there — which
makes the shared file worse for every other app — or flattening bebook's source tree.
Invoking bebook's existing Makefile costs nothing and keeps both sides clean.

---

## Toolchain: already compatible, and duplicated

Onion's `Containerfile.toolchain` and bebook's `cross-compile/miyoo-mini/Dockerfile` are
the **same recipe**: `debian:bookworm-slim`, shauninman's `miyoomini-toolchain` v0.0.3
selected by host arch, identical `PATH` / `CROSS_COMPILE` / `PREFIX` / `UNION_PLATFORM`.
Onion's additionally installs `rsync`, `p7zip-full` and `unzip` for its release pipeline.
Both tag `localhost/miyoomini-toolchain:latest` on an arm64 host, so they currently
collide.

They were written independently, for the same reason: the upstream
`aemiii91/miyoomini-toolchain` image is amd64-only and does not work under rootless
podman on Apple silicon.

**On integration, delete bebook's Dockerfile and use Onion's.** Verified working:

```sh
podman run --rm -v "$PWD":/root/workspace:z -w /root/workspace \
    localhost/miyoomini-toolchain \
    sh -c 'export PLATFORM=miyoomini && make -j4 build/bebook'
```

produces

```
Class:   ELF32
Machine: ARM
```

Onion's sysroot already carries everything bebook needs — FreeType 2.10.1, libzip,
libxml2, SDL 1.2 — because it is the same buildroot sysroot bebook was developed
against.

One gotcha: host and container builds share `build/`, and the `.d` files GCC writes
record absolute include paths. A container build followed by a host build therefore
fails with `No rule to make target
'/opt/miyoomini-toolchain/.../ft2build.h'`. Run `make clean` when switching, or give the
Onion build its own `BUILD` directory.

### Runtime dependencies of the built binary

```
libstdc++.so.6   libSDL-1.2.so.0   libfreetype.so.6
libzip.so.5      libxml2.so.2      libm / libgcc_s / libc
```

Two things worth noting. **HarfBuzz does not appear**: it is compiled from its
single-file amalgamation straight into the binary, so there is no shared library to ship
or version. And **SDL_ttf and SDL_image do not appear**: bebook replaced both, so it
does not depend on the firmware's copies at all.

`libfreetype.so.6` is new relative to stock pixel-reader. The firmware ships one for its
own SDL_ttf, but bebook bundles its own rather than binding to whatever version happens
to be present.

---

## Integration steps

### 1. Add the submodule

```sh
git submodule add https://github.com/<you>/bebook third-party/bebook
```

bebook has a submodule of its own (`third-party/harfbuzz`, pinned to 8.5.0), so Onion's
setup must recurse:

```sh
git submodule update --init --recursive
```

This is the one genuine wrinkle in the integration. Onion's existing submodules are
flat, so if `$(CACHE)/.setup` or CI initialises submodules non-recursively, bebook's
build will fail with `harfbuzz submodule missing` — the Makefile checks for it and says
so explicitly rather than failing on a missing header.

### 2. Package folders

Following `demoApp`'s "Ship it as a real app" instructions, create:

```
static/packages/App/BeBook/App/BeBook/config.json
static/packages/App/BeBook/App/BeBook/launch.sh
```

and, for the Recents integration (WP6), a second package registering books as a system:

```
static/packages/Emu/Books (bebook)/Emu/EBOOK/config.json
static/packages/Emu/Books (bebook)/Emu/EBOOK/launch.sh
static/packages/Emu/Books (bebook)/Roms/EBOOK/Imgs/.gitkeep
```

The `Emu/EBOOK/config.json` is what makes individual books appear in OnionOS Recents:
MainUI writes `Roms/recentlist.json` itself whenever it launches anything from a
registered system, so recents, favourites, box art and GameSwitcher all come for free.
`Ports Collection` is the precedent for a non-emulator system.

```json
{
  "label": "Books",
  "icon": "../../Icons/Default/app/ereader.png",
  "iconsel": "../../Icons/Default/app/ereader.png",
  "launch": "launch.sh",
  "rompath": "../../Roms/EBOOK",
  "imgpath": "../../Roms/EBOOK/Imgs",
  "gamelist": "../../Roms/EBOOK/miyoogamelist.xml",
  "extlist": "epub|txt",
  "useswap": 0
}
```

`Emu/EBOOK/launch.sh` must `cd` into the app directory before exec'ing, because
`bebook.cfg` and `resources/fonts` resolve relative to the working directory:

```sh
#!/bin/sh
cd /mnt/SDCARD/App/BeBook
LD_LIBRARY_PATH=./lib exec ./bebook "$@"
```

`"$@"` rather than `"$1"`: launching from the apps list passes no argument, and an empty
one would make bebook try to open the path `""`.

### 3. Build it from `external:`

In the root `Makefile`, alongside the DinguxCommander and Terminal entries:

```make
	@$(ECHO) $(COLOR_BLUE)"\n-- Build bebook"$(COLOR_NORMAL)
	@cd $(THIRD_PARTY_DIR)/bebook && make -j4
	@mkdir -p "$(PACKAGES_APP_DEST)/BeBook/App/BeBook/lib"
	@mkdir -p "$(PACKAGES_APP_DEST)/BeBook/App/BeBook/resources/fonts"
	@cp $(THIRD_PARTY_DIR)/bebook/build/bebook "$(PACKAGES_APP_DEST)/BeBook/App/BeBook/"
	@cp $(THIRD_PARTY_DIR)/bebook/resources/fonts/*.ttf \
	    $(THIRD_PARTY_DIR)/bebook/resources/fonts/*.txt \
	    "$(PACKAGES_APP_DEST)/BeBook/App/BeBook/resources/fonts/"
```

`PLATFORM` comes from `UNION_PLATFORM`, which the toolchain image already exports, so
bebook picks up the ARM flags without being told.

Copy the runtime libraries listed above into `App/BeBook/lib/`, or set bebook's
`launch.sh` to rely on Onion's `/mnt/SDCARD/.tmp_update/lib` if you would rather share
them — but check FreeType's version there first.

To have bebook preinstalled rather than merely installable, add the usual line to the
`apps:` target:

```make
	@cp -a "$(PACKAGES_APP_DEST)/BeBook/." $(BUILD_DIR)/
```

### 4. Fonts

bebook ships Charis SIL (four faces, ~3.4MB) under OFL. Onion already bundles fonts, so
if size matters they could be shared — but bebook resolves style faces by filename
convention (`Charis-Regular.ttf` → `Charis-Italic.ttf`), so any shared location must keep
that naming for italics and bold to be found.

---

## What "deeper integration" would actually involve

The build integration above is mechanical. The user-visible integration is not, and it
is worth being explicit about the gap.

**bebook does not use Onion's UI framework at all.** It does not call
`theme_renderHeader()`, does not read the user's installed theme, and does not use
`components/list.h`. An Onion release containing bebook would ship one app that looks
unlike every other app.

Closing that means either:

- **Adopting Onion's theme renderer for bebook's chrome** — the library view, settings
  and popups — while keeping bebook's own text engine for the reading page. The reading
  page is the whole point of the project and must not be rendered through SDL_ttf. This
  is the sensible middle path, and is a real piece of work: bebook's views draw through
  `text::draw_text` into a surface it owns, so they would need to compose with
  `theme_background()` and the header/footer surfaces instead.
- **Or leaving bebook visually independent**, and treating it as a full-screen
  application in the way RetroArch is. Defensible: a reader is a mode you enter, not a
  menu you pass through.

That decision should be made deliberately rather than by default.

---

## How bebook's UI is actually built

No framework. The whole thing is SDL 1.2 surfaces plus about 150 lines of view
scaffolding.

### View stack

`src/reader/view.h` defines a five-method interface:

```cpp
class View {
    virtual bool render(SDL_Surface *dest, bool force_render) = 0;
    virtual bool is_done() = 0;
    virtual bool is_modal() { return false; }
    virtual void on_keypress(SDLKey key) = 0;
    virtual void on_keyheld(SDLKey, uint32_t) {}
};
```

`ViewStack` (`src/reader/view_stack.cpp`) holds a stack of them, routes input to the
top, and pops views that report `is_done()`. The current views are `LibraryView`,
`FileSelector`, `TokenView` (the reading page), `SelectionMenu`, `SettingsView`,
`PopupView` and `ReaderBootstrapView`.

Each view owns a `struct XViewState` behind a `unique_ptr`, which keeps SDL and layout
details out of the headers.

### Rendering model

Retained, not immediate: `render()` returns whether it drew anything, and the main loop
only flips when something did. Views set an internal `needs_render` flag from input or
from a `SystemStyling` subscription. `main.cpp` composes into an offscreen `screen`
surface and blits to `video` once per frame, capped at 20 FPS.

There is no widget tree, no layout engine, and no retained scene — each view draws
itself with `SDL_FillRect` and text calls, positioning things arithmetically.

### Text

This is where the project's weight is, and it is entirely bebook's own
(`src/text/`, ~2000 lines):

- **`face_cache`** — owns the `FT_Library` and every `FT_Face`; resolves family + style
  to a concrete face, with per-codepoint fallback for CJK.
- **`shaper`** — HarfBuzz behind a single function. Positions come back in 26.6 fixed
  point, from HarfBuzz's own OpenType font functions so advances stay fractional.
- **`glyph_atlas`** — rasterizes each glyph once per (face, size, glyph, subpixel phase)
  and keeps the coverage bitmap. Four horizontal phases.
- **`text_render`** — composites through a ramp precomputed in **linear light**, so
  antialiasing is gamma-correct.
- **`line_break`** — Knuth–Plass total-fit paragraph breaking.
- **`hyphenate`** — Liang's algorithm over the TeX en-US patterns.
- **`styled_text`** — measures and draws text whose style varies mid-line.
- **`font`** — a small SDL_ttf-shaped facade (`draw_text`, `text_size`) so view code
  reads conventionally.

**bebook uses no SDL_ttf and no SDL_image.** Both were removed: SDL_ttf rounds every
glyph advance up to a whole pixel and reads kerning only from the legacy `kern` table,
which modern OFL fonts (including Charis SIL) do not ship at all. Images decode through
a vendored `stb_image`.

This is the substantive difference from every Onion app, which use `SDL_ttf` via
`theme/`. It is also why the reading page cannot simply be reskinned onto Onion's
renderer.

### Input

Raw SDL key events, mapped through `src/sys/keymap.h` (`SW_BTN_*`), with a
`Throttled` helper for key repeat. Onion's `utils/keystate.h` does the same job
differently; if bebook adopts Onion's chrome it would be reasonable to adopt its input
handling too.
