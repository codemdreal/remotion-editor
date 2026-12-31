# Remotion Studio Mac

A native macOS SwiftUI timeline editor, live Remotion player, voiceover Whisper word+sentence alignment tool, and MCP server (`remotion-editor-mcp`) for programmatic video creation with AI agents.

## v2.5.2 — Re-align Audio button, stale banner, bundled Remotion skill

**Bundled skill (same release):** generated `AGENTS.md` used to say only
"follow the official Remotion documentation" and no skill file was
actually in the project, so coding agents never loaded one (the New
Project sheet also misleadingly claimed "/remotion skills"). Verified
official source: https://www.remotion.dev/docs/agents/skills /
github.com/remotion-dev/skills (`npx remotion skills add`, installs to
`.agents/skills/`). Those skills are generated from the Remotion
monorepo under the Remotion License, which restricts redistribution, so
they are NOT vendored here. Instead every project now carries this
app's own original best-practices skill at
`.agents/skills/remotion-studio-best-practices/SKILL.md` (standard
location OpenCode/Codex/Antigravity read; `.claude/skills` symlink for
Claude Code, same layout the official installer produces), AGENTS.md
orders agents to read it exactly once before coding (token economy),
and gives the official install command
(`npx skills add remotion-dev/skills`) for the full official set.
Existing projects gain the skill + section on open/alignment,
marker-guarded, never overwriting user edits.

Bug fix (hit live 2026-12-31): Sync Now existed only in the
waiting-for-audio banner, so once audio was synced there was no way in
the app to re-sync/re-align when the script changed afterwards (e.g. a
coding agent rewrote it: alignment bound to 7 old sentences, new script
40 sentences). Now the app detects a stale alignment (sentence count /
words vs the clean script, same splitter alignment uses — checked on
project open, script reload, external script/alignment edits while the
app is open, and after alignment) and shows an orange banner with a
prominent **Re-align Audio** button. The same button is always
available in the Script editor after sync. Re-align reloads the script
from disk, re-syncs scenes to the existing voiceover in `audio/`
(undoable) and re-runs Whisper alignment immediately — no waiting
banner, no size-settle delay. Generated project `AGENTS.md` tells
agents the same recovery (MCP `align_audio`, else ask for the button);
existing projects gain that section once via migration.

## v2.5.1 — Three short commands, all rules inside the project

Md Real's exact workflow (2026-12-31): he creates the project in the app
and gives the topic + details at project opening — he does not supply a
script and does not paste long prompts. Then he says only three short
commands, and the generated project `AGENTS.md` now defines each one with
the full rules embedded:

1. **"generate script"** — the agent reads the saved topic/details and
   writes the timestamped, clean and ElevenLabs expression scripts (plus
   a storyboard DRAFT), approximate duration (90s ±30 unless the project
   says otherwise), approximate scene count, and reports the word count
   + estimated spoken duration. Then it stops and waits for audio.
2. He generates audio in ElevenLabs (editing expressions/words there if
   he wants), imports it, Whisper aligns timing; the final-script paste
   step from v2.5.0 keeps the clean script matching what was spoken.
3. **"generate visual script"** — only after audio + alignment: the real
   storyboard is written/finalized from the actual audio (real sentence
   times, scene count approximate from real duration at ~6s/scene,
   keeping good draft visuals).
4. **"make the video"** — build scenes from the FINAL visual script +
   alignment and render. Audio is the truth: never cut or shortened.

