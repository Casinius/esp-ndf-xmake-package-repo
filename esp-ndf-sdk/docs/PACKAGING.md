# Turning esp-ndf-sdk into an xmake addon (the way `esp32-devel` is built)

Status: revised proposal on branch `ndf-sdk-package`. The previous version (installed SDK + own CLI) is superseded: the
`esp32-devel` addon shows the idiomatic shape, and it fits esp-ndf-sdk better.

## How `esp32-devel` is actually implemented

Two xmake-repo entries plus a payload repository:

| Piece | Kind | What it does |
|---|---|---|
| `packages/e/esp32-devel` | `toolchain` | `on_load` adds deps: the cross toolchain package (`xtensa-esp-elf` / `riscv32-esp-elf`), `esptool`, and `esp32-arduino-libs` (prebuilt esp-idf libraries, one archive per chip); `on_install` sets env `ESP32_BOARD`, `ESP32_GCC_PREFIX`, `ESP32_SDK_DIR`; `on_test` runs `gcc --version` and `esptool version` |
| `packages/e/esp32-arduino-libs` | `library` | downloads the per-chip prebuilt IDF archive, `on_install` just copies it out |
| `addons/e/esp32-devel` | `addon` | points at github.com/xmake-addons/esp32-devel — the payload with the toolchain, the rule, the modules and the templates |

The addon repository (`addon.lua` + `src/`):

```
addon.lua                      addon("esp32-devel") set_sourcedir("src") add_deps("serial-tools")
src/toolchains/esp32/xmake.lua  cross toolchain: on_check finds <prefix>gcc in the package PATH,
                                on_load load_cross_toolchain() + a board define
src/rules/app/xmake.lua         on_load: kind=binary/.elf, bind toolchain and package, add sdk
                                includes/flags/ldscripts/libs; after_build: images via esptool;
                                on_install: flash; on_run: flash + serial monitor
src/includes/board/xmake.lua    options board/port/baud/monitor_baud + package binding
src/modules/private/*.lua       board table, sdk recipe reader, flasher
src/templates/c/esp32/blink/    xmake create -t esp32.blink
```

The user-facing contract:

```sh
xmake addon --install esp32-devel
xmake create -t esp32.blink -l c myapp && cd myapp
xmake f --board=esp32c3 [--port=/dev/ttyUSB0] [--baud=921600] [--monitor_baud=115200]
xmake            # elf + flashable images
xmake install    # flash
xmake run        # flash + monitor
```

```lua
add_addons("esp32-devel")                       -- installed on the way, pinned in xmake-addons.lock
includes("@addon/esp32-devel/board")            -- options + the esp32-devel package
target("myapp")
    add_rules("@addon/esp32-devel/app")         -- toolchain, sdk recipe, images, flashing
    add_files("src/*.c")
```

Notable, deliberate choices in that addon (from its README/known gaps), which we should copy:
- flashing is `xmake install` (`on_install`), not a `xmake flash` plugin — plugin names are global, so board addons would
  collide;
- the rule binds the toolchain and the package in `on_load` (a rule cannot declare `set_toolchains` in its description,
  a toolchain cannot declare packages);
- `xmake monitor` comes from the separate `serial-tools` addon, which the addon depends on;
- the version is pinned by `xmake-addons.lock`, committed with the project.

## What esp-ndf-sdk becomes

The same three pieces, with our engine instead of an IDF recipe:

| Piece | Contents |
|---|---|
| `addons/e/esp-ndf` (payload repo) | `toolchains/ndf`, `rules/ndf`, `includes/ndf`, `modules/private/*`, `templates/c/ndf/{blink,unit,ble,wifi}` — a port of `esp-ndf-sdk/xmake/` |
| `packages/e/esp-ndf` (`toolchain` kind) | deps: `xtensa-esp-elf`, `esptool`, `esp-ndf-sdk`; env `NDF_SDK_DIR`, `NDF_GCC_PREFIX`; `on_test` runs the compiler version and esptool |
| `packages/e/esp-ndf-sdk` (`library` kind) | our release tarball (the SDK tree, not binaries): `components/`, `xmake/` helpers, `tools/` (mkpart, mkunwind, ndfconfig), `docs/`; sets `NDF_SDK_DIR` |

No prebuilt `libndf.a`: the build configuration (xip, no-accel, stacks, boot/OTA layout, per-app defines) is resolved at
link time, so the SDK package ships sources and the addon compiles the files a target needs — the same way the tree does
today. A canonical prebuilt archive can be added later as an extra artifact for people who never change the defaults.

