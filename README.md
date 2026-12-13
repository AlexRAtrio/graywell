# Graywell

A 2D pixel-art hex defense game built in Godot 4. One keeper holds Relay Beacon 7 against waves of Scrapjacks, each driven by a single **stance meter**.

See [docs/design.md](docs/design.md) for the full design brief and milestones.

## Running

- **Play:** open the folder in Godot 4.7 (a copy lives in `tools/godot/`, not versioned) and press F5, or run `tools/godot/Godot_v4.7.2-stable_win64.exe --path .`
- **Play (Windows):** `powershell -ExecutionPolicy Bypass -File .\play.ps1`
- **Tests:** `powershell -ExecutionPolicy Bypass -File .\run_tests.ps1` on Windows (short summary; add `-Full` for the whole log, saved to `reports/last_run.log` either way), `GODOT=/path/to/godot ./run_tests.sh` elsewhere. CI runs them on every PR.

## Layout

- `core/` pure, deterministic simulation (no nodes, no scene tree, injected RNG only)
- `config/` every balance number (`balance.json`, `raiders.json`), hot-reloaded in debug builds
- `game/` Godot presentation layer: reads core state, forwards input as commands
- `tests/` gdUnit4 suites against `core/`
- `addons/gdUnit4/` vendored gdUnit4 v6.2.3

## Workflow

One branch and one PR per milestone (`m0-skeleton`, `m1-…`). Àlex playtests each milestone before merging.