The instructions are written weak-model-proof (numbered steps, exact
paths, examples, do/don't lists, verification checklists, "if X is
missing, do Y — never guess") so cheap/weak coding models still produce
the full result. Sample style capture is detailed and reusable: the
agent analyses `sample/` frame-by-frame once and saves
`sample/style-profile.md` (exact hex colours, type scale, layout/grid,
background, text amount, motion/timing/easing, transitions, pacing,
captions, logo/end-card, do/don't, reference timestamps), follows it
for script/visual/scenes, and reuses it instead of re-analysing unless
the sample changed; sample branding is never shipped. New **Captions**
on/off project setting (New Project sheet + Inspector toggle, MCP
`captionsEnabled`; legacy projects default ON): generated `AGENTS.md`
states ON/OFF clearly — ON means running bottom captions timed only
from alignment, styled per style profile, inside safe zones; OFF means
no caption overlays at all.

Existing projects gain the sections once via the
`ensureAlignmentInstruction` migration (idempotent, marker-checked;
legacy captions default ON).
MCP server 1.7.0 (create_project result carries the short commands;
`captionsEnabled` on create/update + state; `list_sample` reports
style-profile status).
No behaviour change to sync, alignment, 4K/export or rendering.

## v2.5.0 — Audio is the truth: visual storyboard + scene count from audio

The expression voiceover is never cut or shortened to hit a target —
ask for 90s ±30 and ElevenLabs may return ~3 minutes; the video follows
the audio. Three changes (Md Real, 2026-12-31):

- **Visual script / storyboard** — a fourth file in `scripts/`:
  `visual-script-storyboard.txt`, alongside timestamped / plain /
  ElevenLabs expression. Before audio it is a DRAFT (approximate scenes,
  one `## Scene N — Sentences a-b` entry each with On screen / Big text /
  Animation / Asset / Transition / Voice) that the coding agent fills in
  with the other three scripts. After Whisper alignment the app binds
  every entry to real sentence start/end times in place (Status: FINAL),
  preserving the agent's visual descriptions. Script editor gained a
  Visual Storyboard tab; MCP `get_script`/`set_script` accept
  `version=visual`. Generated `AGENTS.md` orders building scenes from the
  FINAL storyboard, cuts only on sentence boundaries, sub-visual for any
  scene over ~10s; existing projects gain the rules on next alignment.
- **Scene count from audio** — suggested scenes ≈ audio duration /
  target scene length (default ~6s, Inspector 4/6/8s, saved per project,
  old projects default 6s). 180s audio suggests ~30 scenes, 90s ~15 —
  approximate, grouping whole sentences, never forced. Projects with no
  scenes get approximately the suggested count on sync/alignment;
  existing agent-built scenes are never deleted to hit a count — a very
  different count is surfaced in the status line / Inspector / MCP note
  for the user/agent to adjust.
- **Script-stage duration estimate** — saving a script (app or MCP
  `set_script`) and the script editor show e.g. "Script ~400 words
  ≈ 2m46s at normal pace; target 1m30s" (~145 wpm; expression pauses add
  time). Information only: it never blocks, trims the script, or touches
  the audio.

- **Final script step** — edited the script inside ElevenLabs before
  generating? Script editor > "Paste final ElevenLabs text" (custom
  popup, paste field + Apply) takes the exact text actually used, strips
  expression tags to regenerate the clean script, and refreshes the
  duration estimate. Tag-only changes leave the words identical, so
  alignment is unaffected; word changes mark the storyboard for
  re-binding and ask for one re-sync. MCP: `set_script` version=final.
  Alignment now records match quality; below 75% of script words matched
  the status/MCP note warns the final spoken script may differ.

MCP server 1.6.0 (`targetSceneSeconds` on create/update_brand_props;
`get_project_state` reports script estimate, audio seconds and suggested
scenes). Auto-sync default OFF, audio removal, 4K/export quality and the
balanced sync cuts are unchanged.

## v2.4.0 — 4K presets for every ratio + export quality

Every ratio now has a 4K preset: 9:16 2160x3840, 16:9 3840x2160,
1:1 2160x2160, 4:5 2160x2700 (New Project picker, Inspector format
presets, MCP `aspectPreset` values `9:16_4k` / `16:9_4k` / `1:1_4k` /
`4:5_4k`). Export gained a quality tier — 720p / 1080p / 4K — in the
export sheet, the Inspector, and MCP (`exportQuality` on create/update,
`quality` on `render_video`); it scales every selected format
proportionally (4K = double the 1080p size) and is saved in the project
(old projects default to 1080p). Non-1080p files get a quality suffix
(`-16x9-4k.mp4`, `-9x16-720p.mp4`) so qualities never overwrite each
other. Picking a 4K preset defaults the export quality to 4K. Note: 4K
renders take roughly 4x the time and memory of 1080p. MCP server 1.5.0.

Also fixed: audio sync no longer makes the first scene huge. Pause-sync
used to take the first detected pauses greedily, so TTS voiceover with
no detectable silence until late (e.g. first pause at 40s of 60s) gave
scene 1 ~40s and squeezed the rest. Cuts now start from balanced ideal
positions and snap to the nearest pause/sentence start, with a sanity
cap of 2.5x the average scene length; sentence-sync gets the same guard
when sentence starts cluster late.

## v2.2.0 — Token economy (cheaper AI sessions)

One 102s video burned 13.4M tokens in 50 requests (mostly cache-read
history resends). Fixes: generated `AGENTS.md` now carries Token Economy
rules (batch edits, `/compact` between phases, analyse sample once into
`style.md`, never read node_modules/player.js/package-lock/outputs,
diff edits, capped logs); scaffolds get a `.gitignore`; generated README
no longer duplicates AGENTS.md. `alignment.json` is compact JSON plus a
sentences-only `alignment-summary.json`; MCP `get_alignment` returns
sentences by default (`level=words` + `sentenceIndex` for one sentence,
`level=full` for raw file) and `get_project_state` returns a summary
(`full=true` for whole JSON). Existing projects gain the rules +
.gitignore on next alignment. MCP server 1.4.0.

## v2.1.0 — Whisper word + sentence alignment inside the app

Add Audio now aligns the voice to the script automatically. The Whisper
small model (~460 MB) downloads itself once into the app's support folder
(progress bar + Cancel in the banner), then everything runs offline; the
whisper.cpp CLI is found in Homebrew or installed by the app itself via
Homebrew — nothing to install manually. If Whisper is unavailable, scenes
fall back to pause sync and the app says so.

Alignment keeps **both levels**: `alignment.json` in the project root
(copy in `audio/`) holds every sentence with exact start/end **and** the
word-by-word times inside it. The script text is the truth — Whisper
timings are force-aligned onto the script sentences, so a misheard word
still lands in the right sentence with the script's spelling. Scenes are
bound to sentences (cuts only on sentence boundaries, undoable); word
times drive inner animation. The generated project `AGENTS.md` orders the
code editor to read `alignment.json` first when told to create the video.
MCP: `align_audio`, `get_alignment`; `check_audio`/`wait_for_audio` align
automatically after sync.

## v2.0.1 — Responsive toolbar at small window sizes

The top toolbar no longer breaks when the window is small: fixed height,
project name and state pill stay on one line (tail-truncated, never
wrapped letter-by-letter), and as width shrinks the toolbar sheds labels
instead — secondary actions (New Video / Open Project / Open in
Antigravity / Refresh Preview) move into a More (ellipsis) menu,
Script/Add Audio become icon-only with tooltips, and in the narrowest
mode Save and the state pill are icon-only too. Export MP4 always keeps
its label. Window minimum is 1024x680; sidebar/inspector minimums are
smaller so the preview keeps room.

## v2.0.0 — Three script versions (ElevenLabs expression)

Every script now exists in **three versions** in `scripts/`:

1. `voiceover-script-with-timestamps.txt` — `[MM:SS - MM:SS]` planning guide.
2. `voiceover-script-clean.txt` — plain spoken text, no timestamps (editable,
   source of truth).
3. `voiceover-script-expression-elevenlabs.txt` — the same plain text with
   ElevenLabs expression audio tags in square brackets before the
   sentence/phrase they colour (`[excited]`, `[curious]`, `[serious]`,
   `[sighs]`, `[whispers]`, `[laughs]`, `[confident]`, `[warm]`, `[pause]`),
   **no timestamps**. Paste this one into ElevenLabs.

The Script view has a tab per version and a prominent **Copy for ElevenLabs**
button (also in the waiting-for-audio banner). Editing the plain script
regenerates the timestamped + expression versions — unless the expression
file was hand-edited, in which case it is preserved and the app says so.
MCP: `get_script`/`set_script` take `version`
(`plain`/`timestamped`/`expression`).

## v1.9.0 — Save, Add Audio, no Sync Audio button

- **Save**: toolbar Save button + Cmd+S (File menu), with a saved/unsaved
  dot and last-saved time next to the project name. Edits autosave the
  manifest immediately ("Autosaved HH:mm:ss"); Save also flushes an
  edited script.
- **Sync Audio button removed**: a manual sync click could scramble a
  hand-tuned timeline. Adding audio never retimes scenes; the one first
  sync still happens automatically while the project is waiting for
  audio, and Undo can revert it.
- **Add Audio**: toolbar/sidebar/inspector button (mp3/wav/m4a) or drag
  an audio file onto the sidebar audio section. The file is copied into
  the project `audio/` folder (and `codes/public/` for render), gets a
  waveform track, and each track has Replace and Remove buttons.

## Audio-First Flow (script → audio → video)
Audio is the master clock. Making the video first and fitting audio after is
what breaks sync, so the editor enforces this order:

1. **New project settings first** — script source (you provide it, or the app
   generates it with timestamps), SFX on/off, flexible duration, languages,
   brand, **export formats** (multi-format checkboxes: 16:9 1920x1080,
   9:16 1080x1920, 1:1 1080x1080, 4:5 1080x1350) and **brand end card
   on/off** (off = no logo/CTA outro, ends on the last content scene).
   **Duration is flexible, never exact seconds**: target ± plus/minus
   (e.g. 60s ±30/±40, custom tolerance), a custom min–max range, or
   "no fixed length — cover everything". All topics and animations must be
   covered; content is never cut to hit an exact second count, and the
   finished audio decides the final length. MCP:
   `durationMode` (`flexible`/`range`/`noFixed`),
   `durationToleranceSeconds`, `durationMinSeconds`, `durationMaxSeconds`.
   Choosing **"Generate script for me"** requires a **Topic** (what the script
   is about) and accepts optional angle/notes; the topic is saved in the
   project, shown in the header and script view, and written into the
   generated `AGENTS.md` so an AI agent generates the script on that topic.
   The generated `AGENTS.md` also mandates BOTH rules together: **style
   comes from the `sample/` video** (follow its style/motion/layout/pacing,
   do not drop it) **and assets come from `assets/`** — if files exist
   there, the AI must use those exact assets in the video, replacing the
   sample's logo/branding with the `assets/` logo/branding.
   This stage is script only; no video timing is final.
2. **Edit the script** in the app (Script button). The plain version is the
   source of truth; saving regenerates the timestamped and ElevenLabs
   expression versions in `scripts/` (three tabs in the Script view).
3. **Make audio anywhere** — paste the expression version into ElevenLabs
   (Copy for ElevenLabs button), or use the plain script — and drop it in the project
   `audio/` folder (`voiceover.mp3` / `.wav`). The app watches the folder,
   detects speech pauses, and retimes every scene from the real audio.
   SFX cues are placed over the voiceover when enabled: Whoosh at one-third
   volume on scene changes, Tick on counters, Sting on the end card.
   Pop / Pop Strong are never used.
4. **Build scenes, preview, render** — rendering stays locked until the
   project state is `audioSynced`. Editing the script after sync warns and
   returns the project to `waitingForAudio` for re-sync.

Project states: `scriptReady → waitingForAudio → audioSynced → rendering → done`.

**Multi-format export**: Export MP4 opens a format picker — tick any of
16:9 (1920x1080), 9:16 (1080x1920), 1:1 (1080x1080), 4:5 (1080x1350).
Formats render one after another into `outputs/` as `<name>-16x9.mp4`,
`<name>-9x16.mp4`, etc., with per-format progress. Composition
width/height props change per format, so scenes must be responsive;
generated `AGENTS.md` carries per-format text safe zones. Defaults are
chosen at project creation and editable in the Inspector.
**Brand end card** is a toggle (New Project, Inspector, export sheet,
MCP `brandEndCardEnabled`, default on): off means no brand/logo/CTA end
card — the video ends on the last content scene.

**Undo/redo**: toolbar buttons and Cmd+Z / Cmd+Shift+Z (Edit menu shows
the action name, e.g. "Undo Delete Scene"). Covers scene add/delete/
move/trim, element moves, inspector and brand/format/resolution
settings, audio track changes, audio sync, and script saves. Drag and
typing bursts collapse into one step; history holds 50 steps and is
session-only (reopening a project starts clean; external AI edits
reloaded from disk reset it). While typing in a text field, Cmd+Z is
the text field's own undo.

## Project folders: sample/ vs assets/ (both rules together)
- `sample/` — reference/sample video: **the style comes from here**. Follow
  its style, motion, layout and pacing closely — do not forget or drop the
  style. Its branding/logo is never shipped.
- `assets/` — **the assets come from here**: files to use in the video —
  your logo, images, clips. Where the sample shows another logo/branding,
  the `assets/` logo/branding replaces it. Example: sample is a kinetic
  promo with another company's logo and `assets/logo.svg` is yours — same
  kinetic style as the sample, with your logo in place of theirs.
  Drop `logo.svg`/`logo.png` there and it automatically replaces the sample
  video's logo (`composition.logoPath`, rendered exactly as given, never
  redrawn). Assets sync to `codes/public/assets/` on rebuild, so scenes load
  them with `staticFile("assets/<name>")`. The app sidebar lists assets,
  accepts drag-and-drop, and has Copy Path / Open Folder buttons.

