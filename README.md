# OZyp

Ocelado + zypper: the graphical package manager of [Ocelado Linux](https://ocelado-linux.github.io/),
an immutable distribution based on openSUSE Tumbleweed. It finds, installs
and removes RPM packages, all in one go, with a summary before anything
changes and an easy way back. Flatpaks stay in Discover; when a package is
also on Flathub the app says so, because that one needs no reboot.

Two layouts, like [ocelado-hello](https://github.com/ocelado-linux/ocelado-hello):
a desktop window, and full screen at 1280×800 with a controller (editions
with Game Mode, in Desktop Mode only: Game Mode cannot ask for a password).

Rust with Qt 6 / QML through [CXX-Qt](https://github.com/KDAB/cxx-qt). Texts
in English, with a complete Spanish translation.

## How it works

- **Changes always go through `ocelado-update`**:
  `ocelado-update --non-interactive pkg install --name -- new -old`. zypper
  is only used to read: search, and the dry run behind the summary.
- Everything is read from the snapshot that starts **at the next boot**, not
  from the running system, so changes waiting for a reboot already count.
- The root helper works the summary out again and refuses to go on if it is
  not the one the user saw.
- Conflicts show zypper's options, none chosen. Breaking dependencies on
  purpose is never offered.
- What cannot be removed, and what needs a confirmation, is in
  [`core/src/essential.rs`](core/src/essential.rs).
- "Undo" lists installations, updates and rollbacks, not snapper's hourly
  snapshots. What each installation did is in
  `/var/lib/ozyp/history.jsonl`.

More in [`docs/design.md`](docs/design.md).

## Parts

| Folder | What | Runs as |
|---|---|---|
| `core/` | zypper and snapper parsing, safety rules, validation | – |
| `helper/` | `ozyp-query`: read only, no password | root (pkexec) |
| | `ozyp-helper`: `apply`, `rollback`, `discard`, `trust-key`; password | root (pkexec) |
| `src/`, `qml/` | interface | user |

The helpers take fixed commands and validated names, and never use a shell.

## Development

Needs Rust ≥ 1.87, a C++ compiler, Qt 6 (base, declarative, svg), lld and
libudev.

```
make && make test
make test-zypper   # real zypper and ocelado-update on throwaway snapshots (root)
make demo          # the whole app on made-up packages (root)
```

`UPDATE=/path/to/ocelado-update` tells the last two where it is (by default
in a checkout of `ocelado-packages` beside this one).

`OZYP_SCREENSHOT=/tmp/shot.png` saves a screenshot and quits,
`OZYP_NAV=wait3,down,accept` replays controller actions first and
`OZYP_CART='{"install":["mpv"],"remove":[]}'` fills the cart.
Arrow keys, Enter and Esc act like the d-pad, A and B; Ctrl+PgUp/PgDown like
L1/R1.

### Translations

The texts in `qml/` are English and each language is a file in `i18n/`.
`ozyp_en.ts` only holds the English plurals.

- After changing a text: `make translations`, then translate what is new in
  `i18n/ozyp_es.ts` (Qt Linguist opens it). `make test` fails if anything is
  missing in Spanish.
- New language: `make translations NEW=de`, translate `i18n/ozyp_de.ts` and
  add its `.qm` to `packaging/ozyp.spec`. Whatever is missing shows in English.
- To try it without installing: `make qm`, then
  `OZYP_TRANSLATIONS=$PWD/target/translations LANG=de_DE.UTF-8 ozyp`.
  `OZYP_DEBUG=1` prints the language that was loaded.

## Packaging

[`packaging/`](packaging), as in ocelado-hello: pushing a tag (`v0.1.0`) or
running *Publish to OBS* by hand sends it to
`home:Luthenis:ogc-handheld/ozyp`. Needs the `OBS_USER` and
`OBS_PASSWORD` secrets.

## License

GPL-3.0-or-later. See [LICENSE](LICENSE).
