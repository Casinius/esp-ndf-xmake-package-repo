# esp-ndf xmake addon

The xmake addon of the **esp-ndf** bare-metal SDK, modelled on
[`esp32-devel`](https://github.com/xmake-addons/esp32-devel).  It ships the
cross toolchain, the application rule, the build options and the project
templates, so an application outside the SDK tree builds the same images as
the in-tree application:

```
xmake addon --install "$PWD"
xmake create -t ndf.blink -l c myapp && cd myapp
export NDF_SDK_DIR=/path/to/ndf-xm
xmake f --board=devkit
xmake                 # app.elf, loader.bin, rtcboot.bin, app.bin, xip.bin, ota.bin, partitions.bin
xmake install         # flash
xmake run             # flash, then the serial console
```

This is phase **P1 (skeleton)**: one template (`ndf.blink`), the acceptance
project (`tests/projects/sysinfo`) and the 40 ported applications of batches 1
to 4 (see [Ported examples](#ported-examples)), plus the suite that rebuilds
and compares all of them (`tests/run.sh`, see [Test suite](#test-suite)).  What
is still missing is listed under [Not ported yet](#not-ported-yet).

## Layout

```
addon.lua                          addon("esp-ndf") set_sourcedir("src")
src/toolchains/ndf/                the cross toolchain + the two-stage front end
src/rules/ndf/xmake.lua            the application rule (`@addon/esp-ndf/app`)
src/includes/config/xmake.lua      the options (`@addon/esp-ndf/config`)
src/includes/ndf/xmake.lua         compatibility alias of includes/config
src/modules/private/               board table, toolchain/esptool lookup, the rule driver
src/templates/c/ndf/blink/         xmake create -t ndf.blink
tests/projects/<name>/             a ported application (self-contained: sources + xmake.lua)
tests/projects.tsv                 the manifest: <name> <TAB> <path in the SDK>, sorted
tests/run.sh                       the suite: oracle, external build, cmp of the images
```

The rule does not reimplement the build: it configures the target through
`$NDF_SDK_DIR/xmake/engine.lua`, which is the same engine the in-tree
`xmake.lua` uses (`xmake/ndf.lua`).  Source lists, flags, `link.ld`
preprocessing and the image steps are shared, so for the same configuration
the images are byte-identical.

## Requirements

| What | Where |
|---|---|
| xmake | 3.1.2 or newer |
| SDK tree | `$NDF_SDK_DIR` (or `xmake f --sdk_dir=<dir>`); contains `components/`, `xmake/`, `tools/` |
| xtensa compiler | the `xtensa-esp-elf` xmake package, or `$NDF_XTENSA`, or `xmake f --xtensa=<dir>`, or `~/.espressif/tools/xtensa-esp-elf/*/xtensa-esp-elf/bin` |
| esptool | the `esptool` xmake package, `$NDF_ESPTOOL`, or `PATH` |
| serial port | `--port=/dev/ttyUSB0`, or `boards.json` in the SDK |

`NDF_SDK_DIR` is required outside the SDK tree.  When the project is inside
the `ndf-xm` repository the addon finds the SDK by walking up the directory
tree (it looks for `xmake/ndf.lua` + `components/`).

## Install the addon

From the addon directory:

```sh
cd ndf-xm/addon
xmake addon --install "$PWD"      # an absolute path is required here
xmake addon --list                # -> esp-ndf latest (rules, toolchains, modules, templates, includes)
xmake addon --remove esp-ndf      # to reinstall after editing the payload
```

> `xmake addon --install .` resolves `.` to the *outer* `ndf-xm` xmake project
> (xmake picks the outermost `xmake.lua`), so use `"$PWD"`.

The addon declares `serial-tools` as a dependency.  If it is not installed,
`xmake run` still works: the monitor falls back to
`python3 -m serial.tools.miniterm`.

## Create and configure

```sh
cd /tmp
xmake create -t ndf.blink -l c ndf-blink     # relative name; an absolute path is joined to the cwd
cd ndf-blink
export NDF_SDK_DIR=/path/to/ndf-xm
xmake f --board=devkit
```

> xmake 3.1.2 resolves the *outermost* `xmake.lua` when a project is nested
> inside another xmake project.  The acceptance project lives under
> `ndf-xm/`, so run it with `xmake f -P . ...` / `xmake -P .` (or copy it
> outside the SDK tree).

The project only needs:

```lua
add_addons("esp-ndf")
includes("@addon/esp-ndf/config")

target("myapp")
    add_rules("@addon/esp-ndf/app", {
        -- components = {"ble_host"},
        -- xip = "all",
        -- stack0 = 16384, stack1 = 16384,
        -- defs = {"-DNDF_FOO=1"},
        -- unit_main = true, cpp = false,
    })
    add_files("src/*.c")
```

### Rule parameters (per target)

| Parameter | Meaning | Default |
|---|---|---|
| `components` | optional SDK components, e.g. `{"ble_host", "wifi"}` | `{}` |
| `xip` | `off`, `lib` (SDK libraries from flash), `all` (also app, lwip, wifi, ...) | `lib` |
| `stack0`, `stack1` | core 0 / core 1 stack in bytes | `16384` |
| `defs` | extra compiler defines, e.g. `{"-DNDF_FOO=1"}` | `{}` |
| `extra_includes` | extra include directories: absolute, else relative to the project when it has that directory, else relative to the SDK root (e.g. `{"components/drivers/rf"}`) | `{}` |
| `rf_banks` | SRAM bank bitmask the RF dump engine may select (`0..7`, bit0..bit2 = banks 0..2) | `7` |
| `parts` | partition table CSV (the SDK's `tools/partitions.csv` when not set) | SDK default |
| `unit_main` | link the generic unit-test `main()` (`xmake/unit_main.c`) | `false` |
| `cpp` | a C++ application (adds `components/lib/cxx/cxx.cpp`) | auto-detected |

`<project>/app.cfg` (the menuconfig file of the tree) and the `xmake f`
options override them, in that order.

### `xmake f` options (`includes("@addon/esp-ndf/config")`)

| Option | Values / default | Meaning |
|---|---|---|
| `--board` | `devkit` (default), `box3` | board/flash layout |
| `--chip` | `esp32s3` | the only chip the SDK builds today |
| `--xip` | `off`, `lib`, `all` | code from flash |
| `--stack0`, `--stack1` | bytes | stack sizes |
| `--no-accel` | `y`, `n` | all accelerated paths off, builds into `build-noaccel/` |
| `--port` | device | flash/monitor port |
| `--baud` | `460800` | flash baud rate |
| `--monitor_baud` | `115200` | monitor baud rate |
| `--xtensa` | directory | real xtensa compiler root |
| `--esptool` | path | esptool to use |
| `--sdk_dir` | directory | SDK tree (`$NDF_SDK_DIR` wins) |
| `--dry-run` | `y`, `n` | print the flash/monitor commands, do not run them |

## Build, flash, monitor

```sh
xmake                 # app.elf, app.bin, app_ram.elf, xip.bin, ota.bin,
                      # loader.bin, rtcboot.bin, partitions.bin
xmake install         # esptool write_flash
xmake run             # flash, then the serial console
xmake -P . clean      # remove the build directory
```

The flash layout is the tree's fast-boot image:

| Offset | Image |
|---|---|
| `0x0` | `loader.bin` |
| `0x1000` | `rtcboot.bin` |
| `0x2000` | `app.bin` (`boot_load_addr`) |
| `0x300000` | `xip.bin` (`xip_addr`, only when `xip` != `off`) |
| `0x80000` | `partitions.bin` (`part_table_addr`) |

A dry run prints the exact command and never opens the port:

```sh
xmake f --dry-run=y
xmake install -y
# <esptool> --chip esp32s3 -p <port> --baud 460800 write_flash 0x0 .../loader.bin
#           0x1000 .../rtcboot.bin 0x2000 .../app.bin 0x300000 .../xip.bin
#           0x80000 .../partitions.bin
```

`on_run`/`on_install` flash, `on_run` then opens the console through the
`serial-tools` addon (or the pyserial miniterm fallback).  There is no
`xmake flash` plugin: plugin names are global.

## Acceptance (P1)

```sh
# 1. install
cd ndf-xm/addon && xmake addon --install "$PWD" && xmake addon --list

# 2. external project, images byte-identical to the in-tree sysinfo
cd tests/projects/sysinfo
export NDF_SDK_DIR=$PWD/../../../..
xmake f -P . --board=devkit -c
xmake -P .
for f in app.bin loader.bin rtcboot.bin xip.bin ota.bin; do
    cmp build/$f ../../../../examples/system/sysinfo/build/$f || echo "DIFF $f"
done

# 3. template
cd /tmp && xmake create -t ndf.blink -l c ndf-blink && cd ndf-blink
export NDF_SDK_DIR=/path/to/ndf-xm
xmake f --board=devkit && xmake

# 4. in-tree regression
cd ndf-xm/examples/system/sysinfo && xmake
cd ndf-xm/components/arch/test_apps/irq_latency && xmake

# 5. flash command
xmake f --dry-run=y && xmake install -y
```

The P1 verification produced `cmp` exit code `0` for all five images of the
external sysinfo project against `examples/system/sysinfo/build/`, and the
in-tree `irq_latency` images were unchanged after a clean rebuild.

## How it works (and what differs from esp32-devel)

- The rule binds the toolchain in `on_load` (`target:set("toolchains",
  "@addon/esp-ndf/ndf")` + `{packages = "esp-ndf"}`), as esp32-devel does.
  The `esp-ndf` package does not exist until P2; `toolchain:packages()`
  returns nothing until the project declares it, and the toolchain then falls
  back to the local xtensa installation.
- The C/C++ compiler is the two-stage front end (`ndf-xtensa-gcc`,
  `ndf-xtensa-g++`, `ndf_cc.py`) shipped in `src/toolchains/ndf/`, because the
  addon installer only copies the known payload directories (`toolchains`,
  `rules`, `modules`, `includes`, `templates`, ...), not a `toolchain/`
  directory.  It is the same `ndf_cc.py` as the tree.
- `components/soc/esp32s3/link.ld.in` matches the object filename tail
  (`*components?lib?math.c.o`) instead of `*build?ndf?...`, so SDK objects
  living in an external project's object directory select the same XIP
  sections.  The in-tree images are unchanged by this.
- The rule sets `build.ccache`, `check.auto_ignore_flags`,
  `check.auto_map_flags` and `build.intermediate_directory` on the target:
  xmake ignores project-scope `set_policy()` calls made from an addon include.
- `xmake install` mirrors the tree's `write_flash` command and appends the
  partition table at `part_table_addr` (the tree flashes it only with
  `xmake partition`).

## Ported examples

Batches 1 to 4 of the per-application port.  `tests/projects/<name>/` holds a
self-contained copy of the application (its `*.c`/`*.S`/`*.cpp`, the headers it
includes from its own directory, `ndf_config.h` and `app.cfg` when it has them —
no symlink into the SDK) and an `xmake.lua` in the shape of the sysinfo
acceptance project.  The parameters are the fields of the application's
`apps.json` entry.

```sh
# in-tree oracle, clean
cd ndf-xm/<app> && rm -rf build && xmake -j8

# the external project
rm -rf /tmp/ndf-<name> && cp -r ndf-xm/addon/tests/projects/<name> /tmp/ndf-<name>
cd /tmp/ndf-<name>
NDF_SDK_DIR=/path/to/ndf-xm xmake f --board=devkit -c
NDF_SDK_DIR=/path/to/ndf-xm xmake
for f in app.bin loader.bin rtcboot.bin xip.bin ota.bin; do
    cmp build/$f /path/to/ndf-xm/<app>/build/$f
done
```

| Project | Source app | Rule parameters | `cmp` app / loader / rtcboot / xip / ota |
|---|---|---|---|
| `rtc_hold` | `examples/system/rtc_hold` | none (the defaults) | 0 / 0 / 0 / 0 / 0 |
| `ble_gatts` | `examples/bluetooth/ble_gatts` | `components = {"ble_host"}, xip = "all", stack1 = 4096, extra_includes = {"components/drivers/rf"}` | 0 / 0 / 0 / 0 / 0 |
| `rf_pkt` | `examples/rf/rf_pkt` | `xip = "all", stack0 = 7168, stack1 = 1024, rf_banks = 6, extra_includes = {"components/drivers/rf"}` (plus the copied `app.cfg` and `ndf_config.h`) | 0 / 0 / 0 / 0 / 0 |
| `cpp_test` | `components/lib/test_apps/cpp_test` | `cpp = true` (no `unit_main`: the application defines its own `main()`) | 0 / 0 / 0 / 0 / 0 |
| `ble_adv` | `examples/bluetooth/ble_adv` | `extra_includes = {"components/drivers/rf"}` | 0 / 0 / 0 / 0 / 0 |
| `ble_central` | `examples/bluetooth/ble_central` | `components = {"ble_host"}, xip = "all", stack1 = 4096, extra_includes = {"components/drivers/rf", "examples/bluetooth/ble_gattc"}` | 0 / 0 / 0 / 0 / 0 |
| `ble_conn` | `examples/bluetooth/ble_conn` | `extra_includes = {"components/drivers/rf"}` | 0 / 0 / 0 / 0 / 0 |
| `ble_gattc` | `examples/bluetooth/ble_gattc` | `components = {"ble_host"}, xip = "all", stack1 = 4096, extra_includes = {"components/drivers/rf"}` (plus the copied `client.h`) | 0 / 0 / 0 / 0 / 0 |
| `ble_gatts_multi` | `examples/bluetooth/ble_gatts_multi` | `components = {"ble_host"}, xip = "all", stack1 = 4096, extra_includes = {"components/drivers/rf", "ble_gatts"}` (its `#include "../ble_gatts/main.c"` is resolved by the copied `ble_gatts/main.c`) | 0 / 0 / 0 / 0 / 0 |
| `ble_multi` | `examples/bluetooth/ble_multi` | `components = {"ble_host"}, xip = "all", stack1 = 4096, extra_includes = {"components/drivers/rf"}` | 0 / 0 / 0 / 0 / 0 |
| `ble_scan` | `examples/bluetooth/ble_scan` | `extra_includes = {"components/drivers/rf"}` | 0 / 0 / 0 / 0 / 0 |
| `ble_sniff` | `examples/bluetooth/ble_sniff` | `components = {"ble_host"}, xip = "all", stack1 = 4096, extra_includes = {"components/drivers/rf"}` | 0 / 0 / 0 / 0 / 0 |
| `usb_cdc` | `examples/usb/usb_cdc` | none (the defaults) | 0 / 0 / 0 / 0 / 0 |
| `usb_msc` | `examples/usb/usb_msc` | none (the defaults) | 0 / 0 / 0 / 0 / 0 |
| `storage` | `examples/storage/storage` | none (the defaults) | 0 / 0 / 0 / 0 / 0 |
| `bench` | `examples/system/bench` | none (the defaults) | 0 / 0 / 0 / 0 / 0 |
| `rf_154` | `examples/rf/rf_154` | `stack0 = 8192, stack1 = 4096` (plus the copied `app.cfg` and `ndf_config.h`) | 0 / 0 / 0 / 0 / 0 |
| `rf_cal` | `examples/rf/rf_cal` | `stack1 = 4096` (plus the copied `app.cfg` and `ndf_config.h`) | 0 / 0 / 0 / 0 / 0 |
| `rf_selfcap` | `examples/rf/rf_selfcap` | `xip = "all", stack0 = 8192, stack1 = 1024, extra_includes = {"components/drivers/rf"}` (plus the copied `app.cfg` and `ndf_config.h`) | 0 / 0 / 0 / 0 / 0 |
| `rf_test` | `examples/rf/rf_test` | `extra_includes = {"components/drivers/rf"}` (no `ndf_config.h` in the tree) | 0 / 0 / 0 / 0 / 0 |
| `rf_wifi` | `examples/rf/rf_wifi` | `stack0 = 8192, stack1 = 4096` (plus the copied `app.cfg` and `ndf_config.h`) | 0 / 0 / 0 / 0 / 0 |
| `rfctl` | `examples/rf/rfctl` | `xip = "all", stack1 = 4096, extra_includes = {"components/drivers/rf"}` (plus the copied `app.cfg`; the tree has no `ndf_config.h` here) | 0 / 0 / 0 / 0 / 0 |
| `rfctl_uart` | `examples/rf/rfctl_uart` | `xip = "all", stack1 = 4096, extra_includes = {"components/drivers/rf", "rfctl"}` (plus the copied `app.cfg` and `ndf_config.h`; its `#include "../rfctl/main.c"` is resolved by the copied `rfctl/main.c`) | 0 / 0 / 0 / 0 / 0 |
| `rf_afc` | `examples/rf_lab/rf_afc` | none (the defaults, plus the copied `ndf_config.h`) | 0 / 0 / 0 / 0 / 0 |
| `rf_dma` | `examples/rf_lab/rf_dma` | `extra_includes = {"components/drivers/rf"}` | 0 / 0 / 0 / 0 / 0 |
| `rf_dumpinfo` | `examples/rf_lab/rf_dumpinfo` | `extra_includes = {"components/drivers/rf"}` | 0 / 0 / 0 / 0 / 0 |
| `rf_hop` | `examples/rf_lab/rf_hop` | `extra_includes = {"components/drivers/rf"}` | 0 / 0 / 0 / 0 / 0 |
| `rf_modem` | `examples/rf_lab/rf_modem` | `extra_includes = {"components/drivers/rf"}` (plus the copied `ndf_config.h`) | 0 / 0 / 0 / 0 / 0 |
| `rf_ota` | `examples/rf_lab/rf_ota` | `extra_includes = {"components/drivers/rf"}` | 0 / 0 / 0 / 0 / 0 |
| `rf_ota_uart` | `examples/rf_lab/rf_ota_uart` | `extra_includes = {"components/drivers/rf", "rf_ota"}` (plus the copied `ndf_config.h`; its `#include "../rf_ota/main.c"` is resolved by the copied `rf_ota/main.c`) | 0 / 0 / 0 / 0 / 0 |
| `rf_probe` | `examples/rf_lab/rf_probe` | `extra_includes = {"components/drivers/rf"}` | 0 / 0 / 0 / 0 / 0 |
| `rf_range` | `examples/rf_lab/rf_range` | `extra_includes = {"components/drivers/rf"}` | 0 / 0 / 0 / 0 / 0 |
| `rf_state` | `examples/rf_lab/rf_state` | `extra_includes = {"components/drivers/rf"}` | 0 / 0 / 0 / 0 / 0 |
| `rf_state_uart` | `examples/rf_lab/rf_state_uart` | `extra_includes = {"components/drivers/rf"}` (plus the copied `ndf_config.h`) | 0 / 0 / 0 / 0 / 0 |
| `rf_txsweep` | `examples/rf_lab/rf_txsweep` | `extra_includes = {"components/drivers/rf"}` | 0 / 0 / 0 / 0 / 0 |
| `box3_audio` | `examples/box3/box3_audio` | none (the defaults) | 0 / 0 / 0 / 0 / 0 |
| `box3_i2c` | `examples/box3/box3_i2c` | none (the defaults) | 0 / 0 / 0 / 0 / 0 |
| `box3_lcd` | `examples/box3/box3_lcd` | none (the defaults) | 0 / 0 / 0 / 0 / 0 |
| `box3_mic` | `examples/box3/box3_mic` | none (the defaults) | 0 / 0 / 0 / 0 / 0 |
| `box3_touch` | `examples/box3/box3_touch` | none (the defaults) | 0 / 0 / 0 / 0 / 0 |

Batch 3 is the RF group: the seven `examples/rf` applications of this table
(`rf_pkt` came with batch 2) and the twelve `examples/rf_lab` ones.  They keep
the tree's defaults for everything the entry does not name — `rf_banks` stays
`7` (only `rf_pkt` selects 6, its `app.cfg` says so) — and none of them needs a
new rule parameter: `app.cfg`, `ndf_config.h`, the small stacks and the
`components/drivers/rf` include directory are the existing knobs.  The two
`*_uart` applications include the source of their sibling by a relative path,
so the sibling's `main.c` is copied into a subdirectory of the same name and
added to `extra_includes`, the trick `ble_gatts_multi` uses.

Batch 4 is the BOX-3 group (`examples/box3`): five plain applications — a
single `main.c`, no `app.cfg`, no `ndf_config.h`, no rule parameters — so they
are the simplest ports of the suite.  They are built with `--board=devkit`
like the rest: the devkit and box3 boards share every image parameter (boot
addresses, XIP layout, partition table); only the default serial port differs,
and nothing here flashes.

`cpp = true` makes the rule compile `components/lib/cxx/cxx.cpp` and pass the
engine's C++ flags (`-std=gnu++17 -fno-exceptions -fno-rtti
-fno-threadsafe-statics -fno-use-cxa-atexit`) — the same lists the in-tree
build uses.

## Test suite

`tests/projects.tsv` is the manifest: one line per ported application,
`<name><TAB><path in the SDK>`, sorted by name.  All 41 projects are in it
(the acceptance project `sysinfo`, the five originals, the twelve of batch 2,
the nineteen RF applications and the five of the box3 group).

`tests/run.sh` turns the manifest into a repeatable check.  For each line it

1. rebuilds the in-tree oracle from scratch: `(cd "$SDK/$path" && rm -rf build
   && xmake -j8)`,
2. copies `tests/projects/<name>` to a `mktemp -d` directory outside the SDK,
   configures it with `NDF_SDK_DIR="$SDK" xmake f --board=devkit -c` and builds
   it with `xmake -j8`,
3. `cmp`s `app.bin`, `loader.bin`, `rtcboot.bin`, `xip.bin` and `ota.bin`
   against the oracle; the first difference stops the project and the run, and
   is printed with the image name and the byte offset,

then prints one line per project (`OK <name> <app.bin size>` / `FAIL …`) and a
final `<N> projects, <M> failed`.  It never flashes, never opens the port and
never runs `make`; the whole run takes 20–40 minutes.

```sh
cd ndf-xm/addon
bash tests/run.sh                        # every project, oracles rebuilt
bash tests/run.sh --no-oracle            # compare with the existing build/
bash tests/run.sh --only 'rf_*'          # name filter (shell glob, quote it)
bash tests/run.sh --only 'box3_*' --dry-run   # print the commands only
NDF_SDK_DIR=/path/to/ndf-xm bash tests/run.sh  # SDK elsewhere
```

| Option | Meaning |
|---|---|
| `--no-oracle` | skip step 1; requires an existing `$SDK/$path/build/app.bin` |
| `--only <pattern>` | only the names matching the shell glob |
| `--dry-run` | print the oracle/external commands (and the paths compared) |
| `--keep` | keep the temporary directory, with the build trees and the logs |
| `-j <n>` | build jobs, default 8 |

The temporary directory is removed on success; on a failure it is kept and its
path printed, together with the tail of the failing log.  The exit status is 0
only when every selected project built and matched.  `NDF_SDK_DIR` selects the
SDK; without it the script uses the tree it lives in.

## Not ported yet

- `packages/e/esp-ndf` (toolchain kind: `xtensa-esp-elf`, `esptool`,
  `esp-ndf-sdk`) and `packages/e/esp-ndf-sdk` (`NDF_SDK_DIR` payload), so the
  addon is installed locally and the SDK is found through `$NDF_SDK_DIR`.
- Templates `ndf.unit`, `ndf.ble`, `ndf.wifi`; the applications outside
  `examples/` (the 97 `apps.json` entries under `components/*/test_apps` and
  `tests/`).  Every `examples/` application is ported.
- Namespaced tools: `menuconfig`, `partition`, `backtrace` (options are
  `xmake l @addon/esp-ndf/...`, or a plugin with a unique name like
  `ndf-partition`).
- Boards other than the ESP32-S3; the chips of `boards.json` are only serial
  port aliases here.
- `xmake partition`/`xmake backtrace` equivalents, `config-doc`, `test`,
  `list`, `build-all`, `security-test`.
- Publishing to `xmake-addons` and the pinned `xmake-addons.lock` (P3).
