import Foundation

public enum ProjectStoreError: Error, LocalizedError {
    case directoryNotFound(String)
    case invalidManifest(String)
    case templateNotFound(String)
    case topicRequired(String)

    public var errorDescription: String? {
        switch self {
        case .directoryNotFound(let path): return "Project directory not found: \(path)"
        case .invalidManifest(let msg): return "Invalid project manifest: \(msg)"
        case .templateNotFound(let path): return "Template not found: \(path)"
        case .topicRequired(let msg): return msg
        }
    }
}

public final class ProjectStore {
    public static let manifestFilename = "project.remotion.json"
    public static let selectionFilename = "selection.remotion.json"
    public static var mcpBinaryPath: String { AppPaths.mcpBinaryPath }

    public init() {}

    /// Token-economy rules written into every generated project AGENTS.md
    /// (v2.2.0). Agent harnesses resend the whole history per request, so
    /// request count and context size are the credit cost.
    public static let tokenEconomySection = """
    ## Token Economy (MANDATORY — keep credit cost low)
    Every request resends the whole session history, so fewer, larger steps = far less credit.
    - **Batch edits**: plan the whole change, then edit many files/scenes in as few steps as possible. Never one tiny edit per request.
    - **Compact between phases**: after script, after sample analysis, and before render, run `/compact` (or start a fresh session) so old context leaves the history.
    - **Sample once**: analyse `sample/` ONE time, write the detailed `sample/style-profile.md` (see Sample Style Profile section), then compact — work from the profile, never re-read sample frames. If the profile already exists and the sample file name/size recorded in it still matches, REUSE it, do not re-analyse.
    - **Never read big generated files**: do NOT read/grep `codes/node_modules/`, `codes/public/player.js` (minified bundle), `codes/package-lock.json`, `outputs/`, or rendered media. They are in `.gitignore` for this reason.
    - **Alignment cheaply**: use `get_alignment` (sentences only by default) or `alignment-summary.json`; fetch word timings only for the scene you are animating (`get_alignment` level=words, sentenceIndex=N). Do not read the full `alignment.json` into context.
    - **Project state cheaply**: `get_project_state` summary is enough; only pass full=true when you truly need every scene prop.
    - **Edit with diffs**: never rewrite a whole scene file for a small change. Prefer shared components + params in projectData over new code per scene.
    - **Cap logs**: build/render output — read only the error tail (last ~40 lines), never dump full logs into context.
    """

    /// Marker for the v2.5.1 short-commands section (migration idempotency).
    public static let shortCommandsMarker = "## Short Commands (v2.5.1"

    /// The three short commands Md Real actually says (v2.5.1). Every rule
    /// lives here in the generated project AGENTS.md so he never pastes a
    /// long prompt. Written weak-model-proof: numbered steps, exact paths,
    /// examples, do/don't, checklists, if-missing rules.
    public static func shortCommandsSection(durationLabel: String, targetSceneSec: Double,
                                            captionsEnabled: Bool = true) -> String {
        let sceneSec = Int(targetSceneSec.rounded())
        let captionsLine = captionsEnabled
            ? "Captions are ON for this project (see Captions section): build the running bottom captions from alignment times."
            : "Captions are OFF for this project (see Captions section): add NO caption/subtitle overlays anywhere."
        return """
        ## Short Commands (v2.5.1 — the user gives SHORT commands; all rules live here)
        The user created this project in Remotion Studio and gave the topic + details at project opening (Script Topic / Angle / Notes + Project Information in this file, and `README.md`). He does NOT supply a script and will NOT paste long prompts. He says only three short commands, in order. Each command = the FULL job below. Do every numbered step. Never ask him to repeat these rules. Never guess a missing input — each command says what to do if something is missing.

        ### Command 1: "generate script"
        1. Read the topic + details saved in this project: this `AGENTS.md` (Script Topic, Angle / Notes, Project Information, Brand) and `README.md`. If the topic is empty everywhere, STOP and ask the user for the topic — do not invent one.
        2. If `sample/` contains a reference video, FIRST follow the Sample Style Profile section below (write or reuse `sample/style-profile.md`) so script pacing/text amount matches the sample style.
        3. Write `scripts/voiceover-script-clean.txt`: pure spoken text only. NO timestamps, NO labels like "Narrator:", NO stage directions, NO expression tags. Example line: `Most teams lose hours every week to manual follow-ups.`
        4. Write `scripts/voiceover-script-with-timestamps.txt`: the same text split into beats, each beat starting with `[MM:SS - MM:SS]`. Target duration: **\(durationLabel)** — approximate; covering the topic wins over exact seconds.
        5. Write `scripts/voiceover-script-expression-elevenlabs.txt`: the SAME words as the clean script, plus ElevenLabs tags in square brackets before the sentence/phrase they colour, e.g. `[excited] Most teams lose hours... [pause] Here is the fix.` NO timestamps in this file, ever. One or two tags per beat; do NOT tag every sentence. Do NOT change any spoken word versus the clean script.
        6. Draft `scripts/visual-script-storyboard.txt` (DRAFT only — the real one comes in Command 2): one `## Scene N — Sentences a-b` entry per approximate scene, whole clean-script sentences only (1-based), each with `- Sentences:`, `- Time: draft`, `- On screen:`, `- Big text:`, `- Animation:`, `- Asset:`, `- Transition:`, `- Voice:` lines. Example: `- On screen: Big counter ticking up from 0 to 12 hours` / `- Big text: 12 HOURS LOST`.
        7. Count the clean script words. Estimated spoken duration = words / 145 minutes (expression pauses add time). Report exactly like: `Script ready: 412 words, estimated audio about 2m51s (target \(durationLabel)). Take scripts/voiceover-script-expression-elevenlabs.txt to ElevenLabs, then drop the audio into audio/.`
        8. STOP. Do not build scenes. Do not render. Wait for the audio.
        DO: keep all four files word-consistent. DON'T: invent facts/numbers about the user's business; if a number is needed and not given, mark it clearly as a placeholder and tell the user. Common mistake: timestamps or tags in the clean script — that breaks alignment later.
        Checklist before saying done: [ ] topic read from project files [ ] 3 voice scripts + storyboard draft exist in `scripts/` [ ] clean script has no tags/timestamps [ ] expression words = clean words [ ] word count + duration estimate reported.

        ### Between commands (user's step, not yours)
        The user generates audio in ElevenLabs from the expression script (he may edit expressions or words there) and imports it into the app; Whisper alignment writes `alignment.json` + `alignment-summary.json`. If he edited WORDS in ElevenLabs, the final text must be pasted back (app: Script > Paste final ElevenLabs text; MCP `set_script` version=final) so the clean script matches the audio; tag-only edits change nothing.

        ### Command 2: "generate visual script" (only AFTER audio import + alignment)
        1. Check alignment exists: `alignment-summary.json` in the project root, or MCP `get_alignment`. If missing, run MCP `align_audio`. If that fails, STOP and tell the user alignment failed — never guess sentence times. STALE alignment (sentence count in alignment-summary.json differs from the clean script, e.g. script was rewritten after audio sync): run MCP `align_audio` to re-align; if MCP is unavailable, STOP and tell the user exactly: "Alignment is stale. In Remotion Studio press the orange Re-align Audio button (top banner, or Script editor), then say generate visual script again." Never build from stale times.
        2. Read clean script sentences with real start/end seconds from alignment. Read `sample/style-profile.md` if it exists and follow it.
        3. Rewrite/finalize `scripts/visual-script-storyboard.txt` FROM THE ACTUAL AUDIO. Scene count approximate: real audio seconds / ~\(sceneSec) (example: 180s audio = about 30 scenes; 90s = about 15). Add or merge scenes as visuals need; never force an exact count. Keep good draft visuals; replace weak ones.
        4. Every entry exactly in this shape:
           `## Scene 3 — Sentences 5-6`
           `- Sentences: 5-6` / `- Time: 24.10s-36.40s (12.3s)` / `- On screen: ...` / `- Big text: ...` / `- Animation: ...` / `- Asset: none` (or exact `assets/<file>`) / `- Transition: ...` / `- Voice: "the exact spoken sentences"`
        5. Rules: cuts only on sentence boundaries; never split a sentence across scenes; every clean-script sentence belongs to exactly one scene, in order, none skipped, none repeated; a scene over ~10s MUST get an added sub-visual so the screen never sits still; on-screen text amount follows the style profile if present.
        6. \(captionsLine)
        7. Report: audio duration, scene count chosen, any scene over 10s with its sub-visual. Then STOP and wait for Command 3.
        DO: use real alignment seconds in every `- Time:` line. DON'T: use draft timestamps from Command 1; don't stretch 15 planned scenes over 3 minutes of audio — add scenes. Common mistake: skipping the last sentences because audio ran long — cover ALL sentences.
        Checklist before saying done: [ ] alignment read [ ] every sentence covered exactly once [ ] scene count approx audio/\(sceneSec) [ ] real times in every entry [ ] >10s scenes have sub-visuals.

        ### Command 3: "make the video"
        1. Read the FINAL `scripts/visual-script-storyboard.txt` and alignment sentences (`get_alignment`, sentences only; word times only for the one scene you are animating: `get_alignment` level=words, sentenceIndex=N). If the storyboard is still DRAFT or alignment is missing, STOP: tell the user to run Command 2 first (or run `align_audio` if only alignment is missing). If alignment is STALE (its sentence count differs from the clean script), STOP: run `align_audio`, or tell the user to press the orange Re-align Audio button in Remotion Studio, then run Command 2 again. Never build final timing from guesses or stale times.
        2. Read `sample/style-profile.md` if present and follow it exactly (colours, type, layout, motion, pacing, caption style). Use exact files from `assets/` (logo there replaces any sample logo; never ship sample branding, never redraw a logo).
        3. Build scenes in `codes/src/scenes/` from the storyboard, one scene per entry, timing from alignment sentence boundaries. Layout must adapt to every export format in this file (use `useVideoConfig()`, percentages/flex, safe zones). \(captionsLine)
        4. Audio is the truth: NEVER cut, shorten, speed up or fade out the voiceover to hit a target. If audio is longer than planned, add scenes/sub-visuals.
        5. After any `codes/src/` change, re-bundle the preview (MCP `rebuild_preview`) so the app preview matches the render.
        6. Render only when project state is `audioSynced`/`done` (MCP `render_video`). If render fails, read only the last ~40 log lines, fix the named error, retry once; if it fails again, report the exact error — do not claim success.
        7. Report the exact output file path(s) in `outputs/` and their durations.
        DO: verify the output file exists and is not empty before saying done. DON'T: render before alignment; don't read `codes/node_modules/` or `codes/public/player.js`; don't copy scenes from other projects. Common mistakes: hard-coded pixel positions that clip in 9:16; captions outside the safe zone; sample logo left in the video.
        Checklist before saying done: [ ] storyboard FINAL + alignment used [ ] style profile followed (if present) [ ] captions match the Captions setting [ ] preview re-bundled [ ] render file exists in `outputs/` [ ] output path + duration reported.
        """
    }

