# Building esp-ndf with xmake

This tree builds only with [xmake](https://xmake.io) — there is no Makefile, no CMake, no ESP-IDF build
behind it. The whole device build (the SDK sources, every application under `components/`, `examples/` and
`tests/`, the boot loader, the RTC boot stage, the flash images) comes out of the single top-level
`xmake.lua` plus the modules in `xmake/`.

The build is a direct port of the previous GNU make build (`make/project.mk` in the old tree): same compiler
flags, same two-stage compile with the LBEG loop fix, same linker script preprocessing, same partition and
image layout. A build of the same application with the old make tree and with this tree yields the same
flash images, byte for byte.

## Quick start

```sh
cd examples/system/sysinfo        # an application folder
xmake                            # configure + build -> build/app.bin
xmake flash                      # write loader, RTC boot stage, app and xip blob
xmake monitor                    # 115200 on the configured port
```

From anywhere in the tree:

```sh
xmake f --app=examples/system/sysinfo
xmake                            # builds that application
xmake b examples_system_sysinfo  # ... or by target name (path with / -> _)
xmake b -j8 examples_system_sysinfo   # options go after the command
```

An application folder is any folder listed in `apps.json`. `xmake` inside one of them selects that
application on its own, exactly as `make` used to.

The project script cannot read `apps.json` while xmake is loading it (xmake 3 gives project scripts no
file access), so `xmake/apps.lua` holds the list of application paths that `xmake.lua` turns into targets;
every setting still comes from `apps.json` at build time. After changing the registry, run `xmake sync-apps`
to regenerate that list; a build with a stale list stops with the paths that are missing from it.

## Targets and the registry

`apps.json` is the one place every application is listed, with the build settings that used to live in its
two- or three-line Makefile:

```json
{ "path": "examples/bluetooth/ble_gatts", "name": "ble_gatts",
  "target": "examples_bluetooth_ble_gatts", "desc": "GATT server on the S3 link layer",
  "components": ["ble_host"], "extra_includes": ["components/drivers/rf"],
  "xip": "all", "stack1": "4096",
  "test": { "kind": "unit", "timeout": "600", "host": "tools/wl/test_gatts.py" } }
```

| Key | Meaning |
|---|---|
| `components` | optional components, as `COMPONENTS` in the old Makefile: `components/<c>/*.c` and one level of subfolders |
| `extra_includes` | extra include directories, root-relative |
| `defs` | extra `-D` defines for this application |
| `xip` | `off` / `lib` / `all` (default `lib`) |
| `stack0`, `stack1` | core stacks in bytes (default 16384) |
| `rf_banks` | SRAM banks the RF dump engine may select, as a bitmask: bit 0..2 = bank 0..2 at `0x3FCB0000 + 64 KB·n`, default `7` (all three). The reservation is per bank — the linker keeps code, data and stacks below the lowest declared bank (`_rf_low`) and the heap takes the memory below it and above `0x3FCE0000` — so an application must declare every bank it selects (`rf_tx_play`/DAC playback: 1, `rf_dump_burst`: 2, `rf_stream`/`rf_dac_stream`: 7); the RF code panics on an undeclared bank. `app.cfg` mirror: `RF_BANKS`. See `docs/RF_API.md`. |
| `unit_main` | link `xmake/unit_main.c` instead of the application's `main()` |
| `cpp` | the application has C++ sources; link the C++ runtime in `components/lib/cxx` |
| `flash_mode`, `flash_freq`, `boot_fast`, `boot_load_addr`, `xip_addr`, `xip_size`, `ota_xip_off`, `part_table_addr` | per-application overrides of the image layout defaults |
| `test` | `kind`, `pass`, `board`, `timeout`, `host`, `note`, `allow`, `quiet` — read by `tools/ndf_test.py`, not by the build |

The C standard is `gnu23` and the C++ standard is `gnu++23` (explicit in the engine's flags;
`-ffreestanding` and `-fno-builtin` stay). C++ is first-class: every public header under
`components/include/` and `components/*/include/` wraps its declarations in `extern "C"` itself (after
`#pragma once`), so a C++ source includes them with no wrapper, and a C++ application writes `NDF_MAIN`
(`ndf.h`; `extern "C" int main(void)`) because the startup code calls the unmangled C symbol. `cpp` (or, for
the addon rule, a `.cpp`/`.cc`/`.cxx` source) links `components/lib/cxx/cxx.cpp` — new/delete, the
pure-virtual trap, the static constructors — with no libstdc++, no exceptions and no RTTI, and puts the
vendored ETL 20.49.0 headers (`components/lib/etl/include/`, profile `etl_profile.h`) on the include path
for C++ targets only.

An application may add its own `<app>/ndf_config.h` (C options) and `<app>/app.cfg` (build options, written
by `xmake menuconfig`). `app.cfg` holds `KEY = value` lines with the same keys as the old `app.mk`; `KEY ?=`
means "only if `apps.json` and the command line did not set it". A value is resolved as: project defaults <
`apps.json` < `<app>/app.cfg` < the `xmake f` option (which is also what `xmake f -c` clears again).

## Configuration

`xmake f` options, all with the old make defaults. They are remembered in `.xmake/` until changed; `xmake f -c`
drops back to the defaults:

| Option | Default | Meaning |
|---|---|---|
| `--app=<path>` | from the current directory | the application to build |
| `--port=<dev>` | `boards.json` `devkit` (env `PORT` wins) | serial port for `flash` / `monitor` / `partition` |
| `--xtensa=<dir>` | `$HOME/.espressif/tools/xtensa-esp-elf/esp-15.2.0_20251204/xtensa-esp-elf` | toolchain root (env `NDF_XTENSA` wins) |
| `--esptool=<path>` | first of: `$NDF_ESPTOOL`, `esptool` on `PATH`, the xmake `esptool` package | esptool used for the images |
| `--no-accel=<y\|n>` | `n` | every accelerated path off; output goes to `build-noaccel/` |
| `--xip=<off\|lib\|all>` | `lib` | code from flash |
| `--stack0=<n>`, `--stack1=<n>` | `16384` | core stacks |
| `--flash-mode=<dio\|qio\|…>`, `--flash-freq=<80m\|…>` | `dio`, `80m` | image header |
| `--boot-fast=<1\|0>`, `--boot-load-addr=<0x…>` | `1`, `0x2000` | ROM loads a small loader that copies the app there |
| `--xip-addr=<0x…>`, `--xip-size=<0x…>` | `0x300000`, `0x100000` | the code blob partition |
| `--ota-xip-off=<0x…>` | `0x80000` | OTA image layout |
| `--part-table-addr=<0x…>` | `0x80000` | partition table offset |
| `--defs="<flags>"` | — | one-off extra defines (the old `DEFS=…`) |
| `--boot-trace=<y\|n>` | `n` | `-DNDF_BOOT_TRACE=1` in the loader |
| `--parts=<csv>` | `tools/partitions.csv` | partition table source |

## Build products

An application builds into its own folder, as before:

```
<app>/build/                 (build-noaccel/ with --no-accel=y)
    .objs/<target>/          the object files xmake keeps
    ndf/<path>.o             the SDK objects, as the linker script sees them
    app/<name>.o             the application's objects, as the linker script sees them
    config.stamp             the configuration the folder was built with
    app.elf                  the linked application
    app.map                  linker map
    link.ld                  linker script, preprocessed with this configuration
    app.bin                  what the ROM/loader loads (RAM part)
    xip.bin                  code blob for the xip partition
    ota.bin                  OTA image: app.bin padded to OTA_XIP_OFF, xip.bin after it
    loader.bin               flash boot loader
    rtcboot.bin              RTC boot stage
    partitions.bin           written by `xmake partition`
```

`ndf/` and `app/` are links into `.objs/<target>/`; the linker script selects the XIP sections by object
path (`*build?ndf?components?lib?math.c.o`), so the paths handed to the linker stay what they were in the
make build. `xmake clean` removes the application's build folder. xmake's own configuration lives in the
`.xmake/` directory at the top of the tree.

## Tasks

| What | Command |
|---|---|
| build the selected application | `xmake` (in its folder) or `xmake f --app=<path> && xmake` |
| build any target by name | `xmake b <target>` (or `xmake <target>`) |
| flash + run + judge one test app | `xmake test` |
| flash one application | `xmake flash` (`--dry-run` prints the commands) |
| serial console at 115200 | `xmake monitor` (`--dry-run` prints the command) |
| write the partition table | `xmake partition` (`--dry-run` prints the commands) |
| decode a panic backtrace | `xmake backtrace --addr="0x4037.. 0x4037.."` (`ADDR=... xmake backtrace` works too) |
| menuconfig (writes `ndf_config.h` + `app.cfg`) | `xmake menuconfig` |
| regenerate `docs/CONFIG.md` | `xmake config-doc` |
| list applications, their kind and board | `xmake list [--t=<path>]` (`T=path xmake list` works too) |
| build every application | `xmake build-all` |
| host fuzzers + OTA signature check | `xmake security-test` |
| the effective TEST_* keys of an application | `xmake ndf-info` |
| remove one application's build folder | `xmake clean` |
| regenerate the application list from `apps.json` | `xmake sync-apps` |
| editor support for clangd | `xmake clangd [--app=<path>]` (writes a gitignored `compile_commands.json`) |

`xmake list`, `xmake test`, `xmake build-all` and `xmake security-test` delegate to `tools/ndf_test.py`,
`tools/build_all.py` and `tools/security_test.sh`; those read `apps.json` and `boards.json` instead of
parsing Makefiles.

## Editor support (clangd)

Run `xmake clangd --app=<path>` (or `xmake clangd` from an application folder) to write
`esp-ndf-sdk/compile_commands.json` for that app's config: semantic flags only, the target triple
and the xtensa toolchain's header dirs, no codegen flags clang rejects. clangd finds it next to the
sources and uses the target headers, not the host glibc ones. Regenerate it after changing an
application, a component or `apps.json`; the file is gitignored.

## Layout

This file describes `esp-ndf-sdk/`, the SDK tree. The xmake addon is the sibling `esp-ndf-addon/` and
only reads the SDK through `xmake/engine.lua`.

```
apps.json            every application and its build settings (the old per-app Makefiles)
boards.json          board name -> USB serial id (the old make/boards.mk)
xmake.lua            the build: options, one target per application, tasks
xmake/apps.lua       the application list that xmake.lua turns into targets (see `xmake sync-apps`)
xmake/xtensa.lua     the xtensa-esp-elf toolchain
xmake/ndf.lua        flags, source lists, configuration resolution, link and images (the old project.mk)
xmake/ndf-xtensa-gcc the two-stage C compiler front end (the LBEG loop fix)
xmake/ndf-xtensa-g++ the same for C++
xmake/ndf_cc.py      what the two front ends run (also reached for .S: it passes through)
xmake/unit_main.c    the generic unit-test runner (the old make/unit_main.c)
```

The ESP-IDF comparison applications under `bench/idf_*` are ESP-IDF projects of their own and are not built
by xmake; they exist to measure the same code against ESP-IDF on the same board.
