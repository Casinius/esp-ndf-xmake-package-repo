# esp-ndf local xmake repository (development only)

Two packages, the same shape as `xmake-repo`'s `esp32-devel`:

| Package | Kind | Contents |
|---|---|---|
| `packages/e/esp-ndf-sdk` | `library` | the SDK payload (`components/`, `xmake/`, `tools/`, `boards.json`), exports `NDF_SDK_DIR` |
| `packages/e/esp-ndf` | `toolchain` | deps `xtensa-esp-elf`, `esptool`, `esp-ndf-sdk`; exports `NDF_GCC_PREFIX` and `PATH`, and re-exports the dependency's `NDF_SDK_DIR` |

This directory is a *local* repository: xmake only needs `packages/<letter>/<name>/xmake.lua`, there is
no index file.  A project opts in with one line, before `add_addons("esp-ndf")`:

```lua
add_repositories("esp-ndf-local /absolute/path/to/esp-ndf-addon/xmake-repo")
```

Instead of a line per project, register the repository once on the machine; projects then need
nothing:

```sh
xrepo add-repo esp-ndf-local /absolute/path/to/esp-ndf-addon/xmake-repo
```

The addon's include still accepts `$NDF_ADDON_DIR` as the per-project equivalent (it registers this
directory for that project only).  Once the packages are published to `xmake-repo` (P3) neither is
needed.

## The SDK source: dev override vs. release

`esp-ndf-sdk` has two ways to get its payload, chosen in its `on_source`:

| Mode | When | What happens |
|---|---|---|
| dev (automatic) | the repository is a checkout next to `esp-ndf-sdk/` | `on_source` walks up from its own file, finds the sibling SDK tree (the one with `components/` and `xmake/engine.lua`) and installs the payload from it: no download, entries **symlinked**, an edit in the tree is picked up by the next build |
| dev (explicit) | `$NDF_SDK_DEVDIR=<working tree>` | same, from the given tree, whatever the checkout layout |
| release | neither | downloads `esp-ndf-sdk-<version>.tar.gz` from the GitHub release, verifies the checksum, copies `components/`, `xmake/`, `tools/`, `boards.json` and `LICENSE` into the install directory |

The checksum in `esp-ndf-sdk/xmake.lua` is a placeholder until the P3 release exists; the comment
there has the `sha256sum` recipe.  A download in dev mode would fail on it, which is why the dev
override clears the source urls instead of verifying them.

Both dev paths are read by the package only.  A project resolves its SDK tree as
`--sdk_dir` → `$NDF_SDK_DIR` → the `esp-ndf-sdk` package install directory, so no dev detail can
leak into a build.

## Checking the packages

```sh
cd /path/to/esp-ndf-addon/tests/projects/rtc_hold     # or any project with the local repo registered
xmake f --board=devkit -c
xmake require --info esp-ndf                         # deps and the envs it exports
xmake require --uninstall esp-ndf-sdk                # force a fresh SDK install
```
