# esp-ndf xmake addon

The xmake addon of the **esp-ndf** bare-metal SDK, modelled on
[`esp32-devel`](https://github.com/xmake-addons/esp32-devel).  It ships the
cross toolchain, the application rule, the build options and the project
templates, so an application outside the SDK tree builds the same images as
the in-tree application:

```
xmake addon --install "$PWD"
xmake create -t ndf.blink -l c myapp && cd myapp
xmake f --board=devkit
xmake                 # app.elf, loader.bin, rtcboot.bin, app.bin, xip.bin, ota.bin, partitions.bin
xmake flash           # build, then flash (same as install)
xmake install         # flash
xmake monitor         # serial console only
xmake run             # flash, then the serial console
xmake clangd          # write compile_commands.json for the editor (clangd)
```

No environment variable is needed: `add_requires("esp-ndf")` installs the SDK
payload (`esp-ndf-sdk`), the cross compiler (`xtensa-esp-elf`) and esptool
(`esptool`) as xmake packages, the same way `esp32-devel` binds the esp-idf
toolchain.  `$NDF_SDK_DIR` is only an override.

This is phase **P2 (packaging)**: two xmake packages
([`xmake-repo/`](xmake-repo/README.md)) replace the `$NDF_SDK_DIR` requirement,
two templates (`ndf.blink` in C, `ndf.cpp` in C++), the acceptance project (`tests/projects/sysinfo`)
and the 41 ported applications of batches 1 to 4 (see
[Ported examples](#ported-examples)), plus the suite that rebuilds and
compares all of them (`tests/run.sh`, see [Test suite](#test-suite)) — now
through the package, with no `NDF_SDK_DIR`.  What is still missing is listed
under [Not ported yet](#not-ported-yet).

## Layout

```
esp-ndf-addon/                     this repository (the addon)
esp-ndf-sdk/                       the sibling SDK tree (sources + the xmake engine)
addon.lua                          addon("esp-ndf") set_sourcedir("src")
xmake-repo/packages/e/esp-ndf/     the toolchain package: xtensa-esp-elf + esptool + esp-ndf-sdk
xmake-repo/packages/e/esp-ndf-sdk/ the SDK payload (components/, xmake/, tools/), NDF_SDK_DIR
src/toolchains/ndf/                the cross toolchain + the two-stage front end
src/rules/ndf/xmake.lua            the application rule (`@addon/esp-ndf/app`)
src/includes/config/xmake.lua      the options (`@addon/esp-ndf/config`)
src/includes/ndf/xmake.lua         compatibility alias of includes/config
src/modules/private/               board table, toolchain/esptool lookup, the rule driver
src/templates/c/ndf/blink/         xmake create -t ndf.blink
src/templates/c/ndf/cpp/           xmake create -t ndf.cpp
tests/projects/<name>/             a ported application (self-contained: sources + xmake.lua)
tests/projects.tsv                 the manifest: <name> <TAB> <path in the SDK>, sorted
tests/run.sh                       the suite: oracle, external build, cmp of the images
```

The rule does not reimplement the build: it configures the target through
`<sdk>/xmake/engine.lua`, which is the same engine the in-tree `xmake.lua`
uses (`xmake/ndf.lua`).  Source lists, flags, `link.ld` preprocessing and the
image steps are shared, so for the same configuration the images are
byte-identical.  `<sdk>` is the install directory of the `esp-ndf-sdk`
package.

## Requirements

| What | Where |
|---|---|
| xmake | 3.1.2 or newer |
| `esp-ndf` package | `xmake-repo/packages/e/esp-ndf` (published to xmake-repo in P3), installed by `add_requires("esp-ndf")` |
| SDK tree | the `esp-ndf-sdk` package of the dependency chain; `--sdk_dir=<dir>` and `$NDF_SDK_DIR` override it; contains `components/`, `xmake/`, `tools/` |
| xtensa compiler | the `xtensa-esp-elf` package (a dependency of `esp-ndf`); `$NDF_XTENSA`, `xmake f --xtensa=<dir>` and `~/.espressif/tools/xtensa-esp-elf/*/...` override it |
| esptool | the `esptool` package (a dependency of `esp-ndf`); `$NDF_ESPTOOL` and `PATH` override it |
| serial port | `--port=/dev/ttyUSB0`, or `boards.json` in the SDK |

The SDK of a build is resolved in this order:

1. `xmake f --sdk_dir=<dir>` (explicit),
2. `$NDF_SDK_DIR`,
3. the `esp-ndf-sdk` package the project installed (the normal case),
4. when the project sits inside the esp-ndf checkout, the `esp-ndf-sdk/`
   directory the addon finds by walking up or looking next to itself (it
   looks for `xmake/ndf.lua` + `components/`; in this repository that is the
   sibling of `esp-ndf-addon/`).

## Install the addon

From the addon directory:

```sh
cd esp-ndf-addon
xmake addon --install "$PWD"      # an absolute path is required here
xmake addon --list                # -> esp-ndf latest (rules, toolchains, modules, templates, includes)
xmake addon --remove esp-ndf      # to reinstall after editing the payload
```

> `xmake addon --install .` can resolve `.` to an enclosing xmake project when
> the addon directory is nested inside one (xmake picks the outermost
> `xmake.lua`), so use the absolute `"$PWD"`.

The addon declares `serial-tools` as a dependency.  If it is not installed,
`xmake run` still works: the monitor falls back to
`python3 -m serial.tools.miniterm`.  A dry run (`xmake monitor --dry-run`)
always prints that miniterm command: the serial-tools console has no dry run
and must never open the port.

## Create and configure

```sh
cd /tmp
xmake create -t ndf.blink -l c ndf-blink     # relative name; an absolute path is joined to the cwd
cd ndf-blink
xmake f --board=devkit                        # installs the packages on the way
xmake
```

`xmake f` installs `esp-ndf` and its dependencies (`esp-ndf-sdk`,
`xtensa-esp-elf`, `esptool`) into the project's `build/.packages` (the local
SDK payload) and the xmake package cache (the tools), then resolves the SDK
and the compiler from their environment.  To see what a configured project
got:

```sh
# the SDK payload of this project: envs.NDF_SDK_DIR
cat build/.packages/e/esp-ndf-sdk/*/*/manifest.txt

# the toolchain package: deps, NDF_GCC_PREFIX, PATH
cat ~/.xmake/packages/e/esp-ndf/latest/*/manifest.txt
```

`xmake require --info esp-ndf` prints the same dependency chain
(`esp-ndf -> xtensa-esp-elf, esptool, esp-ndf-sdk`) and the exported envs, but
xmake 3.1.2 refuses to resolve it in a project configured for the `cross`
platform (`no any matched platform for this package(esp-ndf)`); run it from a
host project that requires the package.

> xmake 3.1.2 resolves the *outermost* `xmake.lua` when a project is nested
> inside another xmake project.  `tests/run.sh` builds every project in a
> temporary directory outside the checkout, so the suite never hits this; a
> project edited in place under `esp-ndf-addon/` is not nested in an xmake
> project and builds normally.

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
| `cpp` | a C++ application (adds `components/lib/cxx/cxx.cpp` and the ETL include directory) | auto-detected |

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
| `--sdk_dir` | directory | SDK tree (wins over `$NDF_SDK_DIR` and the package) |
| `--dry-run` | `y`, `n` | print the flash/monitor commands, do not run them |

### task options (`xmake flash`, `xmake monitor`)

The two tasks are defined by the same include, so every project that loads it
gets them (a global plugin would collide with the other board addons):

| Task option | Task | Meaning |
|---|---|---|
| `--dry-run` | `flash`, `monitor` | print the commands, do not run them |
| `--port=<dev>` | `flash`, `monitor` | serial port (default: the `xmake f --port`, then `boards.json`) |
| `--baud=<rate>` | `flash` | flashing baud rate (default: the `xmake f --baud`) |
| `--monitor_baud=<rate>` | `monitor` | monitor baud rate (default: the `xmake f --monitor_baud`) |

## Build, flash, monitor

```sh
xmake                 # app.elf, app.bin, app_ram.elf, xip.bin, ota.bin,
                      # loader.bin, rtcboot.bin, partitions.bin
xmake flash           # build the target, then esptool write_flash
xmake install         # esptool write_flash
xmake monitor         # serial console only, no flashing
xmake run             # flash, then the serial console
xmake -P . clean      # remove the build directory
```

`xmake flash` and `xmake monitor` are project tasks of
`includes("@addon/esp-ndf/config")`; the SDK's in-tree build defines its
`flash`/`monitor` tasks the same way.  `flash` builds the selected/default
target first, like the in-tree `xmake flash`, then writes the same regions as
`xmake install`; `monitor` does not flash.

The flash layout is the tree's fast-boot image:

| Offset | Image |
|---|---|
| `0x0` | `loader.bin` |
| `0x1000` | `rtcboot.bin` |
| `0x2000` | `app.bin` (`boot_load_addr`) |
| `0x300000` | `xip.bin` (`xip_addr`, only when `xip` != `off`) |
| `0x80000` | `partitions.bin` (`part_table_addr`) |

A dry run prints the exact commands and never opens the port (the flash dry
run still builds, so the images it prints exist):

```sh
xmake flash --dry-run
# xmake b <target>
# <esptool> --chip esp32s3 -p <port> --baud 460800 write_flash 0x0 .../loader.bin
#           0x1000 .../rtcboot.bin 0x2000 .../app.bin 0x300000 .../xip.bin
#           0x80000 .../partitions.bin

xmake monitor --dry-run
# python3 -m serial.tools.miniterm <port> 115200

xmake f --dry-run=y
xmake install -y
# the same esptool line
```

`on_run`/`on_install` flash, `on_run` then opens the console through the
`serial-tools` addon (or the pyserial miniterm fallback); the `monitor` task
opens only the console.

## C++

The SDK is C, but an application can be written in C++ without any glue:
every public header (`components/include/*.h` and `components/*/include/*.h`)
wraps its declarations in `extern "C"` itself, right after `#pragma once`, so

```cpp
#include <ndf.h>
#include <console.h>
#include <sys.h>
```

is enough — no `extern "C" { #include ... }` around them, and the same headers
still compile as C.

The entry point is `NDF_MAIN` (`ndf.h`):

```cpp
#include <ndf.h>
#include <console.h>
#include <sys.h>

NDF_MAIN
{
    printf("hello from C++\n");
    for (;;) delay_ms(1000);
}
```

C++ mangles `main()`, while the startup code (`components/soc/esp32s3/sys.c`)
calls the plain C symbol: `NDF_MAIN` expands to `extern "C" int main(void)`
in C++ and to `int main(void)` in C.

**Detection.** The rule turns the C++ path on by itself when the target's
sources contain a `.cpp`, `.cc` or `.cxx` file: it adds
`components/lib/cxx/cxx.cpp` to the build, compiles the C++ files with
`-std=gnu++23 -fno-exceptions -fno-rtti -fno-threadsafe-statics
-fno-use-cxa-atexit` (the in-tree list, minus `-fno-builtin` for C++), and
puts the Embedded Template Library on the include path.  A rule parameter
overrides the detection: `cpp = false` turns the path off again, `cpp = true`
forces it for a target whose files are named `.c`:

```lua
target("myapp")
    add_rules("@addon/esp-ndf/app")     -- src/main.cpp: the C++ path is detected
    add_files("src/*.cpp")
```

**C++23, and the ETL instead of the standard containers.** The C++ standard
is `gnu++23`; the containers come from [ETL 20.49.0](https://github.com/ETLCPP/etl)
(headers in the SDK: `components/lib/etl/include/etl/`, MIT, `etl_profile.h`
next to them).  `etl::vector`, `etl::map`, `etl::unordered_map`, `etl::queue`,
`etl::string<N>`, `etl::array`, ... have a capacity fixed at compile time and
never call the allocator; the profile is the no-exception one
(`ETL_NO_STL`, no verbose errors) with the capacity checks on, and a failed
ETL precondition ends in `ndf_panic()` — install your own hook with
`etl::set_assert_function()`.

**The runtime is not libstdc++.** `components/lib/cxx/cxx.cpp` provides
`operator new`/`operator delete` on top of `malloc`/`free`, the pure-virtual
trap, `__cxa_atexit` (statics live for ever: there is no `exit`) and
`__dso_handle`. What that means for the application:

- no `std::string`, `std::vector`, `std::function`, iostreams or any other part
  of the standard library that needs libstdc++ — they do not link; use the ETL
  containers instead;
- no exceptions and no RTTI (`-fno-exceptions -fno-rtti`): `throw`, `try`,
  `catch`, `typeid` and `dynamic_cast` do not compile;
- function-local statics are not thread-safe (`-fno-threadsafe-statics`): the
  initialisation runs on first use without a guard, so let only one core (or
  the boot path) reach it;
- the header-only parts of the standard library work as usual — `<array>`,
  `<algorithm>`, `<utility>` (`std::to_underlying`), `<type_traits>`,
  `<initializer_list>`, `consteval`, ... — because they are templates (or
  compiler features) with no library behind them.

`xmake create -t ndf.cpp -l c myapp` is a small working example: `etl::vector`
with a `consteval` capacity, `etl::sort` with a lambda, `std::to_underlying`,
`printf` and `NDF_MAIN`.

## Dev tree (the local repository)

The packages of [`xmake-repo/`](xmake-repo/README.md) are published to
`xmake-repo` in P3.  Until then a working tree registers its own repository
**once per machine**; projects then need no variable at all:

```sh
xrepo add-repo esp-ndf-local /path/to/esp-ndf-addon/xmake-repo   # once
cd esp-ndf-addon && xmake addon --install "$PWD"                 # the addon
cd /tmp && xmake create -t ndf.blink -l c ndf-blink && cd ndf-blink
xmake f --board=devkit && xmake                                   # no export needed
```

The `esp-ndf-sdk` package finds the SDK tree of the same checkout by itself:
it walks up from its own file and uses the sibling `esp-ndf-sdk/` (the one
that holds `components/` and `xmake/engine.lua`), so the payload is
symlinked from the tree and nothing is downloaded.  Two variables remain as
overrides, and **only** the addon/tests read them:

| Variable | Read by | Meaning |
|---|---|---|
| `NDF_ADDON_DIR` | `includes("@addon/esp-ndf/config")` and the test projects | register this addon repository's `xmake-repo/` as `esp-ndf-local` for one project (the equivalent of the one-time `xrepo add-repo`) |
| `NDF_SDK_DEVDIR` | the `esp-ndf-sdk` package (`on_source`/`on_install`) | install the payload from this tree instead of the auto-detected sibling (or the release tarball) |

### `error: no any matched platform for this package(esp-ndf)!`

This is xmake's way of saying the `esp-ndf` package could not be resolved
from any repository (a dev tree that was never registered, or a broken
package left over from an aborted install).  Register the local repository as
above, or remove the stale one:

```sh
xrepo rm-repo esp-ndf-local && xrepo add-repo esp-ndf-local /path/to/esp-ndf-addon/xmake-repo
xmake require --uninstall esp-ndf esp-ndf-sdk    # if a stale install remains
```

After editing the SDK, uninstall the payload to get the new tree (the dev
install is a symlink, but the engine caches nothing across builds, so a plain
rebuild is usually enough):

```sh
xmake require --uninstall esp-ndf-sdk
```

A user project in the release case needs neither variable nor a repository
line: `xmake addon --install esp-ndf` resolves the addon from
`xmake-addons`, `add_requires("esp-ndf")` resolves the packages from
`xmake-repo`, and the SDK is the `esp-ndf-sdk` package payload.

## Acceptance (P2)

```sh
# 1. install
cd esp-ndf-addon && xmake addon --install "$PWD" && xmake addon --list

# 2. the suite: an external project through the package, no NDF_SDK_DIR
bash tests/run.sh --only rtc_hold                 # oracle + cmp of five images
bash tests/run.sh --only 'box3_*' --no-oracle

# 3. a fresh copy of a test project, outside the tree
rm -rf /tmp/ndf-pkg-rtc_hold
cp -r tests/projects/rtc_hold /tmp/ndf-pkg-rtc_hold
cd /tmp/ndf-pkg-rtc_hold
NDF_ADDON_DIR=/path/to/esp-ndf-addon NDF_SDK_DEVDIR=/path/to/esp-ndf-sdk \
    xmake f --board=devkit -c
NDF_ADDON_DIR=/path/to/esp-ndf-addon NDF_SDK_DEVDIR=/path/to/esp-ndf-sdk xmake -j8
for f in app.bin loader.bin rtcboot.bin xip.bin ota.bin; do
    cmp build/$f /path/to/esp-ndf-sdk/examples/system/rtc_hold/build/$f
done

# 4. the dependency chain and the exported environments
xmake require --info esp-ndf      # in a host project, see "Create and configure"
cat build/.packages/e/esp-ndf-sdk/*/*/manifest.txt
cat ~/.xmake/packages/e/esp-ndf/latest/*/manifest.txt

# 5. in-tree regression (unchanged: the in-tree build uses xmake/ndf.lua)
cd /path/to/esp-ndf-sdk/examples/system/sysinfo && xmake
cd /path/to/esp-ndf-sdk/components/arch/test_apps/irq_latency && xmake
```

## How it works (and what differs from esp32-devel)

- The rule binds the toolchain in `on_load` (`target:set("toolchains",
  "@addon/esp-ndf/ndf")` + `{packages = "esp-ndf"}`), as esp32-devel does.
  The include also declares the package (`add_requires("esp-ndf")`), so the
  toolchain always has it; `$NDF_SDK_DIR`/`--sdk_dir`/`$NDF_XTENSA` remain
  overrides on top of the package environment.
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
- `xmake install` (and the `xmake flash` task) mirrors the tree's
  `write_flash` command and appends the partition table at `part_table_addr`
  (the tree flashes it only with `xmake partition`).
- The package payload is the SDK sources, not a prebuilt library: the build
  configuration (xip, `--no-accel`, stacks, boot/OTA layout) is resolved at
  link time.  `esp-ndf-sdk` installs `components/`, `xmake/`, `tools/`,
  `boards.json` and `LICENSE`; the applications and the addon stay in the
  repository.
- In dev mode `esp-ndf-sdk` is a *source-embed* package, so xmake installs it
  into the project's `build/.packages` (symlinks into the tree) rather than
  the global cache; the release tarball installs globally like any other
  package.

## Ported examples

Batches 1 to 4 of the per-application port.  `tests/projects/<name>/` holds a
self-contained copy of the application (its `*.c`/`*.S`/`*.cpp`, the headers it
includes from its own directory, `ndf_config.h` and `app.cfg` when it has them —
no symlink into the SDK) and an `xmake.lua` in the shape of the sysinfo
acceptance project.  The parameters are the fields of the application's
`apps.json` entry.

```sh
# in-tree oracle, clean
cd esp-ndf-sdk/<app> && rm -rf build && xmake -j8

# the external project (dev tree: the two NDF_* dev variables, never NDF_SDK_DIR)
rm -rf /tmp/ndf-<name> && cp -r esp-ndf-addon/tests/projects/<name> /tmp/ndf-<name>
cd /tmp/ndf-<name>
NDF_ADDON_DIR=/path/to/esp-ndf-addon NDF_SDK_DEVDIR=/path/to/esp-ndf-sdk \
    xmake f --board=devkit -c
NDF_ADDON_DIR=/path/to/esp-ndf-addon NDF_SDK_DEVDIR=/path/to/esp-ndf-sdk xmake
for f in app.bin loader.bin rtcboot.bin xip.bin ota.bin; do
    cmp build/$f /path/to/esp-ndf-sdk/<app>/build/$f
done
```

| Project | Source app | Rule parameters | `cmp` app / loader / rtcboot / xip / ota |
|---|---|---|---|
| `rtc_hold` | `examples/system/rtc_hold` | none (the defaults) | 0 / 0 / 0 / 0 / 0 |
| `ble_gatts` | `examples/bluetooth/ble_gatts` | `components = {"ble_host"}, xip = "all", stack1 = 4096, extra_includes = {"components/drivers/rf"}` | 0 / 0 / 0 / 0 / 0 |
| `rf_pkt` | `examples/rf/rf_pkt` | `xip = "all", stack0 = 7168, stack1 = 1024, rf_banks = 6, extra_includes = {"components/drivers/rf"}` (plus the copied `app.cfg` and `ndf_config.h`) | 0 / 0 / 0 / 0 / 0 |
| `cpp_test` | `components/lib/test_apps/cpp_test` | none (no `unit_main`: the application defines its own `main()`; the `.cpp` source enables the C++ path) | 0 / 0 / 0 / 0 / 0 |
| `etl_test` | `components/lib/test_apps/etl_test` | none (no `unit_main`: the `.cpp` source enables the C++ path and the ETL headers) | 0 / 0 / 0 / 0 / 0 |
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

`cpp` (and the detection above) makes the rule compile `components/lib/cxx/cxx.cpp`
and pass the engine's C++ flags (`-std=gnu++23 -fno-exceptions -fno-rtti
-fno-threadsafe-statics -fno-use-cxa-atexit`) plus the ETL include directory —
the same lists the in-tree build uses.  `cpp_test` and `etl_test` leave the
parameter out on purpose: their `.cpp` sources must switch the C++ path on.

## Test suite

`tests/projects.tsv` is the manifest: one line per ported application,
`<name><TAB><path in the SDK>`, sorted by name.  All 42 projects are in it
(the acceptance project `sysinfo`, the five originals, the twelve of batch 2,
the twenty RF applications and the five of the box3 group).

`tests/run.sh` turns the manifest into a repeatable check.  For each line it

1. rebuilds the in-tree oracle from scratch: `(cd "$SDK/$path" && rm -rf build
   && xmake -j8)`,
2. copies `tests/projects/<name>` to a `mktemp -d` directory outside the SDK,
   configures it with `xmake f --board=devkit -c` and builds it with
   `xmake -j8`, with `NDF_ADDON_DIR`/`NDF_SDK_DEVDIR` in the environment (the
   SDK, the compiler and esptool come from the `esp-ndf` package),
3. `cmp`s `app.bin`, `loader.bin`, `rtcboot.bin`, `xip.bin` and `ota.bin`
   against the oracle; the first difference stops the project and the run, and
   is printed with the image name and the byte offset,

then prints one line per project (`OK <name> <app.bin size>` / `FAIL …`) and a
final `<N> projects, <M> failed`.  It never flashes, never opens the port and
never runs `make`; the whole run takes 20–40 minutes.

```sh
cd esp-ndf-addon
bash tests/run.sh                        # every project, oracles rebuilt
bash tests/run.sh --no-oracle            # compare with the existing build/
bash tests/run.sh --only 'rf_*'          # name filter (shell glob, quote it)
bash tests/run.sh --only 'box3_*' --dry-run   # print the commands only
NDF_SDK_DIR=/path/to/esp-ndf-sdk bash tests/run.sh  # SDK elsewhere
```

The external builds run through the package: the script exports
`NDF_ADDON_DIR` (its own `..`, so the projects register the local repository)
and `NDF_SDK_DEVDIR` (the oracle tree, so `esp-ndf-sdk` installs from it and
nothing is downloaded).  It does **not** export `NDF_SDK_DIR`; if you set it
yourself it is passed to the external builds too, as an override.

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
tree of the *oracle*; without it the script uses the sibling `esp-ndf-sdk/`
directory.

## Not ported yet

- Publishing the two packages to `xmake-repo` and the addon to
  `xmake-addons` (P3): the release tarball, its checksum, CI for the
  templates and the `xmake-addons.lock` documentation.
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
