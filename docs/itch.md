# Publishing on itch.io

Three builds come out of the `release builds` workflow (Actions tab, or a
`v*` tag): `Graywell-web` (browser), `Graywell-windows` and `Graywell-macos`.

## One-time setup

1. On itch.io: **Dashboard > Create new project**.
   - Kind of project: **HTML**.
   - Pricing: no payments (or as you like). Visibility: **Restricted** while testing, then Public.
   - Embed options: viewport **1280 x 720**, tick **Fullscreen button**. Leave *SharedArrayBuffer support* off (the web build doesn't use threads).
2. Let GitHub upload for you with butler:
   - itch.io: **Settings > API keys > Generate new API key**.
   - GitHub repo: **Settings > Secrets and variables > Actions**.
     - New secret `BUTLER_API_KEY` = that key.
     - New variable `ITCH_GAME` = `your-itch-name/graywell`, the part of the page's address.
3. Run the workflow by hand (Actions > release builds > Run workflow) or push a tag:
   `git tag v0.11.0; git push origin v0.11.0`.
   The run pushes three channels: `html5` (tick "This file will be played in the browser" on it the first time), `windows` and `mac`.

Without step 2 you can upload the three zips from the run's artifacts by hand instead.

## Page text

**Graywell**: hold Relay Beacon 7 for eight nights until the rescue ship lands.

By day you scavenge the ruins, send your named crew on risky expeditions,
burn alien nests and build: walls, gun pits, catapults, MG bunkers,
floodlights, mines. By night up to ten thousand aliens come out of the
dark. They're wary at first, but they learn where your guns are, mass out
of range, rush your killboxes or go round them, and get bolder every night.

- Every alien thinks for itself: fear, nerve, fury, and a memory the swarm passes on.
- Light matters: guns miss in the dark, and floodlights and flares scare them off.
- Fog, rain and snow; frozen rivers and bridges you can blow.
- Two maps, endless mode after the landing, and runs saved each dawn.

Controls: mouse, 1-0 for tools, Enter starts the night, Space pauses, Esc menu, F11 fullscreen.

Mac: the app isn't notarized. The first time, right-click Graywell.app and choose Open.
