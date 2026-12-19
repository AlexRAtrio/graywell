# Graywell

**[Play Graywell on itch.io](https://alexratrio.itch.io/graywell)**, in the browser or as a download for Windows and macOS.

A top-down, real-time horde defence game in pixel art, built in Godot 4.7. One keeper and a ring of automatic defences hold a beacon through the night against an alien swarm that comes by the thousand, and that reads your defences and decides when to push, flank or break.

![The swarm closing on the beacon](docs/itch/screenshot_swarm.png)

| Building the base | Holding the line |
| --- | --- |
| ![Base](docs/itch/screenshot_base.png) | ![Assault](docs/itch/screenshot_assault.png) |

See [docs/design.md](docs/design.md) for the design brief and milestones, and [docs/hive.md](docs/hive.md) for how the swarm thinks.

## Running

- **Play:** open the folder in Godot 4.7 (a copy lives in `tools/godot/`, not versioned) and press F5, or on Windows run `powershell -ExecutionPolicy Bypass -File .\play.ps1`.
- **Tests:** `powershell -ExecutionPolicy Bypass -File .\run_tests.ps1` on Windows (short summary; add `-Full` for the whole log, saved to `reports/last_run.log` either way), `GODOT=/path/to/godot ./run_tests.sh` elsewhere. CI runs them on every PR.
- **Builds:** `.github/workflows/release.yml` makes the Windows and macOS downloads on a `v*` tag (draft GitHub release) or by hand from the Actions tab. `tools/release/export.ps1` makes the same builds locally.
- **Balance runs:** `tools/balance/balance.gd` plays whole headless campaigns and prints a line per night.

## Layout

- `core/` the simulation: `horde_sim.gd` (the horde, buildings, nights, economy), `flow_planner.gd` (the swarm's routing), `tile_grid.gd`. No nodes or scene tree. `core/hive/` the swarm's mind (see `docs/hive.md`): two AIs picked on the title screen, the adaptive Director (`director.gd`) and the scripted one (`scripted.gd`), plus its memory across nights.
- `game/rts/` the game scene (`horde_game.tscn`), map generation, art drawn in code, sound, music and the HUD (`ui/`).
- `game/spike/topdown_map.gd` the top-down map base the game builds on.
- `tests/` gdUnit4 suites for `core/` and the HUD.
- `addons/gdUnit4/` vendored gdUnit4.

## Workflow

One branch and one PR per milestone. Àlex playtests each milestone before merging.

## License

MIT, see [LICENSE](LICENSE). Everything in the game is made in code; third-party software is listed in [CREDITS.md](CREDITS.md).