## Features
- **Native macOS NLE Timeline & Live Canvas**: Multi-track timeline (`V1` scenes + `A1..An` audio layers), drag-and-drop canvas positioning, and area selection synced to code.
- **External Code & Scene Sync**: Automatically watches `codes/project.remotion.json`, `codes/src/projectData.json`, and `codes/src/*.{ts,tsx,json,css}`, re-bundling `public/player.js` with `esbuild` so the timeline preview matches rendered MP4s.
- **Multi-Language Auto-Script Generation**: Generates three voiceover script versions in `scripts/`:
  - `voiceover-script-with-timestamps.txt` (`[MM:SS - MM:SS]` aligned to target duration)
  - `voiceover-script-clean.txt` (plain spoken text, no timestamps)
  - `voiceover-script-expression-elevenlabs.txt` (plain text + ElevenLabs `[expression]` tags, no timestamps)
  - Supports major world languages including **Bangla (`বাংলা`)** with customizable percentage ratios.
- **Start From**: a template, OR **From my sample video (no template)** — give a new sample video and the AI analyses it (style, motion, layout, pacing) and builds scenes/code from scratch in that style, with your `assets/` logo/branding replacing the sample's. Sample file can be chosen at creation or dropped in `sample/` later.
- **Reusable Templates**: Save any completed project as a reusable template for future videos.
- **Built-in MCP Server (`remotion-editor-mcp`)**: Lets AI agents create projects, manage scenes, sync audio, rebuild previews, and render MP4s.