    /// Marker for the sample style-profile section (migration idempotency).
    public static let styleProfileMarker = "## Sample Style Profile (v2.5.1"

    /// Detailed, reusable sample style capture (v2.5.1): analyse once,
    /// save `sample/style-profile.md`, reuse it (token saving).
    public static let sampleStyleProfileSection = """
    ## Sample Style Profile (v2.5.1 — analyse the sample ONCE, in detail, then reuse)
    If `sample/` contains a reference video, its style is the visual law for this project. The learned style MUST be saved as a detailed profile at `sample/style-profile.md` and followed for the script, visual script and scenes.
    1. FIRST check if `sample/style-profile.md` already exists. Its first lines record the sample file name + size it was made from. If they still match the file in `sample/`, REUSE the profile — do not re-analyse the sample (token saving). Re-analyse only if the sample file changed or the user asks.
    2. If no profile exists, analyse the sample frame-by-frame (extract frames at least every 1-2 seconds plus every cut; note timestamps) and WRITE `sample/style-profile.md` BEFORE writing scripts/scenes. Required contents, concrete values, no vague words like "modern" or "nice":
       - Source: sample file name, size, duration, resolution, fps.
       - Colours: background, primary, accent, text colours as exact hex where determinable (sample pixels; if unsure write the closest hex + "approx").
       - Typography: font family/look, weights, size scale relative to frame height (e.g. headline ~9% of height), casing, alignment, line spacing.
       - Layout/grid: margins/safe areas, where text sits, where visuals sit, logo position/size, caption position/style.
       - Background treatment: flat colour / gradient / image / pattern, any texture or shapes.
       - Text amount: typical words on screen per scene, big-text style, how much is read vs shown.
       - Animation/motion: entrance/exit style per element, duration in seconds, easing feel (snappy/smooth/bouncy), camera moves (zoom/pan/none), kinetic text behaviour.
       - Transitions: type between scenes, duration, when used.
       - Pacing/cut rhythm: average scene length in seconds, cuts per 10s, where pauses/emphasis land.
       - Captions: present or not, position, size, background pill or plain, word-highlight style.
       - Logo/end card: how logo appears, end-card layout and duration.
       - Reference moments: list of sample timestamps (e.g. `0:07`) showing each key style element.
       - DO / DON'T list: at least 5 concrete do's and 5 don'ts from what the sample actually does.
    3. Follow the profile in every later step. If profile and branding conflict, `assets/` branding wins: NEVER ship the sample's own logo/name/CTA; replace with the user's `assets/` logo and brand data.
    4. If `sample/` is empty, skip this section — do not invent a sample style. If the sample cannot be read/decoded, STOP and tell the user; do not guess the style.
    """

    /// Marker for the captions section (migration idempotency).
    public static let captionsMarker = "## Captions (v2.5.1"

    /// Running captions on/off (v2.5.1). Legacy projects default ON.
    public static func captionsSection(enabled: Bool) -> String {
        if enabled {
            return """
            ## Captions (v2.5.1): ON for this project
            Running captions/subtitles at the bottom of the video ARE required.
            1. Caption text and timing come ONLY from alignment (`get_alignment` sentence/word times + clean script words). NEVER invent caption timing or words; if alignment is missing, run `align_audio` first, and if that fails STOP and tell the user.
            2. Show the currently spoken words at the bottom, inside the safe zone for every export format (9:16: above the bottom 22%; 16:9: clear of the bottom 8%; 1:1 and 4:5: clear of the bottom 10%). Never cover the main visual or the logo.
            3. Style follows `sample/style-profile.md` if present (position, size, pill/background, word highlight). If no profile, use clean readable text: bold, high contrast, subtle dark pill behind the words, max 2 lines, about 5-7 words per line.
            4. Highlight or reveal words in time with the voice using word times for the scene being built; at minimum, swap the caption line exactly on sentence start/end.
            Checklist: [ ] captions visible in every scene with speech [ ] timing matches alignment [ ] inside safe zone in the narrowest format.
            """
        }
        return """
        ## Captions (v2.5.1): OFF for this project
        Running captions/subtitles are OFF. Do NOT add any caption/subtitle overlay, karaoke text, or bottom text bar anywhere in the video, even if the sample has captions. Big scene text from the storyboard is still allowed — only the running spoken-word captions are off. If the user later turns captions on in the app, this section will say ON; until then, no captions.
        """
    }


    /// Marker for the v2.5.2 Remotion skill section (migration idempotency).
    public static let remotionSkillMarker = "## Required Skills (v2.5.2"

    /// Required-skills section (v2.5.2). Before this, AGENTS.md only said
    /// "follow the official Remotion documentation" and NO skill file was
    /// actually in the project, so coding agents never loaded one. The
    /// official Remotion Agent Skills (remotion.dev/docs/agents/skills,
    /// github.com/remotion-dev/skills) are generated from the Remotion
    /// monorepo under the Remotion License, which restricts
    /// redistribution — so we do NOT vendor their text. Instead every
    /// project carries our own original best-practices skill at
    /// `.agents/skills/remotion-studio-best-practices/SKILL.md` (the
    /// standard location OpenCode/Codex/Antigravity read; Claude Code via
    /// the `.claude/skills` symlink), written by
    /// `ensureRemotionSkillFiles`, plus the official install command for
    /// users who want Remotion's full official set.
    public static let remotionSkillSection = """
    ## Required Skills (v2.5.2 — read the bundled skill ONCE before coding)
    Before writing or modifying ANY video code in this project, you MUST read `.agents/skills/remotion-studio-best-practices/SKILL.md` in this project root, exactly once at the start of the coding session (token economy: do not re-read it per scene; compact after reading if your tool supports it). It is this app's own Remotion best-practices skill (compositions, Sequence timing, interpolate/spring, staticFile assets, fonts, audio, captions, rendering, common breakages) and it works offline. If your agent auto-loads skills from `.agents/skills/` (OpenCode, Codex, Antigravity) or `.claude/skills/` (Claude Code), it may already be loaded — then do not read it again.
    - The OFFICIAL Remotion Agent Skills live at https://www.remotion.dev/docs/agents/skills (source: github.com/remotion-dev/skills). They are NOT bundled here (Remotion License restricts redistribution). If the user asks for the official skills, install them with `npx skills add remotion-dev/skills` in this project root (or `npx remotion skills add` inside `codes/`), which writes to `.agents/skills/` — never copy their text into this project by hand.
    - If the bundled SKILL.md is missing, STOP and tell the user to reopen the project in Remotion Studio (the app backfills it), or install the official skills with the command above. Do not code from memory of generic React — Remotion breaks in specific ways (CSS animations, wall-clock timers, non-deterministic renders).
    """

    /// Our own original Remotion best-practices skill (v2.5.2), written
    /// into every project. Facts follow the official Remotion docs
    /// (remotion.dev); wording is ours — no vendored upstream text.
    public static let remotionSkillFileContents = """
    ---
    name: remotion-studio-best-practices
    description: Best practices for writing Remotion video code in a Remotion Studio project — compositions, Sequence timing, interpolate/spring animation, staticFile assets, fonts, audio, captions, responsive formats and rendering. Read once before writing or modifying scene code.
    ---

    # Remotion Best Practices (Remotion Studio)

    Original guidance bundled by Remotion Studio, based on the official
    Remotion documentation (https://www.remotion.dev/docs). The official
    Remotion Agent Skills are at https://www.remotion.dev/docs/agents/skills
    (install: `npx skills add remotion-dev/skills`); they are not copied
    here because the Remotion License restricts redistribution.

    ## The one rule everything follows
    A Remotion video is a pure function of the frame number. Same frame in,
    same pixels out, every render, on every machine.
    - Get time ONLY from `useCurrentFrame()` and `useVideoConfig()` (`fps`,
      `width`, `height`, `durationInFrames`). Seconds = frame / fps.
    - NEVER use CSS animations/transitions, `setTimeout`, `Date.now()`,
      `Math.random()` without a seeded `random(seed)` from `remotion`, or
      requestAnimationFrame. They desync from the render clock.
    - No side effects during render. Fetch/load with `delayRender()` /
      `continueRender()` so the frame waits for the asset.

    ## Compositions and timing
    - A composition is registered with `<Composition id width height fps
      durationInFrames component>`; `calculateMetadata` can derive
      duration/size from props. In Remotion Studio projects the manifest
      (`codes/project.remotion.json`) is the truth for size/fps/scenes.
    - Sequence scenes with `<Sequence from={startFrame}
      durationInFrames={n}>`; inside a Sequence, `useCurrentFrame()` is
      relative to the sequence start. Use `<Series>` for back-to-back
      scenes. `premountFor` pre-renders a sequence before it appears.
    - Scene cuts in this app sit on sentence boundaries from the voice
      alignment — never invent scene times; read `alignment-summary.json`
      / MCP `get_alignment` (see AGENTS.md).

    ## Animation
    - `interpolate(frame, [inStart, inEnd], [outStart, outEnd], {easing,
      extrapolateLeft: 'clamp', extrapolateRight: 'clamp'})` for linear
      moves/fades/scales. Always clamp unless you truly want overshoot.
    - `spring({frame, fps, config: {damping, stiffness, mass}})` for
      natural entrances; delay with `frame - delayFrames` or `delay`.
    - Drive transforms from these values (`transform: translateY(...)`,
      `opacity`, `scale`). Kinetic text: reveal words by alignment word
      times, not by guessing reading speed.
    - Keep motion smooth at the project fps; avoid animating layout
      properties that force reflow every frame when a transform does it.

    ## Layout and formats
    - Layout MUST adapt to every export format (16:9, 9:16, 1:1, 4:5):
      use `useVideoConfig()` width/height, percentages/flex, and scale
      type from the smaller dimension. Never hard-code pixel positions
      for one size.
    - Respect safe zones (AGENTS.md lists them per format): captions and
      logos clear of platform UI, especially 9:16 bottom/top.
    - `<AbsoluteFill>` for full-frame layers; stack layers in DOM order.

    ## Assets, fonts, media
    - Files in `codes/public/` are referenced with
      `staticFile('assets/<name>')` — never relative filesystem paths,
      never import from `public/`. User assets live in `assets/` and sync
      to `codes/public/assets/`; use the exact logo file, never redraw it.
    - Images: `<Img src={staticFile(...)} />` (waits for load). Video:
      `<OffthreadVideo>` for rendered output. Audio: `<Audio>` with
      `volume` (0-1) and `startFrom`/`endAt` in frames.
    - Fonts: load before first frame — `@remotion/google-fonts` `loadFont()`
      or `FontFace` + `delayRender()`. A font swapping mid-render is a
      visible bug. Bengali text needs a Bengali-capable font (this app's
      projects use Hind Siliguri).

    ## Audio and captions
    - The voiceover is the master clock: never cut, shorten, speed up or
      fade it to hit a duration target. Add scenes/sub-visuals instead.
    - Captions come ONLY from alignment sentence/word times — never
      invent caption text or timing. Follow the project's Captions
      on/off setting in AGENTS.md exactly.
    - SFX sit under the voice (Whoosh at one-third volume on cuts in this
      app); never let effects mask speech.

    ## Rendering and preview
    - Render with the local CLI (`npx remotion render <composition-id>
      out.mp4 --codec h264`) or this app's `render_video` MCP tool; only
      after audio is synced. Verify the output file exists and is not
      empty before claiming success; on failure read only the log tail.
    - After ANY `codes/src/` change, re-bundle the preview
      (`rebuild_preview` MCP tool) so the app preview matches the render.
    - Determinism check before render: no unseeded randomness, no
      wall-clock reads, no network fetches without delayRender.

    ## Common breakages (weak-model checklist)
    - CSS `animation:`/`transition:` in a scene -> replace with
      interpolate/spring from useCurrentFrame.
    - `setTimeout` to advance scenes -> Sequence from/durationInFrames.
    - Hard-coded 1920x1080 positions -> useVideoConfig + percentages.
    - `<img src="public/...">` -> `<Img src={staticFile('...')} />`.
    - Text clipped in 9:16 -> safe zones + scale from smaller dimension.
    - Captions guessed from script order -> alignment times only.
    - Reading node_modules/player.js/package-lock -> never; token waste.
    """

