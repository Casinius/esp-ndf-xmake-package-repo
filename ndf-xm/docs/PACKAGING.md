# Turning ndf-xm into a development package

Status: proposal (branch `ndf-sdk-package`). Nothing here is implemented yet; the point is to agree on the shape before
building it.

## Where the tree is today

`ndf-xm` is a *monorepo that builds itself*:

- `xmake.lua` at the root reads `apps.json`, creates one target per application (138 of them), and selects the
  application from the current directory or `--app`;
- per-application settings (components, xip, stacks, defines, test keys) live in `apps.json`, with `app.cfg` and
  `ndf_config.h` as per-app overrides;
- the SDK sources are compiled *into every application* — there is no `libndf.a`, no installed headers, no version;
- host tooling (`tools/ndf_test.py`, `build_all.py`, `ndfconfig`, `mkpart.py`, `mkunwind.py`, …) assumes it runs from
  inside the tree;
- the toolchain is taken from `$HOME/.espressif/...` (with `NDF_XTENSA`/`--xtensa` overrides), esptool from PATH or the
  xmake package.

That is fine for developing the SDK and its 138 applications. It is not usable as a *development package*: a user cannot
put their own application outside the tree, cannot pin a version, and cannot `#include <ndf.h>` against an installed SDK.

## The three shapes this could take

### A. ESP-IDF-style SDK (recommended)

A versioned, installed SDK with its own CLI, the way `idf.py` and `export.sh` work for ESP-IDF:

```
~/.ndf/versions/1.0.0/      xmake.lua, xmake/, components/, tools/, docs/, examples/, templates/
~/.ndf/current -> 1.0.0
~/.ndf/bin/ndf              the CLI
```

```sh
ndf new myapp --components ble_host,wifi --xip all    # template with xmake.lua + ndf.cfg + main.c
cd myapp && ndf build && ndf flash && ndf monitor
ndf menuconfig / ndf test / ndf partition / ndf backtrace
ndf doctor                                            # toolchain, esptool, board, versions
NDF_ROOT=~/.ndf/versions/1.0.0 ndf build              # pin per project, as idf.py does with IDF_PATH
```

Distributed as a GitHub release tarball plus `install.sh` (checksum, `~/.ndf/versions/<ver>`, symlink swap), and later as
an AUR/Homebrew/Nix recipe that depends on the toolchain. The build stays source-based (xmake compiles the SDK files the
application needs), which is what the current tree already does well and keeps the `xip`/`no-accel`/`defs` matrix out of
the packaging problem.

### B. Library package (prebuilt)

`libndf.a` + `include/` + a `ndf.pc`/CMake config, consumed from a normal xmake/CMake project:

```lua
add_requires("esp-ndf 1.0.0")
target("myapp") add_packages("esp-ndf") ...
```

Tempting because the build system is already xmake (`add_requires`/`xmake-repo` entry would be natural), but the SDK is
*configuration*, not a fixed library: `xip` (off/lib/all), `no-accel`, stack sizes, boot layout, OTA offsets and per-app
`defs` all change the generated code, and some of it (`--defsym` stack sizes, `link.ld`, the two-stage LBEG fix, the
loader/rtcboot images) only exists at link/image time. A prebuilt archive would have to pick a canonical configuration
and would silently be wrong for anyone who changes one. Recommended only as an *optional* "canonical build" artifact
(one `xip=lib`, `no-accel=n` archive) for people who accept the default configuration.

### C. Distribution package

deb/rpm/AUR/Nix package that installs A and pulls the toolchain in as a dependency. This is mostly packaging metadata on
top of A; it makes sense once A has releases, not before.

## What has to change in the tree (A)