The user-facing contract stays as close to `esp32-devel` as possible:

```sh
xmake addon --install esp-ndf
xmake create -t ndf.blink -l c myapp && cd myapp
xmake f --board=devkit --xip=all
xmake            # app.elf, loader.bin, rtcboot.bin, app.bin, xip.bin, ota.bin, partitions.bin
xmake install    # esptool write_flash 0x0 loader / 0x1000 rtcboot / 0x2000 app / xip_addr xip.bin
xmake run        # flash + monitor
```

```lua
add_addons("esp-ndf")
includes("@addon/esp-ndf/config")
target("myapp")
    add_rules("@addon/esp-ndf/app", {
        components = {"ble_host"},
        xip = "all", stack1 = 4096,
    })
    add_files("src/*.c")
```

`components`, `xip`, `stack0`/`stack1`, `defs`, `unit_main`, `cpp` become rule parameters, exactly the fields an
`apps.json` entry carries today; `board`, `port`, `baud`, `monitor_baud` are `xmake f` options as in `esp32-devel`.

## What has to change inside esp-ndf-sdk

1. **Split the engine from the registry.** `xmake/ndf.lua` already holds everything the rule needs (`configure`,
   `prepare`, `link`, `images`, flags, source lists). Move it (plus `write_link_ld`, `images`, `esptool` resolution) into
   modules that a rule can import, and let the in-tree `xmake.lua` drive the same rule with `apps.json` values. One
   engine, two drivers: the 138 in-tree applications and an external project must produce byte-identical images for the
   same settings — that stays the regression test.
2. **Link-script object patterns.** `XIP_LIB`/`XIP_ALL` in `link.ld.in` match object paths like
   `*build?ndf?components?lib?strtod.c.o`. SDK objects of an external project sit under the package directory, so the
   patterns must match the tail (`*components?lib?strtod.c.o`) instead of `build?ndf`. In-tree images must not change.
3. **The two-stage compiler inside the toolchain.** `ndf_cc.py` and the two front-end names ship in the addon; the
   toolchain points `cc`/`cxx` at them (they lose their binary if the toolchain names them anything xmake cannot resolve
   to `gcc`, so keep the `…-gcc`/`…-g++` suffix). `--no-accel` keeps toggling the LBEG fix as it does today.
4. **Link script generation in the rule.** `before_link`/`on_link`: preprocess `link.ld.in` with the target's resolved
   config (`NDF_XIP`, `NDF_RF_LOW`, stacks, boot/OTA/partition offsets, the app's `ndf_config.h`), then link with
   `-nostdlib -T … --defsym` exactly as `xmake/ndf.lua` does now.
5. **Images in `after_build`.** `app.bin` (esptool `elf2image`), `app_ram.elf` strip, `xip.bin`, `ota.bin`,
   `loader.bin`, `rtcboot.bin`, `partitions.bin`, the `mkunwind.py` step and the size assertions — from the addon's lua,
   calling the python helpers in `NDF_SDK_DIR/tools` (esptool already needs python).
6. **Flashing and monitor.** `on_install` flashes like `esp32-devel`; `on_run` flashes and opens `serial-tools`.
   `xmake partition` and `xmake backtrace` have no namespaced-plugin slot: options are `xmake l @addon/esp-ndf/partition`
   or a plugin with a unique name (`ndf-partition`), and `backtrace` is just `addr2line` on `app.elf`.
7. **menuconfig.** `ndfconfig.py` writes `<app>/ndf_config.h` and `app.cfg`; in the addon model the per-project settings
   are rule parameters/options, so the menu should write the project's `ndf.cfg` (or the tool can be kept as an SDK tool
   for the in-tree applications only). Decide when P2 starts; not a blocker for P0/P1.
8. **Tooling already in xmake-repo** (nothing to package): `xtensa-esp-elf` (15.2.0 here), `esptool` (5.3.1), and the
   `serial-tools` addon. Our toolchain must accept the package-provided PATH instead of the hardcoded
   `$HOME/.espressif/...` (keep that as a fallback for the in-tree build).

## Roadmap