    /// Writes the bundled skill into a project (v2.5.2): real file at
    /// `.agents/skills/remotion-studio-best-practices/SKILL.md`, plus a
    /// `.claude/skills` symlink to `.agents/skills` for Claude Code
    /// (same layout `npx remotion skills add` produces). Never
    /// overwrites an existing file/symlink — user edits win.
    public func ensureRemotionSkillFiles(rootURL: URL) {
        let fm = FileManager.default
        let skillDir = rootURL.appendingPathComponent(
            ".agents/skills/remotion-studio-best-practices")
        let skillURL = skillDir.appendingPathComponent("SKILL.md")
        if !fm.fileExists(atPath: skillURL.path) {
            try? fm.createDirectory(at: skillDir, withIntermediateDirectories: true)
            try? Self.remotionSkillFileContents.write(
                to: skillURL, atomically: true, encoding: .utf8)
        }
        let claudeSkills = rootURL.appendingPathComponent(".claude/skills")
        if !fm.fileExists(atPath: claudeSkills.path),
           (try? fm.destinationOfSymbolicLink(atPath: claudeSkills.path)) == nil {
            try? fm.createDirectory(
                at: rootURL.appendingPathComponent(".claude"),
                withIntermediateDirectories: true)
            try? fm.createSymbolicLink(
                atPath: claudeSkills.path,
                withDestinationPath: "../.agents/skills")
        }
    }

    /// .gitignore written into every scaffolded project root (v2.2.0).
    public static let projectGitignore = """
    # Generated / huge — never read these into an AI session
    codes/node_modules/
    codes/.remotion/
    codes/public/player.js
    codes/package-lock.json
    outputs/
    *.mp4
    .DS_Store
    """

    /// Resolves either a project root folder (containing `codes/`) or a direct Remotion code folder.
    public func resolveDirectories(from url: URL) -> (rootURL: URL, codesURL: URL, outputsURL: URL, sampleURL: URL, assetsURL: URL) {
        let fm = FileManager.default
        let codesChild = url.appendingPathComponent("codes")
        if fm.fileExists(atPath: codesChild.path) {
            return (
                rootURL: url,
                codesURL: codesChild,
                outputsURL: url.appendingPathComponent("outputs"),
                sampleURL: url.appendingPathComponent("sample"),
                assetsURL: url.appendingPathComponent("assets")
            )
        }
        // If user opened `<ProjectRoot>/codes`, infer parent as root if `outputs` or `sample` exists
        if url.lastPathComponent == "codes" {
            let parent = url.deletingLastPathComponent()
            return (
                rootURL: parent,
                codesURL: url,
                outputsURL: parent.appendingPathComponent("outputs"),
                sampleURL: parent.appendingPathComponent("sample"),
                assetsURL: parent.appendingPathComponent("assets")
            )
        }
        return (
            rootURL: url,
            codesURL: url,
            outputsURL: url.appendingPathComponent("outputs"),
            sampleURL: url.appendingPathComponent("sample"),
            assetsURL: url.appendingPathComponent("assets")
        )
    }

    public func saveSelection(_ selection: CanvasAreaSelection?, to directoryURL: URL) throws {
        let selURL = directoryURL.appendingPathComponent(Self.selectionFilename)
        if let selection {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(selection)
            try data.write(to: selURL, options: .atomic)
        } else if FileManager.default.fileExists(atPath: selURL.path) {
            try FileManager.default.removeItem(at: selURL)
        }
    }

    public func loadSelection(from directoryURL: URL) -> CanvasAreaSelection? {
        let selURL = directoryURL.appendingPathComponent(Self.selectionFilename)
        guard let data = try? Data(contentsOf: selURL) else { return nil }
        return try? JSONDecoder().decode(CanvasAreaSelection.self, from: data)
    }

    public func load(from directoryURL: URL) throws -> RemotionProject {
        let targetDir = resolveDirectories(from: directoryURL).codesURL
        let manifestURL = targetDir.appendingPathComponent(Self.manifestFilename)
        let projectDataURL = targetDir.appendingPathComponent("src/projectData.json")
        let fm = FileManager.default

        guard fm.fileExists(atPath: manifestURL.path) else {
            if fm.fileExists(atPath: projectDataURL.path),
               let data = try? Data(contentsOf: projectDataURL),
               let decoded = try? JSONDecoder().decode(RemotionProject.self, from: data) {
                try? save(decoded, to: targetDir)
                return decoded
            }
            // If directory has package.json (existing Remotion project) but no manifest, create default
            let pkgURL = targetDir.appendingPathComponent("package.json")
            if fm.fileExists(atPath: pkgURL.path) {
                let project = RemotionProject(projectName: targetDir.lastPathComponent)
                try save(project, to: targetDir)
                return project
            }
            throw ProjectStoreError.directoryNotFound(manifestURL.path)
        }

        // If external tooling updated src/projectData.json significantly after project.remotion.json, honor it
        if fm.fileExists(atPath: projectDataURL.path),
           let mDate = (try? fm.attributesOfItem(atPath: manifestURL.path)[.modificationDate]) as? Date,
           let pDate = (try? fm.attributesOfItem(atPath: projectDataURL.path)[.modificationDate]) as? Date,
           pDate > mDate.addingTimeInterval(1.0),
           let pData = try? Data(contentsOf: projectDataURL),
           let decoded = try? JSONDecoder().decode(RemotionProject.self, from: pData) {
            return decoded
        }

        let data = try Data(contentsOf: manifestURL)
        let decoder = JSONDecoder()
        var project = try decoder.decode(RemotionProject.self, from: data)
        // Legacy projects (pre audio-first flow) with a voiceover track are
        // treated as already synced so rendering is not locked forever.
        if project.composition.flowState == nil,
           project.audioTracks.contains(where: { $0.kind == .voiceover && $0.durationFrames > 0 }) {
            project.composition.flowState = .audioSynced
        }
        return project
    }

    public func save(_ project: RemotionProject, to directoryURL: URL) throws {
        let targetDir = resolveDirectories(from: directoryURL).codesURL
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(project)
        let manifestURL = targetDir.appendingPathComponent(Self.manifestFilename)
        try data.write(to: manifestURL, options: .atomic)

        // Also sync to src/projectData.json if src/ exists so Remotion bundle/CLI reads it directly
        let srcDir = targetDir.appendingPathComponent("src")
        if FileManager.default.fileExists(atPath: srcDir.path) {
            let projectDataURL = srcDir.appendingPathComponent("projectData.json")
            try data.write(to: projectDataURL, options: .atomic)
        }
    }

    public func createFromTemplate(templateURL: URL, destinationURL: URL, projectName: String) throws -> RemotionProject {
        let fm = FileManager.default
        guard fm.fileExists(atPath: templateURL.path) else {
            throw ProjectStoreError.templateNotFound(templateURL.path)
        }
        if !fm.fileExists(atPath: destinationURL.path) {
            try fm.createDirectory(at: destinationURL, withIntermediateDirectories: true)
        }

        let items = try fm.contentsOfDirectory(at: templateURL, includingPropertiesForKeys: nil)
        for item in items {
            let name = item.lastPathComponent
            if name == "node_modules" || name == ".remotion" { continue }
            let destItem = destinationURL.appendingPathComponent(name)
            if fm.fileExists(atPath: destItem.path) {
                try fm.removeItem(at: destItem)
            }
            try fm.copyItem(at: item, to: destItem)
        }

        var project = RemotionProject(projectName: projectName)
        let existingManifest = destinationURL.appendingPathComponent(Self.manifestFilename)
        if fm.fileExists(atPath: existingManifest.path) {
            project = try load(from: destinationURL)
            project.projectName = projectName
        }
        try save(project, to: destinationURL)
        return project
    }