---

## Setup Guide

### Prerequisites
- macOS 14+ with Xcode Command Line Tools (`swift` 5.9+)
- Node.js 18+ & `npm`
- Google Chrome installed at `/Applications/Google Chrome.app/Contents/MacOS/Google Chrome` (used by Remotion for rendering)

### 1. Install Template Dependencies
```bash
cd Templates/BlankVideoTemplate
npm install
```

### 2. Build & Install `Remotion Studio.app`
```bash
swift build -c release
mkdir -p RemotionEditor.app/Contents/MacOS RemotionEditor.app/Contents/Resources
cp -f .build/release/RemotionEditorApp RemotionEditor.app/Contents/MacOS/RemotionEditorApp
cp -f .build/release/remotion-editor-mcp RemotionEditor.app/Contents/MacOS/remotion-editor-mcp
cp -R Templates RemotionEditor.app/Contents/Resources/Templates
codesign --force --deep --sign - RemotionEditor.app
rm -rf "/Applications/Remotion Studio.app"
cp -R RemotionEditor.app "/Applications/Remotion Studio.app"
codesign --force --deep --sign - "/Applications/Remotion Studio.app"
```
Then launch `/Applications/Remotion Studio.app`.

---

## MCP Guide (`remotion-editor-mcp`)

The Swift package builds the stdio MCP server binary at:
```
.build/release/remotion-editor-mcp
```

