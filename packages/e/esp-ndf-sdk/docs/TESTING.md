# Testing esp-ndf

Every test is its own application: a folder with its sources and an entry in `apps.json`, built and run
on its own, as in ESP-IDF's `components/<x>/test_apps`. `xmake` inside the folder builds it.

```
components/drivers/spi/test_apps/spi_unit/
    test_spi.c        void test_spi(void) {...}   NDF_UNIT(010, spi);
    test_spi_hd.c
    ndf_config.h      (optional) options for this test only
    app.cfg           (optional) build options (menuconfig writes both)

apps.json             { "path": "components/drivers/spi/test_apps/spi_unit",
                        "unit_main": true, "test": { "kind": "unit", "board": "devkit" } }
```

## Running

| What | Command |
|---|---|
| one test application | `cd components/drivers/spi/test_apps/spi_unit && xmake flash monitor` |
| and judge it | `xmake test` (in that folder) |
| every unit test of a component | `python3 tools/ndf_test.py run components/drivers/spi` |
| every unit test on the DEVKIT | `python3 tools/ndf_test.py run --board devkit` (top level) |
| list them | `xmake list` |
| build everything | `xmake build-all` |
| host fuzzers + signature check | `xmake security-test` |

`tools/ndf_test.py` builds, flashes, reads the console and reports PASS / FAIL / TIMEOUT per application; the console of a
failing run is kept in `build/testlogs/`. It uses the boards in `boards.json` and stops when the board's USB port
is missing (never retries a board that dropped off the bus: recover it over JTAG first, see `tools/gdb.sh`).

## Keys in an application's `apps.json` entry

| Key | Meaning | Default |
|---|---|---|
| `unit_main` | link the generic runner `xmake/unit_main.c`: runs every registered test, prints `=== unit: P/N passed ===` | app has its own `main()` |
| `components` | optional components: `components/<c>/*.c` and one level of subfolders | none |
| `xip` | `off` / `lib` / `all` — code from flash | `lib` |
| `stack0`, `stack1` | core stacks in bytes | `16384` |
| `defs` | extra `-D` defines for this application | none |
| `test.kind` | `unit` self-checking, run by default / `bench` prints numbers / `manual` needs a scope, a second board or a host script | `example` (not run) |
| `test.board` | `devkit`, `box3` | `devkit` |
| `test.pass` | regex that ends the run and means pass | `=== unit: (\d+)/(\d+) passed ===` with both numbers equal |
| `test.timeout` | seconds to wait | 60 |
| `test.host` | host script to run (manual tests) | none |
| `test.note` | wiring / setup the test needs | none |
| `extra_includes` | extra include directories (private driver headers) | none |

An application may add its own `<app>/ndf_config.h` (C options) and `<app>/app.cfg` (build options, written by
`xmake menuconfig`): `app.cfg` holds `KEY = value` lines with the same key names, and `KEY ?=` means "only if
`apps.json` and the command line did not set it".

## Writing a test

```c
#include "test.h"                       // CHECK(cond), METRIC(name, fmt, ...), WAIT_FOR(cond, ms), CYCLES(stmt)
void test_foo(void) { CHECK(foo_init() == 0); METRIC("foo cycles", "%u", CYCLES(foo_run())); }
NDF_UNIT(010, foo);                     // order inside the application (010, 020, ...)
```

Tests that use `unit.h` (`TEST(name) { UASSERT(...); }`) register themselves; an application with its own `main()` calls
`unit_run(NULL)`.

## Where things are

| Folder | Holds |
|---|---|
| `components/<c>/test_apps/` | tests of that component (`arch`, `soc`, `lib`, `drivers/<driver>`) |
| `tests/` | tests that span components: DMA + interrupt stress, the 24 h soak, runtime pieces |
| `examples/` | demonstrations to read and copy, grouped by area; none of them is a test |
| `bench/` | the ESP-IDF / esp-hal siblings and the data behind docs/PERFORMANCE.md |

Wiring for the DEVKIT tests: [WIRING.md](WIRING.md). Security tests: [../SECURITY.md](../SECURITY.md).