    /// Creates a full structured video workspace:
    /// `<root>/<projectName>/` with `codes/`, `outputs/`, `sample/`, `.mcp.json`, and `README.md`.
    public func listTemplates(templatesRoot: URL) -> [CustomTemplateInfo] {
        let fm = FileManager.default
        var list: [CustomTemplateInfo] = [
            CustomTemplateInfo(
                name: "Blank Project (Empty Timeline)",
                path: templatesRoot.appendingPathComponent("BlankVideoTemplate").path,
                isBlankStarter: true
            )
        ]

        guard let entries = try? fm.contentsOfDirectory(at: templatesRoot, includingPropertiesForKeys: nil) else {
            return list
        }
        for url in entries.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
            let name = url.lastPathComponent
            if name.hasPrefix(".") || name == "BlankVideoTemplate" { continue }
            var isDir: ObjCBool = false
            if fm.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue {
                let pkg = url.appendingPathComponent("package.json")
                let manifest = url.appendingPathComponent(Self.manifestFilename)
                if fm.fileExists(atPath: pkg.path) || fm.fileExists(atPath: manifest.path) {
                    list.append(CustomTemplateInfo(name: name, path: url.path, isBlankStarter: false))
                }
            }
        }
        return list
    }

    public func saveAsTemplate(from codesURL: URL, templatesRoot: URL, templateName: String) throws -> URL {
        let fm = FileManager.default
        let cleanName = templateName
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "/", with: "-")
        let finalName = cleanName.isEmpty ? "CustomTemplate" : cleanName
        let destURL = templatesRoot.appendingPathComponent(finalName)

        try? fm.removeItem(at: destURL)
        try fm.createDirectory(at: destURL, withIntermediateDirectories: true)

        let blankNodeModules = templatesRoot.appendingPathComponent("BlankVideoTemplate/node_modules")
        let items = try fm.contentsOfDirectory(at: codesURL, includingPropertiesForKeys: nil)
        for item in items {
            let name = item.lastPathComponent
            if name == ".remotion" || name == "selection.remotion.json" { continue }
            let destItem = destURL.appendingPathComponent(name)
            try? fm.removeItem(at: destItem)
            if name == "node_modules" {
                let target = fm.fileExists(atPath: blankNodeModules.path) ? blankNodeModules : item
                try fm.createSymbolicLink(at: destItem, withDestinationURL: target)
            } else {
                try fm.copyItem(at: item, to: destItem)
            }
        }
        return destURL
    }

    public func createStructuredProject(
        templateURL: URL,
        blankTemplateURL: URL? = nil,
        customTemplateURL: URL? = nil,
        rootURL: URL,
        projectName: String,
        templateKind: ProjectTemplateKind = .blank,
        width: Int,
        height: Int,
        fps: Int,
        targetDurationSeconds: Int = 45,
        brandName: String,
        websiteUrl: String,
        ctaText: String,
        ratioLabel: String,
        autoWriteScript: Bool = false,
        scriptTopic: String = "",
        scriptNotes: String = "",
        languages: [LanguageAllocation] = [LanguageAllocation(code: "en", name: "English", nativeName: "English", ratioPercent: 100)],
        scriptSource: ScriptSource? = nil,
        sfxEnabled: Bool = true,
        userScript: String = "",
        templateMode: TemplateMode = .template,
        sampleFileURL: URL? = nil,
        duration: DurationSpec? = nil,
        exportFormats: [ExportFormat] = [],
        brandEndCardEnabled: Bool = true,
        exportQuality: ExportQuality = .p1080,
        targetSceneSeconds: Double = SceneCountSuggestion.defaultTargetSceneSec,
        captionsEnabled: Bool = true
    ) throws -> RemotionProject {
        let resolvedSourceForValidation = scriptSource ?? (autoWriteScript ? .aiGenerated : .userProvided)
        if let topicError = CompositionSettings.topicValidationError(source: resolvedSourceForValidation, topic: scriptTopic) {
            throw ProjectStoreError.topicRequired(topicError)
        }
        let fm = FileManager.default
        let fromSample = templateMode == .fromSample
        // Sample mode: no template scenes/code — only the minimal blank
        // player host so preview/render plumbing exists; AI builds scenes
        // from scratch after analysing sample/.
        let sourceTemplate = fromSample ? (blankTemplateURL ?? templateURL)
            : (customTemplateURL ?? (templateKind == .blank ? (blankTemplateURL ?? templateURL) : templateURL))
        guard fm.fileExists(atPath: sourceTemplate.path) else {
            throw ProjectStoreError.templateNotFound(sourceTemplate.path)
        }

        let codesURL = rootURL.appendingPathComponent("codes")
        let outputsURL = rootURL.appendingPathComponent("outputs")
        let sampleURL = rootURL.appendingPathComponent("sample")
        let scriptsURL = rootURL.appendingPathComponent("scripts")
        let audioURL = rootURL.appendingPathComponent("audio")
        let assetsURL = rootURL.appendingPathComponent("assets")

        for dir in [rootURL, codesURL, outputsURL, sampleURL, assetsURL, scriptsURL, audioURL] {
            if !fm.fileExists(atPath: dir.path) {
                try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            }
        }

        let items = try fm.contentsOfDirectory(at: sourceTemplate, includingPropertiesForKeys: nil)
        for item in items {
            let name = item.lastPathComponent
            if name == ".remotion" || name == "selection.remotion.json" { continue }
            let destItem = codesURL.appendingPathComponent(name)
            try? fm.removeItem(at: destItem)
            if name == "node_modules" {
                let realDest = (try? fm.destinationOfSymbolicLink(atPath: item.path)).map { URL(fileURLWithPath: $0) } ?? item
                try fm.createSymbolicLink(at: destItem, withDestinationURL: realDest)
            } else {
                try fm.copyItem(at: item, to: destItem)
            }
        }

        // For clean blank projects, remove any sample voiceover from public/
        if fromSample || (templateKind == .blank && customTemplateURL == nil) {
            let sampleVoice = codesURL.appendingPathComponent("public/voiceover.wav")
            try? fm.removeItem(at: sampleVoice)
        }

        // Templates without their own node_modules (e.g. SaasPromo) share the
        // blank template's, so render never falls back to an npx download.
        let codesNodeModules = codesURL.appendingPathComponent("node_modules")
        if !fm.fileExists(atPath: codesNodeModules.path),
           let blankTemplateURL,
           fm.fileExists(atPath: blankTemplateURL.appendingPathComponent("node_modules").path) {
            try? fm.createSymbolicLink(
                at: codesNodeModules,
                withDestinationURL: blankTemplateURL.appendingPathComponent("node_modules"))
        }

        var project: RemotionProject
        if !fromSample && (templateKind == .seoPromo || customTemplateURL != nil) {
            let existingManifest = codesURL.appendingPathComponent(Self.manifestFilename)
            if fm.fileExists(atPath: existingManifest.path) {
                project = try load(from: codesURL)
            } else {
                project = RemotionProject(projectName: projectName)
            }
        } else {
            project = RemotionProject(
                projectName: projectName,
                composition: CompositionSettings(id: "MainVideo", targetDurationSeconds: targetDurationSeconds),
                scenes: RemotionProject.blankStarterScenes(projectName: projectName),
                audioTracks: []
            )
        }

        let activeLangs = languages.isEmpty
            ? [LanguageAllocation(code: "en", name: "English", nativeName: "English", ratioPercent: 100)]
            : languages

        project.projectName = projectName
        project.composition.width = width
        project.composition.height = height
        project.composition.fps = fps
        let effectiveDuration = duration ?? DurationSpec(mode: .flexible, targetSeconds: targetDurationSeconds, toleranceSeconds: 30)
        project.composition.duration = effectiveDuration
        project.composition.targetDurationSeconds = effectiveDuration.planningSeconds
        let resolvedScriptSource = scriptSource ?? (autoWriteScript ? .aiGenerated : .userProvided)
        project.composition.autoWriteScript = resolvedScriptSource == .aiGenerated
        project.composition.scriptTopic = scriptTopic.trimmingCharacters(in: .whitespacesAndNewlines)
        project.composition.scriptNotes = scriptNotes.trimmingCharacters(in: .whitespacesAndNewlines)
        project.composition.languages = activeLangs
        project.composition.scriptSource = resolvedScriptSource
        project.composition.sfxEnabled = sfxEnabled
        project.composition.exportFormats = exportFormats.isEmpty
            ? [ExportFormat.matching(width: width, height: height) ?? .vertical9x16]
            : ExportFormat.normalized(exportFormats)
        project.composition.brandEndCardEnabled = brandEndCardEnabled
        project.composition.exportQuality = exportQuality
        project.composition.targetSceneSeconds = targetSceneSeconds
        project.composition.captionsEnabled = captionsEnabled
        // Script stage only: no video timing is final until real audio arrives.
        let hasScript = resolvedScriptSource == .aiGenerated
            || !userScript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        project.composition.flowState = hasScript ? .waitingForAudio : .scriptReady
        project.composition.templateMode = templateMode
        project.composition.templateName = fromSample ? nil : sourceTemplate.lastPathComponent
        if fromSample { project.scenes = [] }
        if let sampleFileURL, fm.fileExists(atPath: sampleFileURL.path) {
            let dest = sampleURL.appendingPathComponent(sampleFileURL.lastPathComponent)
            if sampleFileURL.standardizedFileURL != dest.standardizedFileURL {
                try? fm.removeItem(at: dest)
                try fm.copyItem(at: sampleFileURL, to: dest)
            }
        }
        if !brandName.isEmpty { project.composition.brandName = brandName }
        if !websiteUrl.isEmpty { project.composition.websiteUrl = websiteUrl }
        if !ctaText.isEmpty { project.composition.ctaText = ctaText }
        _ = ProjectAssets.applyLogo(rootURL: rootURL, project: &project)
        ProjectAssets.syncAssetsToPublic(rootURL: rootURL, codesURL: codesURL)
        try save(project, to: codesURL)

        // Four script files: timestamped, plain, the ElevenLabs
        // expression version ([tags], no timestamps), and the visual
        // script / storyboard (draft until audio binds it, v2.5.0).
        let visualScriptPath = scriptsURL.appendingPathComponent(Storyboard.fileName)
        var cleanForStoryboard = ""
        let timedScriptPath = scriptsURL.appendingPathComponent("voiceover-script-with-timestamps.txt")
        let cleanScriptPath = scriptsURL.appendingPathComponent("voiceover-script-clean.txt")
        let expressionScriptPath = scriptsURL.appendingPathComponent("voiceover-script-expression-elevenlabs.txt")
        if resolvedScriptSource == .aiGenerated {
            let generated = ScriptGenerator().generate(
                projectName: projectName,
                brandName: project.composition.brandName,
                websiteUrl: project.composition.websiteUrl,
                ctaText: project.composition.ctaText,
                topic: scriptTopic,
                notes: scriptNotes,
                targetDurationSeconds: effectiveDuration.planningSeconds,
                duration: effectiveDuration,
                languages: activeLangs
            )
            try generated.withTimestamps.write(to: timedScriptPath, atomically: true, encoding: .utf8)
            try generated.cleanWithoutTimestamps.write(to: cleanScriptPath, atomically: true, encoding: .utf8)
            try generated.expressionForElevenLabs.write(to: expressionScriptPath, atomically: true, encoding: .utf8)
            cleanForStoryboard = generated.cleanWithoutTimestamps
        } else {
            let clean = userScript.trimmingCharacters(in: .whitespacesAndNewlines)
            let beats = ScriptBeats.beats(fromCleanScript: clean)
            try (clean.isEmpty ? "" : clean + "\n").write(to: cleanScriptPath, atomically: true, encoding: .utf8)
            try ScriptBeats.timedScript(projectName: projectName, beats: beats, targetDurationSeconds: effectiveDuration.planningSeconds, duration: effectiveDuration)
                .write(to: timedScriptPath, atomically: true, encoding: .utf8)
            try ScriptExpression.expressionScript(fromCleanScript: clean)
                .write(to: expressionScriptPath, atomically: true, encoding: .utf8)
            cleanForStoryboard = clean
        }
        try Storyboard.draft(projectName: projectName, cleanScript: cleanForStoryboard,
                             targetSceneSec: project.composition.effectiveTargetSceneSeconds)
            .write(to: visualScriptPath, atomically: true, encoding: .utf8)

        let langSummary = activeLangs.map { "\($0.displayLabel): \($0.ratioPercent)%" }.joined(separator: ", ")

        // Write .mcp.json at workspace root so Antigravity IDE immediately recognizes Remotion Editor MCP
        let mcpConfig = """
        {
          "mcpServers": {
            "remotion-editor": {
              "command": "\(Self.mcpBinaryPath)",
              "args": []
            }
          }
        }
        """
        try mcpConfig.write(to: rootURL.appendingPathComponent(".mcp.json"), atomically: true, encoding: .utf8)
        try Self.projectGitignore.write(to: rootURL.appendingPathComponent(".gitignore"), atomically: true, encoding: .utf8)
        ensureRemotionSkillFiles(rootURL: rootURL)

        // Write README.md documenting project settings
        let readme = """
        # \(projectName)

        - **Aspect Ratio**: \(ratioLabel)
        - **Resolution**: \(width)×\(height)
        - **Frame Rate**: \(fps) fps
        - **Video Length**: \(effectiveDuration.displayLabel) — cover all topics/animations, never cut content for exact seconds; audio decides final length
        - **Languages**: \(langSummary)
        - **Script Source**: \(resolvedScriptSource.displayName) (editable in the app / `scripts/`)
        \(scriptTopic.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "" : "- **Topic**: \(scriptTopic.trimmingCharacters(in: .whitespacesAndNewlines))\n")\(scriptNotes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "" : "- **Angle / Notes**: \(scriptNotes.trimmingCharacters(in: .whitespacesAndNewlines))\n")
        - **SFX**: \(sfxEnabled ? "On (Whoosh one-third volume, Tick, Sting — never Pop)" : "Off")
        - **Export Formats**: \(project.composition.effectiveExportFormats.map { "\($0.rawValue) (\($0.width(quality: project.composition.effectiveExportQuality))x\($0.height(quality: project.composition.effectiveExportQuality)))" }.joined(separator: ", ")) at \(project.composition.effectiveExportQuality.displayName) — one project, multi-format export, outputs named `<name>-16x9.mp4` (non-1080p adds a quality suffix, e.g. `<name>-16x9-4k.mp4`).
        - **Captions**: \(captionsEnabled ? "On — running bottom captions from alignment times" : "Off — no caption overlays")
        - **Brand End Card**: \(brandEndCardEnabled ? "On — brand/logo/CTA end card at the end" : "Off — NO brand end card, no logo/CTA outro")
        - **Start Mode**: \(fromSample ? "From my sample video (no template) — AI analyses `sample/` and builds scenes from scratch in that style" : "Template: \(sourceTemplate.lastPathComponent)")
        - **State**: \(project.composition.effectiveFlowState.displayName) — audio is the master clock
        - **Scripts**: `scripts/` holds FOUR files — timestamped, plain (clean), ElevenLabs expression, and `visual-script-storyboard.txt` (draft before audio; bound to real sentence times after sync). Audio is the truth: never cut/shorten it; scene count is approximate, derived from the real audio (~\(Int(project.composition.effectiveTargetSceneSeconds.rounded()))s/scene).
        - **Brand**: \(project.composition.brandName) (\(project.composition.websiteUrl))

        Short commands (full rules in `AGENTS.md`): **generate script** -> import ElevenLabs audio -> **generate visual script** -> **make the video**. Agent workflow, folder rules and token-economy rules live in `AGENTS.md` (single source — not duplicated here).
        """
        try readme.write(to: rootURL.appendingPathComponent("README.md"), atomically: true, encoding: .utf8)

        // Write AGENTS.md so Antigravity IDE automatically follows project specs, language mix, scripts, sample isolation, and MCP workflow
        let sampleModeSection = fromSample ? """
        ## NO TEMPLATE — Build From the Sample Video (MANDATORY, DO THIS FIRST)
        This project was created in **fromSample** mode: there is deliberately NO template and no pre-made scenes. Do NOT fall back to any built-in template scenes.
        1. **FIRST capture the sample style in detail**: follow the Sample Style Profile section above — analyse `sample/` (`\(sampleURL.path)`, `list_sample` MCP tool) frame-by-frame and write `sample/style-profile.md` (exact colours, type scale, layout, motion/timing, transitions, pacing, captions, logo/end-card, do/don't, reference timestamps), or reuse the existing profile if the sample is unchanged.
        2. Then **build the scenes and code from scratch** in `codes/src/scenes/` in that analysed style, matched to the script beats and the flexible duration below.
        3. If `sample/` is still empty, ask the user to drop their sample video there before building scenes — do not invent a style from a template.
        4. Assets still come from `assets/` (below): your logo/branding replaces the sample's. Script -> audio -> sync order and the render gate are unchanged.

        """ : ""
        let agentsMd = """
        # AGENTS.md — \(projectName)

        \(Self.remotionSkillSection)

        \(Self.shortCommandsSection(durationLabel: effectiveDuration.displayLabel, targetSceneSec: project.composition.effectiveTargetSceneSeconds, captionsEnabled: captionsEnabled))

        \(Self.sampleStyleProfileSection)

        \(Self.captionsSection(enabled: captionsEnabled))

        \(sampleModeSection)## Sample vs Assets (MANDATORY — BOTH rules together, read before building any scene)
        These two rules apply AT THE SAME TIME — never one instead of the other:
        1. **STYLE comes from the sample video** (`sample/`, `\(sampleURL.path)`): follow its style, motion, layout, typography and pacing closely. Do NOT forget or drop the sample style just because assets are provided — the finished video must look and move like the sample.
        2. **ASSETS come from `assets/`** (`\(assetsURL.path)`): FIRST check `assets/` with the `list_assets` MCP tool. **If assets exist there, you MUST use those exact files in the video** — the user's logo, images and clips. Do not substitute stock, AI-generated or sample media for an asset the user provided.
        - Where the sample shows another logo/branding, REPLACE it with the `assets/` logo/branding: `assets/logo.svg`/`logo.png` is the user's own logo, composition `logoPath` points to it, and it replaces the sample logo everywhere. **NEVER ship the sample's branding**, and never AI-draw, redraw or recolor a logo.
        - Example: the sample is a fast kinetic-typography promo carrying another company's logo, and `assets/` contains the user's `logo.svg` — rebuild the same kinetic style, pacing and layout as the sample, but with the user's `assets/logo.svg` in place of the sample logo. Same style, user's assets.
        - Use other assets (images/clips) via `staticFile("assets/<name>")`; they sync to `codes/public/assets/` on rebuild (`list_assets` MCP tool shows them).
        - **NEVER** copy scenes/themes from `video 1` or any other unrelated project directory.
        - Design every scene in `codes/src/scenes/` freshly to match the sample style.\n\n        ## Duration (FLEXIBLE — coverage wins over seconds)\n        \(effectiveDuration.agentInstruction)

        ## Export Formats (RESPONSIVE layout — design for every selected format)
        This project exports to: \(project.composition.effectiveExportFormats.map { $0.displayName(quality: project.composition.effectiveExportQuality) }.joined(separator: "; ")) at \(project.composition.effectiveExportQuality.displayName) quality.
        The same scenes render once per format; composition `width`/`height` props change per format, so layout MUST adapt — never hard-code pixel positions for one size. Use `useVideoConfig()` width/height, percentage/flex layout, and scale type from the smaller dimension.
        Text safe zones per format:
        \(project.composition.effectiveExportFormats.map { "- " + $0.safeAreaGuidance }.joined(separator: "\n"))
        Check every scene in the narrowest selected format: nothing clipped, captions inside the safe zone, logo clear of platform UI.

        ## Brand End Card: \(brandEndCardEnabled ? "ON" : "OFF")
        \(brandEndCardEnabled
            ? "Finish with a brand end card: user's logo from `assets/` (exact file, never redrawn), brand name, website and CTA. Keep it inside every format's safe zone."
            : "The user disabled the brand end card for this project: do NOT add a brand/logo/CTA end card or outro scene, and do not end on a pricing/CTA card. End on the last content scene. (A small corner logo during content is only allowed if the user asks.)")

        ## Language & Script Rules
        - **Target Languages & Ratios**: \(langSummary)
        - **All On-Screen Video Texts & Spoken Voiceover Scripts** MUST follow the selected language(s) and ratio above.
        - **Auto-Script Writing**: \(autoWriteScript ? "ENABLED" : "Optional")
        \(scriptTopic.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "" : "- **Script Topic (generate the script ABOUT this)**: \(scriptTopic.trimmingCharacters(in: .whitespacesAndNewlines))\n")\(scriptNotes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "" : "- **Angle / Notes**: \(scriptNotes.trimmingCharacters(in: .whitespacesAndNewlines))\n")- When writing or updating scripts for the video:
          1. Write **`\(timedScriptPath.path)`** WITH `[MM:SS - MM:SS]` timestamps as a planning guide for the duration **\(effectiveDuration.displayLabel)** and scene cuts. \(effectiveDuration.agentInstruction)
          2. Write **`\(cleanScriptPath.path)`** WITHOUT timestamps, labels, or stage directions (pure spoken text ready for external TTS/voiceover generation).
          3. Write **`\(expressionScriptPath.path)`** — the ElevenLabs version: the SAME plain spoken text with expression audio tags in square brackets before the sentence/phrase they colour, e.g. `[excited]`, `[curious]`, `[serious]`, `[sighs]`, `[whispers]`, `[laughs]`, `[confident]`, `[enthusiastic]`, `[warm]`, `[pause]`. NO timestamps in this file, ever. One or two tags per beat, matched to the emotion of that line; do not tag every sentence.
          4. Draft **`\(visualScriptPath.path)`** — the VISUAL SCRIPT / storyboard DRAFT, with the other three scripts, BEFORE audio. The real visual script is generated/finalized only after audio import + alignment, when the user says "generate visual script" (see Short Commands above). One `## Scene N — Sentences a-b` entry per approximate scene (1-based clean-script sentence numbers, whole sentences only): `- Sentences:`, `- Time: draft (bound to real audio after sync)`, `- On screen:` what the viewer sees, `- Big text:` large on-screen words (or none), `- Animation:` motion/reveal/camera, `- Asset:` none or the exact `assets/<file>` to use, `- Transition:`, `- Voice:` the quoted sentences. Scene count is APPROXIMATE (estimated duration / ~\(Int(project.composition.effectiveTargetSceneSeconds.rounded()))s per scene) — add or merge scenes as the visuals need, never force an exact count. This is a DRAFT: after audio sync + alignment the app binds entries to real sentence times in place (preserving your visual descriptions), and on "generate visual script" you rewrite/finalize it from the actual audio before building scenes.

        ## Project Information
        - **Project Name**: \(projectName)
        - **Workspace Path**: `\(rootURL.path)`
        - **Codes Directory**: `\(codesURL.path)`
        - **Outputs Directory**: `\(outputsURL.path)`
        - **Sample Directory**: `\(sampleURL.path)` (style reference only)
        - **Assets Directory**: `\(assetsURL.path)` (use these exact files; logo here replaces sample logo)
        - **Scripts Directory**: `\(scriptsURL.path)`
        - **Duration**: \(effectiveDuration.displayLabel) (planning guide \(effectiveDuration.planningSeconds)s)
        - **Aspect Ratio**: \(ratioLabel)
        - **Resolution**: \(width)×\(height)
        - **Frame Rate**: \(fps) fps

        ## Brand Quick-Start Data
        - **Brand Name**: \(project.composition.brandName)
        - **Website URL**: \(project.composition.websiteUrl)
        - **Headline Tag**: \(project.composition.headlineTag)
        - **CTA Text**: \(project.composition.ctaText)
        - **Primary Accent Color**: `\(project.composition.primaryColor)`
        - **Dark Background**: `\(project.composition.darkBgColor)`
        - **Light Background**: `\(project.composition.lightBgColor)`

        ## Audio-First Flow (MANDATORY ORDER)
        Audio is the master clock. Never build final scene timing or render before real audio is synced — that is what breaks audio/video sync.
        1. **Script**: source = \(resolvedScriptSource.displayName). The script in `scripts/` is editable by the user in the app; respect their edited version, never overwrite it silently.
        2. **Audio**: if the user edited words/tags inside ElevenLabs, they paste the FINAL text back (app: Script > Paste final ElevenLabs text; MCP `set_script` version=final) so the clean script matches what was spoken — tag-only edits do not affect alignment. The user drops the finished voiceover into `\(audioURL.path)` (`voiceover.mp3`/`.wav`). Check with the `check_audio` MCP tool; `wait_for_audio` blocks until it appears and syncs.
        3. **Sync + Align**: the app aligns the voice to the script with Whisper and writes `alignment.json` in the project root (copy in `audio/`). If the script is edited after sync, state returns to waiting-for-audio and re-sync + re-align are required.

        ## Voice Alignment (MANDATORY when building scenes)
        When the user says "make the video" (or "video create করো") after audio is synced and the visual script is finalized, FIRST call `get_alignment` (sentences only by default — cheap) or read `alignment-summary.json`. Do NOT read the full word-level `alignment.json` into context.
        - Sentences carry exact `start`/`end` seconds. **Scenes are bound to sentences** — a scene starts/ends only on a sentence boundary, never mid-sentence. Group whole sentences per scene; never split a sentence across scenes.
        - Word-by-word times (inner animation: kinetic reveals, counters, highlights on the spoken word): fetch ONLY the sentence you are animating via `get_alignment` level=words, sentenceIndex=N.
        - The script text is the truth (Whisper timings force-aligned onto it); if audio and script disagree, follow the alignment.
        - If no alignment exists, call `align_audio` MCP tool; if that fails, fall back to speech pauses and say so.
        - **Build scenes from the FINAL storyboard** (`scripts/visual-script-storyboard.txt`, or `get_script` version=visual): each entry is bound to real sentence times. Audio is the truth — if the voiceover came out much longer than the target (e.g. 90s asked, ~3 minutes delivered), NEVER cut or shorten the audio; the scene count follows the audio (approximate, ~\(Int(project.composition.effectiveTargetSceneSeconds.rounded()))s/scene), so split storyboard entries / add scenes instead of stretching a few scenes thin. A scene longer than ~10s needs an added sub-visual so the screen never sits still.
        4. **SFX**: \(sfxEnabled ? "enabled — Whoosh at one-third volume on scene changes, Tick on counters, Sting on the end card. NEVER Pop/Pop Strong." : "disabled for this project — add no SFX.")
        5. **Render**: only when project state is `audioSynced`/`done`. `render_video` refuses earlier states.

        ## Remotion Studio Mac & Live Preview Sync
        1. **Visual Editor Sync**: This project is paired with `Remotion Studio.app` via `.mcp.json` (`remotion-editor` MCP server).
        2. **Keep Preview Color & Code 100% Synced with Render**:
           - `Remotion Studio.app` renders the timeline preview using `codes/public/player.js` (bundled from `codes/src/PlayerHost.tsx`).
           - Whenever you modify any `.ts`/`.tsx`/`.json` file in `codes/src/` (colors in `theme.ts`, scenes, components), you **MUST** re-bundle `public/player.js` and notify the editor so the timeline preview colors & animations match the rendered MP4:
             ```bash
             cd "\(codesURL.path)" && ./node_modules/.bin/esbuild src/PlayerHost.tsx --bundle --outfile=public/player.js --platform=browser --jsx=automatic --minify
             ```
           - Or call the `rebuild_preview` MCP tool!
        3. **Canvas Area Selection**: When the user selects an area on the video canvas in `Remotion Studio.app`, call `get_selected_area` (or inspect `codes/selection.remotion.json`) to see the exact `frame`, `sceneId`, `sourceFile`, `region`, and `elements`.
        4. **Voiceover & Audio Sync**: Use `import_audio` and `sync_scenes_to_audio` to align scenes to detected speech pauses across multiple audio layers.
        5. **Rendering**: Render final MP4s into `\(outputsURL.path)/` via `render_video` MCP tool or:
           ```bash
           cd "\(codesURL.path)" && npx remotion render \(project.composition.id) "\(outputsURL.path)/\(projectName.lowercased().replacingOccurrences(of: " ", with: "-")).mp4" --codec h264 --browser-executable="/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
           ```

        \(Self.tokenEconomySection)
        """
        try agentsMd.write(to: rootURL.appendingPathComponent("AGENTS.md"), atomically: true, encoding: .utf8)

        return project
    }


    // MARK: - Audio-first workflow

    public func scriptsDirectory(rootURL: URL) -> URL { rootURL.appendingPathComponent("scripts") }
    public func audioDirectory(rootURL: URL) -> URL { rootURL.appendingPathComponent("audio") }

    /// Whisper word+sentence alignment for the synced voiceover.
    public func alignmentURL(rootURL: URL) -> URL {
        rootURL.appendingPathComponent("alignment.json")
    }
    public func alignmentSummaryURL(rootURL: URL) -> URL {
        rootURL.appendingPathComponent("alignment-summary.json")
    }

    public func readAlignment(rootURL: URL) -> VoiceAlignment? {
        guard let data = try? Data(contentsOf: alignmentURL(rootURL: rootURL)) else { return nil }
        return try? JSONDecoder().decode(VoiceAlignment.self, from: data)
    }

    /// Writes alignment.json (project root + audio/ copy), retimes scenes
    /// to sentence boundaries, re-places SFX, and makes sure the project
    /// AGENTS.md tells the code editor to use it. Returns updated project.
    @discardableResult
    public func applyAlignment(_ alignment: VoiceAlignment, rootURL: URL) throws -> RemotionProject {
        let resolved = resolveDirectories(from: rootURL)
        var project = try load(from: resolved.codesURL)
        let fps = max(1, project.composition.fps)
        if project.scenes.isEmpty {
            // No scenes yet: create approximately the audio-derived count
            // (duration / target scene length), grouping whole sentences.
            // Existing/agent-built scenes are never deleted to hit a count.
            let suggested = SceneCountSuggestion.suggestedCount(
                audioDurationSec: alignment.durationSeconds,
                targetSceneSec: project.composition.effectiveTargetSceneSeconds)
            let weights = alignment.sentences.map { max(0.1, $0.end - $0.start) }
            let groups = SceneCountSuggestion.sentenceGroups(weights: weights, count: suggested)
            project.scenes = groups.enumerated().map { i, group in
                SceneClip(type: .blankTitle,
                          title: String(alignment.sentences[group.start].text.prefix(48)),
                          transitionIn: i == 0 ? TransitionSpec(type: .none, durationFrames: 0) : TransitionSpec())
            }
        }
        project.scenes = SentenceSceneRetiming.retime(
            scenes: project.scenes, alignment: alignment, fps: fps)
        if project.composition.effectiveSfxEnabled {
            var tracks = project.audioTracks.filter { $0.kind != .sfx }
            for cue in SfxPlanner.plan(scenes: project.scenes, fps: fps, enabled: true) {
                tracks.append(AudioClip(
                    name: "SFX \(cue.type.rawValue.capitalized)",
                    filePath: cue.type.fileName,
                    startFrame: cue.startFrame,
                    durationFrames: fps,
                    volume: cue.volume,
                    kind: .sfx,
                    sfxType: cue.type))
            }
            project.audioTracks = tracks
        }
        project.composition.flowState = .audioSynced
        // Compact (not pretty-printed): alignment.json is machine-read and
        // word-level; pretty printing roughly doubles its size/tokens.
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(alignment)
        try data.write(to: alignmentURL(rootURL: resolved.rootURL), options: .atomic)
        try? FileManager.default.createDirectory(
            at: audioDirectory(rootURL: resolved.rootURL), withIntermediateDirectories: true)
        try? data.write(to: audioDirectory(rootURL: resolved.rootURL)
            .appendingPathComponent("alignment.json"), options: .atomic)
        // Sentences-only summary: what agents read by default.
        if let summaryData = try? encoder.encode(alignment.summary) {
            try? summaryData.write(to: alignmentSummaryURL(rootURL: resolved.rootURL), options: .atomic)
        }
        // Bind the visual storyboard to real sentence times in place,
        // preserving the agent's visual descriptions (v2.5.0). A missing
        // storyboard (older project) is generated bound from alignment.
        let visualURL = visualScriptURL(rootURL: resolved.rootURL)
        try? FileManager.default.createDirectory(
            at: scriptsDirectory(rootURL: resolved.rootURL), withIntermediateDirectories: true)
        let existingStoryboard = (try? String(contentsOf: visualURL, encoding: .utf8)) ?? ""
        let bound = Storyboard.boundToAlignment(
            storyboard: existingStoryboard, alignment: alignment,
            projectName: project.projectName,
            targetSceneSec: project.composition.effectiveTargetSceneSeconds)
        try? bound.write(to: visualURL, atomically: true, encoding: .utf8)
        ensureAlignmentInstruction(rootURL: resolved.rootURL)
        try save(project, to: resolved.codesURL)
        return project
    }

    /// Existing projects predate alignment.json: append the instruction to
    /// their AGENTS.md once so the code editor knows to read it.
    /// Backfill project instructions + bundled skill (existing projects).
    /// Public so the app can run it on project open, not only on alignment.
    public func ensureProjectInstructions(rootURL: URL) {
        ensureAlignmentInstruction(rootURL: rootURL)
    }

    private func ensureAlignmentInstruction(rootURL: URL) {
        // v2.5.2: bundled Remotion skill files (never overwrites edits).
        ensureRemotionSkillFiles(rootURL: rootURL)
        let agentsURL = rootURL.appendingPathComponent("AGENTS.md")
        guard var text = try? String(contentsOf: agentsURL, encoding: .utf8) else { return }
        var changed = false
        if !text.contains("alignment.json") && !text.contains("get_alignment") {
            text += """

            ## Voice Alignment (MANDATORY when building scenes)
            When the user says "video create করো" (create the video) after audio is synced, FIRST call `get_alignment` (sentences only by default) or read `alignment-summary.json`. Scenes are bound to sentences — cuts only on sentence boundaries, group whole sentences per scene. Word times for inner animation: `get_alignment` level=words, sentenceIndex=N, only for the scene being animated. Script text is the truth. If no alignment exists, call `align_audio`; if that fails, fall back to speech pauses and say so.
            """
            changed = true
        }
        // v2.2.0 migration: existing projects gain token-economy rules once.
        if !text.contains("Token Economy") {
            text += "\n\n" + Self.tokenEconomySection + "\n"
            changed = true
        }
        // v2.5.0 migration: visual storyboard + audio-is-truth rules.
        if !text.contains("visual-script-storyboard") {
            text += """

            ## Visual Script / Storyboard + Audio Is the Truth (v2.5.0)
            `scripts/` holds FOUR files: timestamped, plain (clean), ElevenLabs expression, and `visual-script-storyboard.txt`. Write/update the storyboard WITH the other three scripts, before audio: one `## Scene N — Sentences a-b` entry per approximate scene (1-based clean-script sentences, whole sentences only) with On screen / Big text / Animation / Asset / Transition / Voice lines. Scene count is APPROXIMATE, derived from the real audio after sync (~6s/scene unless the project sets otherwise) — never force an exact count, and NEVER cut or shorten the voiceover to hit a duration target (90s asked, ~3 minutes delivered is normal for expression audio). After alignment the app binds each storyboard entry to real sentence times (FINAL); build scenes from that + `get_alignment`, cuts only on sentence boundaries, and give any scene over ~10s an added sub-visual so the screen never sits still.
            """
            changed = true
        }
        // v2.5.1 migration: the three short commands + embedded rules.
        if !text.contains(Self.shortCommandsMarker) {
            text += "\n\n" + Self.shortCommandsSection(
                durationLabel: "approximately 90 seconds, plus or minus 30 seconds, unless this project says otherwise",
                targetSceneSec: 6) + "\n"
            changed = true
        }
        // v2.5.1 migration: detailed sample style profile rules.
        if !text.contains(Self.styleProfileMarker) {
            text += "\n\n" + Self.sampleStyleProfileSection + "\n"
            changed = true
        }
        // v2.5.1 migration: captions setting (legacy projects default ON).
        if !text.contains(Self.captionsMarker) {
            text += "\n\n" + Self.captionsSection(enabled: true) + "\n"
            changed = true
        }
        // v2.5.2 migration: bundled Remotion skill pointer (replaces the
        // old generic "follow the official documentation" line, which
        // pointed at no actual skill file in the project).
        if !text.contains(Self.remotionSkillMarker) {
            text += "\n\n" + Self.remotionSkillSection + "\n"
            changed = true
        }
        // v2.5.2 migration: stale-alignment recovery (Re-align button).
        if !text.contains("Stale Alignment Recovery (v2.5.2") {
            text += """

            ## Stale Alignment Recovery (v2.5.2)
            If the clean script changed after audio sync, alignment is STALE (alignment-summary.json sentence count differs from the clean script). Never guess or reuse stale sentence times. Run MCP `align_audio` to re-align; if MCP is unavailable, STOP and tell the user exactly: "Alignment is stale. In Remotion Studio press the orange Re-align Audio button (top banner, or Script editor), then say generate visual script again."
            """
            changed = true
        }
        // v2.2.0 migration: scaffold .gitignore for existing projects.
        let gitignoreURL = rootURL.appendingPathComponent(".gitignore")
        if !FileManager.default.fileExists(atPath: gitignoreURL.path) {
            try? Self.projectGitignore.write(to: gitignoreURL, atomically: true, encoding: .utf8)
        }
        if changed { try? text.write(to: agentsURL, atomically: true, encoding: .utf8) }
    }
    public func assetsDirectory(rootURL: URL) -> URL { ProjectAssets.assetsDirectory(rootURL: rootURL) }
    public func sampleDirectory(rootURL: URL) -> URL { ProjectAssets.sampleDirectory(rootURL: rootURL) }
    public func timedScriptURL(rootURL: URL) -> URL {
        scriptsDirectory(rootURL: rootURL).appendingPathComponent("voiceover-script-with-timestamps.txt")
    }
    public func cleanScriptURL(rootURL: URL) -> URL {
        scriptsDirectory(rootURL: rootURL).appendingPathComponent("voiceover-script-clean.txt")
    }

    public func expressionScriptURL(rootURL: URL) -> URL {
        scriptsDirectory(rootURL: rootURL).appendingPathComponent("voiceover-script-expression-elevenlabs.txt")
    }

    public func visualScriptURL(rootURL: URL) -> URL {
        scriptsDirectory(rootURL: rootURL).appendingPathComponent(Storyboard.fileName)
    }

    public func readScripts(rootURL: URL) -> (timed: String, clean: String, expression: String, visual: String) {
        let timed = (try? String(contentsOf: timedScriptURL(rootURL: rootURL), encoding: .utf8)) ?? ""
        let clean = (try? String(contentsOf: cleanScriptURL(rootURL: rootURL), encoding: .utf8)) ?? ""
        var expression = (try? String(contentsOf: expressionScriptURL(rootURL: rootURL), encoding: .utf8)) ?? ""
        // Older projects have no expression file yet: derive it on the fly.
        if expression.isEmpty, !clean.isEmpty {
            expression = ScriptExpression.expressionScript(fromCleanScript: clean)
        }
        var visual = (try? String(contentsOf: visualScriptURL(rootURL: rootURL), encoding: .utf8)) ?? ""
        // Older projects have no storyboard yet: derive a draft on the fly
        // (written to disk on create / script save / alignment binding).
        if visual.isEmpty, !clean.isEmpty {
            visual = Storyboard.draft(projectName: "Video", cleanScript: clean)
        }
        return (timed, clean, expression, visual)
    }

    /// Save a hand/agent-written visual storyboard as-is.
    public func saveVisualScript(_ visual: String, rootURL: URL) throws {
        let resolved = resolveDirectories(from: rootURL)
        try FileManager.default.createDirectory(at: scriptsDirectory(rootURL: resolved.rootURL), withIntermediateDirectories: true)
        let text = visual.trimmingCharacters(in: .whitespacesAndNewlines)
        try (text.isEmpty ? "" : text + "\n").write(to: visualScriptURL(rootURL: resolved.rootURL), atomically: true, encoding: .utf8)
    }

    /// Save a hand-edited ElevenLabs expression script as-is (manual tags).
    public func saveExpressionScript(_ expression: String, rootURL: URL) throws {
        let resolved = resolveDirectories(from: rootURL)
        try FileManager.default.createDirectory(at: scriptsDirectory(rootURL: resolved.rootURL), withIntermediateDirectories: true)
        let text = expression.trimmingCharacters(in: .whitespacesAndNewlines)
        try (text.isEmpty ? "" : text + "\n").write(to: expressionScriptURL(rootURL: resolved.rootURL), atomically: true, encoding: .utf8)
    }

    /// Final-script step (v2.5.0): the user edited the expression script
    /// inside ElevenLabs before generating audio and pastes the FINAL text
    /// actually used. Saves it as the expression version, regenerates the
    /// clean script by stripping [tags], refreshes the timed version and
    /// duration estimate, and — only when spoken words actually changed —
    /// marks the storyboard for re-binding on next alignment and returns
    /// a synced project to waiting-for-audio (re-sync re-aligns; the audio
    /// file itself is untouched). Tag-only changes keep words identical:
    /// alignment and storyboard binding are unaffected.
    @discardableResult
    public func applyFinalScript(finalText: String, rootURL: URL) throws
        -> (wordsChanged: Bool, needsResync: Bool, estimate: ScriptDurationEstimate) {
        let resolved = resolveDirectories(from: rootURL)
        var project = try load(from: resolved.codesURL)
        let previous = readScripts(rootURL: resolved.rootURL)
        let clean = FinalScript.cleanText(fromFinalExpression: finalText)
        let changed = FinalScript.wordsChanged(previousClean: previous.clean, finalText: finalText)
        try FileManager.default.createDirectory(
            at: scriptsDirectory(rootURL: resolved.rootURL), withIntermediateDirectories: true)
        let finalTrimmed = finalText.trimmingCharacters(in: .whitespacesAndNewlines)
        try (finalTrimmed.isEmpty ? "" : finalTrimmed + "\n")
            .write(to: expressionScriptURL(rootURL: resolved.rootURL), atomically: true, encoding: .utf8)
        try (clean.isEmpty ? "" : clean + "\n")
            .write(to: cleanScriptURL(rootURL: resolved.rootURL), atomically: true, encoding: .utf8)
        let beats = ScriptBeats.beats(fromCleanScript: clean)
        try ScriptBeats.timedScript(
            projectName: project.projectName, beats: beats,
            targetDurationSeconds: project.composition.effectiveDuration.planningSeconds,
            duration: project.composition.effectiveDuration)
            .write(to: timedScriptURL(rootURL: resolved.rootURL), atomically: true, encoding: .utf8)
        let wasSynced = project.composition.effectiveFlowState == .audioSynced
            || project.composition.effectiveFlowState == .done
        if changed {
            // Sentence links may have moved: mark storyboard for re-binding
            // (entries/visuals preserved) on the next alignment.
            let visualURL = visualScriptURL(rootURL: resolved.rootURL)
            if var storyboard = try? String(contentsOf: visualURL, encoding: .utf8),
               !storyboard.isEmpty {
                if !storyboard.contains("re-bind on next alignment") {
                    // Rewrite the status line (FINAL or DRAFT) in place.
                    storyboard = storyboard
                        .components(separatedBy: .newlines)
                        .map { line in
                            line.hasPrefix("# Status:")
                                ? "# Status: DRAFT — final script words changed; sentence links re-bind on next alignment."
                                : line
                        }
                        .joined(separator: "\n")
                }
                try? storyboard.write(to: visualURL, atomically: true, encoding: .utf8)
            }
            project.composition.flowState = clean.isEmpty ? .scriptReady : .waitingForAudio
            try save(project, to: resolved.codesURL)
        }
        return (changed, changed && wasSynced && !clean.isEmpty,
                ScriptDurationEstimate.estimate(cleanScript: clean))
    }

    /// Saves an edited clean script, regenerates the timestamped version from
    /// it, and moves the project back to waiting-for-audio if audio was
    /// already synced (timing no longer matches the words).
    /// Returns true when a re-sync is now required.
    @discardableResult
    public func saveEditedScript(cleanScript: String, rootURL: URL) throws -> Bool {
        try saveEditedScriptDetailed(cleanScript: cleanScript, rootURL: rootURL).needsResync
    }

    /// As above, plus the ElevenLabs expression version: regenerated from the
    /// new clean script UNLESS the existing expression file was hand-edited
    /// (its spoken words differ from the previous clean script) — then it is
    /// preserved untouched and `expressionPreserved` reports that, so the UI
    /// can warn instead of silently overwriting manual tags.
    @discardableResult
    public func saveEditedScriptDetailed(
        cleanScript: String, rootURL: URL
    ) throws -> (needsResync: Bool, expressionPreserved: Bool, storyboardPreserved: Bool) {
        let resolved = resolveDirectories(from: rootURL)
        var project = try load(from: resolved.codesURL)
        let previous = readScripts(rootURL: resolved.rootURL)
        let clean = cleanScript.trimmingCharacters(in: .whitespacesAndNewlines)
        try FileManager.default.createDirectory(at: scriptsDirectory(rootURL: resolved.rootURL), withIntermediateDirectories: true)
        try (clean.isEmpty ? "" : clean + "\n").write(to: cleanScriptURL(rootURL: resolved.rootURL), atomically: true, encoding: .utf8)
        let beats = ScriptBeats.beats(fromCleanScript: clean)
        try ScriptBeats.timedScript(
            projectName: project.projectName,
            beats: beats,
            targetDurationSeconds: project.composition.effectiveDuration.planningSeconds,
            duration: project.composition.effectiveDuration
        ).write(to: timedScriptURL(rootURL: resolved.rootURL), atomically: true, encoding: .utf8)

        // Preserved when the file on disk differs at all from what we would
        // auto-generate from the previous plain script (hand-tuned tags too).
        let expressionPreserved = !previous.expression.isEmpty
            && previous.expression.trimmingCharacters(in: .whitespacesAndNewlines)
                != ScriptExpression.expressionScript(fromCleanScript: previous.clean)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
        if !expressionPreserved {
            try ScriptExpression.expressionScript(fromCleanScript: clean)
                .write(to: expressionScriptURL(rootURL: resolved.rootURL), atomically: true, encoding: .utf8)
        }

        // Storyboard: regenerate the DRAFT only while it is still the
        // untouched auto-draft (TODO visuals, DRAFT status). Once the
        // agent/user wrote real visuals (or it was bound FINAL), preserve
        // it untouched and report that, like the expression script.
        let storyboardPreserved = !previous.visual.isEmpty
            && !(previous.visual.contains("Status: DRAFT")
                 && previous.visual.contains("TODO — what the viewer sees"))
        if !storyboardPreserved {
            try Storyboard.draft(projectName: project.projectName, cleanScript: clean,
                                 targetSceneSec: project.composition.effectiveTargetSceneSeconds)
                .write(to: visualScriptURL(rootURL: resolved.rootURL), atomically: true, encoding: .utf8)
        }

        let wasSynced = project.composition.effectiveFlowState == .audioSynced
            || project.composition.effectiveFlowState == .done
        project.composition.flowState = clean.isEmpty ? .scriptReady : .waitingForAudio
        try save(project, to: resolved.codesURL)
        return (wasSynced && !clean.isEmpty, expressionPreserved, storyboardPreserved)
    }

    /// Newest voiceover file waiting in `<root>/audio/`, if any.
    public func findVoiceoverInAudioFolder(rootURL: URL) -> URL? {
        let dir = audioDirectory(rootURL: rootURL)
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.contentModificationDateKey]) else {
            return nil
        }
        let audioExts: Set<String> = ["mp3", "wav", "m4a", "aac", "aiff", "caf"]
        let candidates = files.filter { audioExts.contains($0.pathExtension.lowercased()) && !$0.lastPathComponent.hasPrefix(".") }
        return candidates.max { a, b in
            let da = (try? a.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            let db = (try? b.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            return da < db
        }
    }

    /// Imports a voiceover file, retimes every scene from its real pauses,
    /// (re)places SFX cues when enabled, and marks the project audioSynced.
    /// This is the one place scene timing becomes final.
    @discardableResult
    public func syncProjectToVoiceover(rootURL: URL, voiceoverURL: URL) throws -> RemotionProject {
        let resolved = resolveDirectories(from: rootURL)
        var project = try load(from: resolved.codesURL)
        let fps = max(1, project.composition.fps)

        let publicDir = resolved.codesURL.appendingPathComponent("public")
        try FileManager.default.createDirectory(at: publicDir, withIntermediateDirectories: true)
        let destName = "voiceover.\(voiceoverURL.pathExtension.lowercased())"
        let destURL = publicDir.appendingPathComponent(destName)
        if voiceoverURL.standardizedFileURL != destURL.standardizedFileURL {
            try? FileManager.default.removeItem(at: destURL)
            try FileManager.default.copyItem(at: voiceoverURL, to: destURL)
        }

        let analysis = try AudioAnalyzer().analyze(url: destURL)
        guard analysis.durationSeconds > 0 else {
            throw ProjectStoreError.invalidManifest("Voiceover audio has zero duration: \(voiceoverURL.lastPathComponent)")
        }

        // No scenes yet: create approximately the audio-derived count
        // (real duration / target scene length, v2.5.0), titled from
        // sentence groups. Existing scenes are never deleted for a count.
        if project.scenes.isEmpty {
            let sentences = ScriptSentences.split(readScripts(rootURL: resolved.rootURL).clean)
            let suggested = SceneCountSuggestion.suggestedCount(
                audioDurationSec: analysis.durationSeconds,
                targetSceneSec: project.composition.effectiveTargetSceneSeconds)
            if sentences.isEmpty {
                project.scenes = (0..<suggested).map { i in
                    SceneClip(type: .blankTitle, title: "Scene \(i + 1)",
                              transitionIn: i == 0 ? TransitionSpec(type: .none, durationFrames: 0) : TransitionSpec())
                }
            } else {
                let weights = sentences.map { Double(max(1, ScriptSentences.words(of: $0).count)) }
                let groups = SceneCountSuggestion.sentenceGroups(weights: weights, count: suggested)
                project.scenes = groups.enumerated().map { i, group in
                    SceneClip(type: .blankTitle,
                              title: String(sentences[group.start].prefix(48)),
                              transitionIn: i == 0 ? TransitionSpec(type: .none, durationFrames: 0) : TransitionSpec())
                }
            }
        }

        project.scenes = SceneRetiming.retime(
            scenes: project.scenes,
            pauseTimestampsSec: analysis.pauseTimestampsSec,
            audioDurationSec: analysis.durationSeconds,
            fps: fps
        )

        // Replace voiceover + SFX tracks; keep music/other layers untouched.
        var tracks = project.audioTracks.filter { $0.kind == .music || $0.kind == .other }
        tracks.insert(AudioClip(
            name: voiceoverURL.lastPathComponent,
            filePath: destName,
            startFrame: 0,
            durationFrames: Int(round(analysis.durationSeconds * Double(fps))),
            volume: 1.0,
            detectedPausesSec: analysis.pauseTimestampsSec,
            kind: .voiceover
        ), at: 0)

        if project.composition.effectiveSfxEnabled {
            for cue in SfxPlanner.plan(scenes: project.scenes, fps: fps, enabled: true) {
                tracks.append(AudioClip(
                    name: "SFX \(cue.type.rawValue.capitalized)",
                    filePath: cue.type.fileName,
                    startFrame: cue.startFrame,
                    durationFrames: fps,
                    volume: cue.volume,
                    kind: .sfx,
                    sfxType: cue.type
                ))
            }
        }
        project.audioTracks = tracks
        project.composition.flowState = .audioSynced
        try save(project, to: resolved.codesURL)
        return project
    }

    /// Rebuilds `codes/public/player.js` using local esbuild if any file in `src/` is newer than `public/player.js` (or if `force == true`).
    public struct RebuildResult: Sendable {
        public let rebuilt: Bool
        public let errorMessage: String?
    }

    @discardableResult
    public func rebuildPlayerBundleIfNeeded(codesURL: URL, force: Bool = false) -> Bool {
        rebuildPlayerBundle(codesURL: codesURL, force: force).rebuilt
    }

    public func rebuildPlayerBundle(codesURL: URL, force: Bool = false) -> RebuildResult {
        let fm = FileManager.default
        // assets/ -> codes/public/assets/ so staticFile() works; refresh logoPath.
        let resolvedDirs = resolveDirectories(from: codesURL)
        ProjectAssets.syncAssetsToPublic(rootURL: resolvedDirs.rootURL, codesURL: codesURL)
        if var proj = try? load(from: codesURL), ProjectAssets.applyLogo(rootURL: resolvedDirs.rootURL, project: &proj) {
            try? save(proj, to: codesURL)
        }
        let playerJS = codesURL.appendingPathComponent("public/player.js")
        let playerHost = codesURL.appendingPathComponent("src/PlayerHost.tsx")
        let esbuildBin = codesURL.appendingPathComponent("node_modules/.bin/esbuild")

        guard fm.fileExists(atPath: playerHost.path) else {
            return RebuildResult(rebuilt: false, errorMessage: "src/PlayerHost.tsx not found in \(codesURL.path)")
        }
        guard fm.fileExists(atPath: esbuildBin.path) else {
            return RebuildResult(rebuilt: false, errorMessage: "esbuild not found at \(esbuildBin.path). Run npm install in the project codes folder first.")
        }

        // PlayerHost.tsx is app-owned bridge code: refresh the
        // project's copy from Templates/shared so bridge fixes
        // (e.g. v1.7.1 playhead) reach existing projects.
        let hostSynced = PlayerHostSync.syncProjectPlayerHost(
            codesURL: codesURL, templatesRoot: AppPaths.templatesRootURL)

        var needsRebuild = force || hostSynced || !fm.fileExists(atPath: playerJS.path)
        if !needsRebuild,
           let playerDate = (try? fm.attributesOfItem(atPath: playerJS.path)[.modificationDate]) as? Date {
            let srcDir = codesURL.appendingPathComponent("src")
            if let enumerator = fm.enumerator(at: srcDir, includingPropertiesForKeys: [.contentModificationDateKey]) {
                for case let fileURL as URL in enumerator {
                    let ext = fileURL.pathExtension.lowercased()
                    if ["ts", "tsx", "json", "css"].contains(ext),
                       let attrs = try? fm.attributesOfItem(atPath: fileURL.path),
                       let modDate = attrs[.modificationDate] as? Date,
                       modDate > playerDate {
                        needsRebuild = true
                        break
                    }
                }
            }
        }

        guard needsRebuild else { return RebuildResult(rebuilt: false, errorMessage: nil) }

        let proc = Process()
        proc.currentDirectoryURL = codesURL
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        proc.arguments = [
            esbuildBin.path,
            "src/PlayerHost.tsx",
            "--bundle",
            "--outfile=public/player.js",
            "--platform=browser",
            "--jsx=automatic",
            "--minify"
        ]
        var env = ProcessInfo.processInfo.environment
        let existingPath = env["PATH"] ?? "/usr/bin:/bin"
        env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:\(existingPath)"
        proc.environment = env

        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = pipe
        do {
            try proc.run()
            let outData = pipe.fileHandleForReading.readDataToEndOfFile()
            proc.waitUntilExit()
            if proc.terminationStatus == 0 {
                return RebuildResult(rebuilt: true, errorMessage: nil)
            }
            let tail = String(data: outData, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let detail = tail.isEmpty ? "esbuild exited with code \(proc.terminationStatus)" : String(tail.suffix(2000))
            return RebuildResult(rebuilt: false, errorMessage: detail)
        } catch {
            return RebuildResult(rebuilt: false, errorMessage: "Could not run esbuild: \(error.localizedDescription)")
        }
    }
}