1. **Applications outside the SDK.** The root `xmake.lua` must stop being the only way to define an application. Add a
   reusable project file, e.g. `xmake/ndfapp.lua`, that an application's own `xmake.lua` includes:

   ```lua
   -- myapp/xmake.lua
   NDF_ROOT = os.getenv("NDF_ROOT") or "~/.ndf/current"
   includes(path.join(NDF_ROOT, "xmake/ndfapp.lua"))
   ndf_app {
       name = "myapp",
       sources = { "*.c" },
       components = { "ble_host", "wifi", "lwip", "net", "tls" },
       xip = "all", stack1 = 4096,
   }
   ```

   `ndf_app{}` is the same configuration code `xmake/ndf.lua` already has (`cfg_of`, flags, sources, link, images), just
   fed from the application instead of from `apps.json`. The in-tree applications keep working through `apps.json` —
   the two paths must produce identical images (the byte-for-byte comparison against the old make build is the test).

2. **A project file instead of `app.cfg` + `apps.json`.** A user project carries `ndf.cfg` (or keeps `app.cfg`): project
   name, components, xip/stack/boot/ota settings, test keys. `apps.json` stays an SDK-internal registry for the 138
   in-tree applications.

3. **Version and API surface.** `NDF_VERSION` / `ndf_version.h`, semantic tags (`v1.0.0`), a short `CHANGELOG.md`, and a
   documented stability promise for `components/include/*.h` (which parts are API, which are private). Today the public
   headers are already separated (`components/include`), so this is mostly a policy plus a header.

4. **Toolchain handling.** `ndf doctor` checks `xtensa-esp-elf` (version pinned per SDK release), `esptool`, the board
   in `boards.json`, and xmake. Optional `ndf install-toolchain` can download Espressif's pinned tarball the way
   `idf_tools.py` does; the alternative (require an existing ESP-IDF install) is less friendly but zero-maintenance.
   The GPL toolchain should be downloaded, not bundled in the release tarball.

5. **CLI.** A thin wrapper around xmake (and the existing python tools), not a new build system: `build`, `flash`,
   `monitor`, `run`, `test`, `menuconfig`, `partition`, `backtrace`, `doctor`, `new`, `upgrade`, `versions`. Inside an
   application folder the wrapper is almost a pass-through — the work is templates, install/upgrade and `doctor`.

6. **Templates and examples.** `ndf new` templates: minimal (`blink`), unit-test app, BLE, Wi-Fi/HTTP, RF. They are the
   in-tree examples trimmed to an outside project; keep them generated from the tree so they cannot rot (a CI check
   builds every template).

7. **Documentation split.** `docs/BUILD.md` is already the build contract; add a user-facing `GETTING_STARTED.md` (install,
   `ndf new`, flash, monitor) and keep internals (`TESTING.md`, `PORTING.md`, `RF_*`) where they are.

8. **Release engineering.** CI builds all 138 applications plus every template against the pinned toolchain, runs the host
   fuzzers (`security-test`), and publishes a tarball with checksums. The byte-for-byte comparison against the old make
   build stays the regression test for the build port.

## Roadmap

| Phase | Work | Rough size |
|---|---|---|
| P0 | `ndf_app{}` + external-project support; one out-of-tree example built in CI; images still byte-identical in-tree | 1–2 days |
| P1 | install layout + `install.sh` + `ndf` CLI (`new/build/flash/monitor/doctor`) + templates + first tagged release | 2–3 days |
| P2 | `ndf.cfg` manifest, versions/`upgrade`, toolchain installer, docs split, CI matrix | 2–4 days |
| P3 | optional canonical prebuilt archive / xmake-repo entry; distro recipes | as needed |

## Open questions

1. Which shape is meant by "esp32-devel": an ESP-IDF-style installed SDK with its own CLI (A), a distro package
   (C), or a library/package for another build system (B)? A is what I would build first; B/C sit on top of it.
2. Toolchain: should the package download and pin `xtensa-esp-elf` + `esptool` itself, or keep requiring an ESP-IDF
   install (`--xtensa` / `NDF_XTENSA`)? The former is friendlier and makes versions reproducible; the latter is less work
   and matches today.
3. Do we want a *canonical prebuilt* library as well, or is source compilation per application acceptable? (Recommendation:
   source; the configuration matrix makes prebuilt archives misleading.)
4. Should the monorepo keep its 138 in-tree applications and tests as the SDK's own suite (yes, in my opinion), with the
   installed SDK shipping only `components/`, `xmake/`, `tools/`, `docs/` and the templates?
