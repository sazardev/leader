# Rust setup like Go's, and starting new Rust projects

- 2026-12-23
- Status: proposed (waiting for approval)

## Why

Rust in Leader is a cargo menu, in-editor tests, codelldb and the generic `langsetup`
presets. Go instead has `lua/gosetup/`, a Go-owned setup hub behind `<leader>gS`: topics
with variants, a checklist, a rename for misnamed config files, hints, and the Makefile and
.gitignore entries. Rust should feel the same, and on top of that it should be possible to
start a new Rust project (a GPUI one included) and run it from Leader: nothing in the
config creates projects today.

## Goals

- `lua/rustsetup/`, the Rust-owned counterpart of `lua/gosetup/` (same contract and keys),
  serving the `S` group of the Rust menu.
- Rust's setup presets move there: one owner per language, the way Go owns `gosetup`.
- `<leader>rSn` and `:RustNew` (from anywhere) create a Rust project from a template
  (`bin`, `lib`, `gpui`), open it and leave it ready to run and debug.
- Parity with Go's topics where Rust has an equivalent: the eight that exist today plus
  `bacon` (the Rust Air) and `lefthook` hooks.
- Keep `Sp` (checklist), `Sm` (Makefile preset) and `Sg` (.gitignore).

## Non-goals

- A dependency browser (cargo tree / outdated / audit in a picker): its own piece, after
  this one.
- Smarter `cargo run` in workspaces (`-p`, `--bin`, `--example` from the buffer): its own
  piece.
- A generic new-project flow for other languages, and hooking the desktop app's project
  picker: a later, small addition once this exists.
- Changing `langsetup` for the other languages, or `gosetup`.

## Approaches considered

- **A. More topics inside `langsetup`.** Reuses the machinery, but langsetup is
  "config files in a project that already exists" and Go already showed the dedicated
  module shape.
- **B. `lua/rustsetup/` mirroring `gosetup`, plus the new-project flow. Chosen.**
- **C. New-project flow in the app's project picker only.** Desktop-only and touches
  `gui/picker.lua`; kept as a later addition.

## Design

### The module

`rustsetup/` copies the gosetup layout and contracts:

- `init.lua`: `TOPICS`, `root()` (nearest `Cargo.toml` upward, else the git root),
  `state` / `render` / `write` (never overwrites), hints, `pick()` (checklist) and `maps()`.
- `presets/init.lua` + `presets/<topic>/<variant>.<ext>`: line 1 is the description, line 2
  `# target: <path>`, the rest is the file with `{{name}}` placeholders. Every existing
  Rust preset already has this shape, so it moves as it is.
- `vars.lua`: `name`, `binary`, `edition` from `Cargo.toml` (moved from
  `langsetup/langs/rust.lua`), plus `msrv` when `rust-version` exists.

### Topics (`<leader>rS…`)

Moved from langsetup: `rustfmt` (f), `toolchain` (t), `clippy` (l), `deny` (y),
`docker` (d), `dockerignore` (i), `ci` (c), `editorconfig` (e).
New: `bacon` (b, hot reload config) and `hooks` (h, lefthook).
Then `Sp` several, `Sm` Makefile, `Sg` .gitignore.

### New project (`Sn`, and `:RustNew` anywhere)

1. Template picker with the files it writes as the preview (`tasks.picker.choose`).
2. One input for the name or path (a path with folders wins; a bare name goes under the
   current folder).
3. `cargo new --bin|--lib <path>` (it validates the name), then the template's files
   written over it (never for files cargo did not create unless the template says so).
4. `cd` into it, open `src/main.rs`, and hint the run and debug keys (`<leader>rr`,
   the `D` group).

Templates live in `rustsetup/templates/<id>/` with `{{name}}` filled in.

### The GPUI template

`gpui` 0.3 + `gpui_platform` 0.3 from crates.io (both published December 2026), the official
quick start window in `main.rs` (`Application::new().run(...)`, `open_window` with a
`Render` view), and a README that says `cargo run` and, on Windows, that GPUI needs the
MSVC C++ build tools and the Windows SDK. The Linux features (`font-kit`, `wayland`, `x11`)
are enabled in `Cargo.toml`: harmless on Windows and macOS, needed on Linux.

### langsetup

Rust leaves `langsetup`: its entry in `NAMES`, `langs/rust.lua` and `presets/rust/` are
deleted, and the Rust menu calls `rustsetup.maps()` instead of `langsetup.maps "rust"`.
Nothing else changes for the other languages.

### What stays

The cargo commands, langtest's cargo adapter and langdebug's codelldb.

## Constraints

- GPUI is current at 0.3; the template pins `"0.3"` (caret) so patch releases resolve.
- Windows needs the MSVC toolchain to build a GPUI app; this machine has cargo 1.100.1.

## Testing

- `scripts/test-rustsetup.sh`, registered in `scripts/test.sh`: every preset parses
  (description + target), rendering with fake vars leaves no `{{}}`, `state` sees an
  existing and a misnamed file, the template files render, and `cargo new` + the template
  are written into a temp folder (a real `cargo new` when cargo is installed, never
  building gpui, which needs network).
- `docs/cheatsheets/rust.md` gets the new keys' explanations (no key tables: those come
  from the code).