### 1. Project-Level `.mcp.json`
Every new project created by Remotion Studio automatically includes a `.mcp.json` file. To add it manually to any workspace:

```json
{
  "mcpServers": {
    "remotion-editor": {
      "command": "/absolute/path/to/remotion-editor/.build/release/remotion-editor-mcp",
      "args": []
    }
  }
}
```
*(Replace `/absolute/path/to` with where you cloned/built `remotion-editor`.
Projects created by the app get this filled in automatically with the resolved
binary path.)*

### Paths & environment overrides
No personal paths are hardcoded. Templates are resolved in this order:
`$REMOTION_EDITOR_TEMPLATES`, the app bundle's `Contents/Resources/Templates`,
next to / above the executable (repo checkout), `./Templates`, then
`~/Library/Application Support/RemotionStudio/Templates`.
New projects default to `~/Movies/RemotionStudio`
(override with `$REMOTION_EDITOR_PROJECTS`). The MCP binary path can be
forced with `$REMOTION_EDITOR_MCP`.

### Generated files (not in git)
`public/player.js` in each template/project is a generated esbuild bundle and
is gitignored. Regenerate it with the app's preview rebuild, the
`rebuild_preview` MCP tool, or:
```bash
cd Templates/BlankVideoTemplate
./node_modules/.bin/esbuild src/PlayerHost.tsx --bundle --outfile=public/player.js --platform=browser --jsx=automatic --minify
```
Sample voiceover audio is likewise not committed; add your own under
`public/`. Shared template files (`PlayerHost.tsx`, `types.ts`,
`DraggableElement.tsx`, `package-lock.json`) have canonical copies in
`Templates/shared/` — edit there and run
`scripts/sync-shared-template-files.sh`.