| Phase | Work | Rough size |
|---|---|---|
| P0 | engine split; in-tree `xmake.lua` drives the new rule; link patterns fixed; images still byte-identical | 2–3 days |
| P1 | addon repo skeleton (`addon.lua`, toolchain, rule, `includes/config`, blink template); `xmake addon --install ./repo`; build/flash/monitor on the devkit | 2–3 days |
| P2 | `esp-ndf-sdk` + `esp-ndf` packages on xmake-repo; `NDF_SDK_DIR`; tools from the SDK payload; unit/ble/wifi templates; namespaced `partition`/`menuconfig` tools | 2–3 days |
| P2a | local package repository + package-based resolution, no `NDF_SDK_DIR` in the user path (this branch) | done |
| P3 | publish in `xmake-addons`; CI builds every template for devkit/box3 with the pinned toolchain; `xmake-addons.lock` docs | 1–2 days |

### Status on `ndf-sdk-package`

- **P0 (partial)**: `xmake/engine.lua` is the external entry point (`ndf.engine_configure(target, cfg)`), the in-tree
  `xmake.lua` keeps using `xmake/ndf.lua` unchanged, and the `XIP_LIB`/`XIP_ALL` patterns in `link.ld.in` match the
  object filename tail. In-tree images are byte-identical. The full source split is not needed for P1.
- **P1 done**: `esp-ndf-addon/` contains the payload, `xmake addon --install "$PWD"` registers `esp-ndf`, `ndf.blink` builds,
  and `esp-ndf-addon/tests/projects/sysinfo` produces the same five images as the in-tree `examples/system/sysinfo`
  (`cmp` exit 0). `xmake install`/`xmake run` construct the `write_flash`/monitor commands; `--dry-run=y` prints
  them. The addon README records the P1 limits.
- **P2a done (packages, no environment variable)**: `esp-ndf-addon/xmake-repo/` is the local xmake repository of the two
  packages,
  - `packages/e/esp-ndf-sdk` (`library`): installs the SDK payload (`components/`, `xmake/`, `tools/`,
    `boards.json`, `LICENSE`) and exports `NDF_SDK_DIR`. Release source is the versioned tarball
    `…/releases/download/v$(version)/esp-ndf-sdk-$(version).tar.gz` (checksum placeholder until P3). A dev tree
    sets `$NDF_SDK_DEVDIR`, and `on_source` drops the urls and installs the payload from that directory
    (symlinked) — no download, no network.
  - `packages/e/esp-ndf` (`toolchain`): `on_load` adds `xtensa-esp-elf`, `esptool`, `esp-ndf-sdk`; `on_install`
    exports `NDF_GCC_PREFIX` and puts the compiler/esptool bin directories on `PATH`; `on_test` runs
    `xtensa-esp32s3-elf-gcc --version` and `esptool version`. `NDF_SDK_DIR` reaches the user through the
    `esp-ndf-sdk` library dependency (xmake exports a library dep's envs through its dependent package), so the
    value is always the SDK install of *this* project and is not frozen into the globally installed `esp-ndf`
    manifest.
  The addon include declares `add_requires("esp-ndf")` (and, dev only, registers the local repository from
  `$NDF_ADDON_DIR`), and `private/project.lua` resolves the SDK as `--sdk_dir` → `$NDF_SDK_DIR` →
  `esp-ndf-sdk` package → the enclosing tree; `private/xtensa.lua` takes the compiler from the
  `xtensa-esp-elf` package (prefix from `NDF_GCC_PREFIX`) and only then falls back to `~/.espressif/...`.
  `tests/run.sh` builds every project through the package without `NDF_SDK_DIR`, and `tests/projects/rtc_hold`
  is the documented no-env flow. Known xmake 3.1.2 quirk: `xmake require --info esp-ndf` fails in a project
  configured for the `cross` platform (`no any matched platform for this package`); the same project is
  inspected in a host-plat scratch project, through `xmake l` and through the installed `manifest.txt` (the
  README says how). The P3 TODO is the release itself: the tarball, its checksum, publishing to
  `xmake-repo`/`xmake-addons`, CI for the templates and the `xmake-addons.lock` notes.

## Open questions

1. Addon name/namespace: `esp-ndf` (repo `xmake-addons/esp-ndf`) or keep `ndf`.
2. Do the SDK's 138 applications stay in the monorepo as its test suite (they are also the byte-identical oracle), while
   the addon ships only `components/`, `xmake/`, `tools/` and templates? — I would keep them in the repo and out of the
   installed payload.
3. `menuconfig`: project `ndf.cfg` written by the tool, or rule parameters only (no menu) for v1?
