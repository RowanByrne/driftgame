# Drift

This game's details, read at the start of every agent session. Keep it short: design and detail go in the other
`docs/game/` files.

## At a glance

| | |
|---|---|
| Game | Drift |
| Code | `DR` |
| Phase | Pitch |
| Launched | No |
| GitHub | `RowanByrne/driftgame` |
| Roblox | Not on Roblox yet |
| Lync port base | `34870` |
| Lanes | 8 (lane1 to lane8) |
| Template | 1.2.0 |

Rocco reads this table. Keep the rows' names as they are, and the Phase as one word from `docs/guides/PHASES.md`.

## Places and lanes

| What | Where | Lync port |
|---|---|---|
| Main, the user's place | `places\DR-Main.rbxl`, served from `repo\` | 34870 |
| Lane N, for testing | `places\DR-LaneN.rbxl`, served from `lanes\laneN\` | 34870 + N |

Rocco makes the lanes and places, starts Lync and opens Studio. Place files aren't in git.

**No place holds a track.** `DR-Main.rbxl` once held the kart circuit the user built by hand as `workspace.Track`, scaled 2x and lifted onto the baseplate, which `TrackService` adopts at runtime. That place was never saved, so on 2026-11-08 Main was back to the plain baseplate and the circuit is gone: a place file isn't in git, so hand-built content survives only if it's saved. Until the user rebuilds it, anything that needs a real track uses a stand-in built in a lane. The places were made new when Drift moved to the Rocco app (2026-12-08), so the old Lane 4's saved `workspace.Showroom` (2026-11-06) isn't in them.

**Studio crashes on large live syncs (2026-11-15):** Studio 0.747 crashes (native null-read, same site every time) about 1-3 s after Lync pushes an edit of a large road source file (`SplineGen`, `SplineMesh` and the like) into an open place: six lane crashes and one Main crash that day. Opening a place with the code already on disk has not crashed. Save Main before pulling a change to those files into `repo\`. **Small files too (later that day):** Main also went down on three merges pulled into `repo\`, the last of them only `SkidSound`, `Config/Fx` and docs, so save Main before every pull into `repo\`, and reopen it from Rocco's lanes. **Check Main's Lync after a crash (2026-11-16):** a crash took Main's Lync down with it and reopening brought back only the place, so Main sat unsynced; and because Main is saved, the scripts of removed systems stayed in it (Lync doesn't take out what an earlier session put there). After reopening, check port 34870 is listening and connected, and that Main's script count matches `src` (295 that day); remove leftovers by hand, then save. A lane on loan whose place goes down is said in the chat and opened again by Rocco; wait for it, and check its fingerprint.

**The lighting is saved in every place (2026-12-12).** The game draws with `Lighting.LightingStyle` Realistic and `PrioritizeLightingQuality` on (DR-11). No script and no Lync sync can set them, so they live in the place files: Main is saved with them, and so is each lane, saved once for this alone while it held main's scripts (the user's call, the one exception to "never save a lane"). A lane that opens on Soft lighting is set and saved again the same way, only while it holds main's code, never a card's.

**Hands-off places:** none yet. Places agents must never inspect, playtest, attach Lync to or change, such as the user's Team Create map.

## Game-only rules

- **Use project tools for Rocco work.** The conductor, feature leads and all workers use the Rocco CLI and the Roblox Studio MCP. Never use the Computer Use skill or its desktop-control tools for Rocco work. Include this rule in every worker and feature lead brief.
- **Game code goes through a worker and a lane.** Every game code change, small fixes included, is a card that a worker builds in its own checkout and tests in a lane it borrows. The user tries it in a lane before it's merged into main, unless auto-approve is on. A send-back goes to the worker, which borrows a lane again for its next check.
- **Lanes are lent (2026-11-15).** Nobody works in a lane: a card's code is written in its checkout in `work\`, and a lane only ever shows a commit. Never save a lane's place, and build nothing by hand in one. A place that doesn't match the fingerprint `rocco borrow` prints is reported, not worked around.
- **Either agent conducts (2026-11-19).** Drift is agent-neutral: the conductor is whichever agent the user picks in Rocco, and its workers are that agent's own, started as `rocco help` says. **Claude Code:** Opus 5.5 for the conductor and every worker. **Codex:** GPT-6.2 Astra, the conductor at extra high reasoning. Give each worker its Rocco card and its checkout.

## Current focus

**The feel gate is passed.** The drift model is a port of the reference game's, read off a decompile of it, and the user drove it and approved it on 2026-11-03 (DECISIONS.md): the finger IS the car's rate of turn, the drift is momentum lagging behind it, and a quadratic grip force pulls it back — past 90° of slip that force becomes a brake. The one-finger control and the camera are approved with it, and the car is the AE86 the user added, as a **placeholder that is not approved to publish** (`features/drift-model.md` "Platform risks").

Not built, deliberately: the drift score and its multiplier ladder — specced in `features/drift-model.md` "Score", task deleted by the user. Still undecided: what a run is, meta progression and the larger scale. `PITCH.md` is still Draft.

One open tuning question survives the approval: only the bottom fifth of the finger's travel is usable before the car spins rather than drifts, because the reference's real tuning is not in the decompile. Tripling the three grip numbers opens the whole stick (measured). Tuning is numbers in `Shared/Config/Drift.luau`, not code.
