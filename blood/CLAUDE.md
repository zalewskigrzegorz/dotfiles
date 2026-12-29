# blood — native helpers in Blood (pilot)

[Blood](https://github.com/anomalyco/blood) (MIT, **pre-alpha**, no backward compatibility before 1.0) compiles to a native binary. Needs clang at build time only. `audit-drift` is the one tool here, ported from `scriptc/audit-drift.ts` on 2026-12-29.

- **Pin**: `.chezmoidata/blood.toml` holds the version, the sha256 per host and the list of tools. Stage 27 installs the compiler, stage 29b runs `blood test`, then builds each tool into `bin/` and `~/bin`. Neither ever fails `chezmoi apply`: the last binary stays, the next apply retries.
- **Back to scriptc**: drop the name from `tools` in that file, then `bin/sync`. The `.ts` stays the source of the fallback: a change in behaviour goes into both until it is deleted.
- **New tool**: `foo_bar.blood` with `namespace foo_bar` and `pub fn main() -> u8`, tests in `foo_bar_tests.blood`, `foo-bar` in `tools`, `bin/foo-bar` in `.gitignore`.
- **Work in `blood/`**: `blood test`, at the end `blood check` and `blood lint`. Your training does not know this language: `blood guide`, `blood guide std`, `blood map --sig 'std.sys.*'`, `blood show --docs <symbol>`, and `share/skill/` in the toolchain dir.
- **Bump**: download both archives and `SHA256SUMS.txt`, `gh release verify-asset v<X> <archive> -R anomalyco/blood`, put version and sums into `blood.toml` and the version into `toolchain` in `package.blood`, run `blood rewrite --to <X>`, then test, build, compare the output. Never `blood update`. The old `~/.blood/toolchains/v*` (240 MB) goes by hand.
- **Not for** secrets, crypto or TLS: upstream says those are unaudited and the ownership checker has known gaps.

Differences from the `.ts`: a `chezmoi diff` over 1 MB works (scriptc cuts `spawnSync` there and exits 1), and an emoji path sorts after U+FFFD.