### Tests
```bash
swift test
```

### IPC security
The app's local bridge (127.0.0.1:43821) requires a per-install token stored
at `~/Library/Application Support/RemotionStudio/ipc-token` (mode 0600),
sent by the MCP client as the `X-Remotion-Token` header.

## License
MIT — see [LICENSE](LICENSE).

### 2. Available MCP Tools
- `create_project_from_template` — Scaffolds `codes/`, `outputs/`, `sample/` (style reference), `assets/` (logo/images to use), `scripts/`, `audio/`, `.mcp.json`, `AGENTS.md`, and `README.md`. Accepts `mode` (`template` default, or `fromSample` = no template, analyse `sample/` and build from scratch; optional `samplePath` copies the sample video in), `scriptSource` (`user`/`ai`), `topic` (**required when `scriptSource` is `ai`** — what the generated script is about), optional `scriptNotes` (angle/audience), `userScript`, and `sfxEnabled`.
- `open_project` — Opens an existing project root or `codes/` directory.
- `get_project_state` — Flow state, script source, SFX setting, `canRender`, audio folder, plus full project JSON.
- `set_script` / `get_script` — Save/read scripts by `version` (`plain`/`timestamped`/`expression`/`all`); plain edits regenerate timestamped + expression (hand-edited expression preserved); editing after sync requires re-sync.
- `list_assets` / `list_sample` — List assets to use (with `staticFile` paths + detected logo) / sample reference files.
- `check_audio` / `wait_for_audio` — Detect voiceover dropped in `audio/`, retime scenes to its pauses, place SFX, unlock rendering.
- `list_scene_types` — Lists built-in scene types.
- `add_scene` / `update_scene` / `delete_scene` — Manage timeline scenes.
- `update_brand_props` — Update brand name, URL, CTA, and theme colors.
- `import_audio` / `sync_scenes_to_audio` — Import audio tracks and align scene cuts to detected speech pauses.
- `get_selected_area` — Read the user's current canvas marquee selection and tagged elements.
- `rebuild_preview` — Sync `assets/` to `codes/public/assets/`, refresh logoPath, re-bundle `public/player.js` and refresh the live editor preview.
- `seek_preview` — Seek the editor playhead to a specific frame.
- `save_as_template` — Save the current project as a reusable template.
- `render_video` — Multi-format render to MP4: `formats` (any of `16:9`, `9:16`, `1:1`, `4:5`) renders each sequentially to `<base>-16x9.mp4` etc. with per-format width/height props; refused until state is `audioSynced`/`done`. `exportFormats` + `brandEndCardEnabled` also accepted on create/update.
