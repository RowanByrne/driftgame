# Releasing

Read this when the user says they're about to publish, asks for update notes, says an update is live, or something has gone wrong after one.

Only the user publishes. The agent gets every release ready, checks it afterwards, and never publishes, never makes anything public and never spends Robux.

## Before every publish

1. **Get `main` ready.** Every finished card meant for this release is merged and pushed (`rocco help` says how). The release is `main` at that commit.
2. **Check the build.** The user publishes from the Main place, which is theirs: ask them to run this check with you, or test the same commit in a lane (`TESTING.md`).
   - A playtest joins with no console errors or warnings, and the update's headline features work.
   - Automated tests pass for anything touching saving, purchases or odds since the last release.
   - A change to the saved data's shape has its migration, tested on data saved by the previous version (`CODING.md`).
   - New passes and products exist on the Creator Dashboard, and their ids are in code and in `docs/game/MONETIZATION.md`.
   - New images, sounds and models load for an account that isn't the owner's.
   - New analytics events are listed in `docs/game/CONTRACTS.md` "Analytics events" and fire.
   - Changed screens are checked in every supported layout (`UI.md`).
   - No debug prints, test shortcuts or test values are left that would run on live servers.
   - The maturity questionnaire's answers are still true for the new content (`PLATFORM-RISKS.md`).
3. **Update notes, only if the user wants them** (below).
4. **Tell the user it's ready,** with anything they need to do on the dashboard first: new products, game page text.

## The first public launch

Everything above, plus these. Start early: some of Roblox's checks take days.

- **Saving is safe:** the saving rules in `CODING.md` are in place and the save tests pass. Tests never touch live data.
- **A fresh start or not (the user decides):** wipe test progress by moving the data store names up a version, or carry it over. Leave the old stores untouched either way.
- **Deletion requests:** there's a way to delete one player's data from every data store, by user id.
- **Purchases:** every offer has its name, description, price and image. Read each description back after saving: Roblox's text filter can turn it into `####`. Receipts are granted exactly once. There's a way to switch checkout off without republishing.
- **Live purchase test (the user):** in a private published test, buy the smallest product, rejoin, and confirm it stuck with no double grant. Check pass benefits with an account that isn't the owner's.
- **Roblox's rules:** every area in `PLATFORM-RISKS.md` is checked, and the questionnaire is submitted.
- **Owner:** settle whether an account or a group owns the game before launch. Moving it later changes who receives revenue.
- **Real devices:** every supported layout is checked on a real phone, not only in Studio's emulator.
- **Performance, measured:** frame time, client script time (phones are several times slower), server heartbeat, time to playable on a cold load, and client memory on a low-end phone.
- **Security:** every remote checks its arguments and limits calls. Debug tools run only in Studio. Anything a client decides that pays out has a server check.
- **Game page:** the final name (no "[beta]" or "[test]"), description, icon, thumbnails and genre. The agent drafts; the user puts them up.
- **Private servers:** on or off, and the price (the user decides).

Write the result in chat as: verdict, done, blockers, the user's decisions, measurements. Run it again when blockers are cleared. Record the launch date in `docs/game/PROJECT.md`.

## Update notes

Whether the game has an update log, and whether a given update gets notes, are both the user's call. Never add notes they didn't ask for.

1. **Range.** Read everything on `main` since the last notes: `git log --no-merges --format="%h %ad %s" --date=short <last noted commit>..origin/main`. Open a commit only when its subject doesn't say what a player would see.
2. **Pick only what players should know.** New content first, then changes they'll notice, then fixes to things they care about (saves, core actions, purchases). Leave out docs, tests, refactors, debug tools, tuning nobody notices, and fixes to bugs that never went live.
3. **Group related commits into one bullet.** Even a huge update ends up with 5 to 12 bullets.
4. **Write:** a short title, a headline of one or two sentences with the biggest news first, then sections in order: New, Changes, Fixes. Leave out an empty one. Each bullet is a sentence or two in players' words: no file names, code terms or internal names.
5. **Show the user** and apply their edits. Note the last commit the notes cover, for next time.
6. **Never rewrite published notes,** apart from typos.

## After a publish

When the user says it's live:

- **Tag it:** `git tag release/<YYYY-MM-DD>` on the commit that was published (a second one the same day adds `-b`), and push the tag. A rollback needs to know what each release was.
- **Ask the user to try it** in a live server: the headline features, and a purchase if purchases changed.

Then watch, right after the publish and again about an hour later. The agent can't see the Creator Dashboard unless the user shows it, so ask them to look, and say where:

- **The build landed:** the place's version history shows a new version at the time of the publish, and a fresh server runs it.
- **Old servers** keep the old version until they close. Restarting them all is the user's call; suggest it when the update fixes something that matters.
- **Errors:** the error report, filtered to errors new since this version. Every new error gets a cause, and is fixed in the next release or explained. A jump in the overall error level is a problem even if every message is old.
- **Health:** client crash rate and server health against the previous version.
- **Events:** the release's new analytics events arrive with sensible values, and no step of the new-player or purchase funnels suddenly drops to zero. Custom events show up after a delay.

Report to the user: whether new servers run the version, new errors, whether events arrived, and what goes into the next release because of it.

Anything that loses players' data, money or access is an incident. It comes before all other work: tell the user at once, and afterwards add what happened, why, and what changes because of it to `docs/game/DECISIONS.md`.

## Rolling back

| What broke | How it's undone | Whose call |
|---|---|---|
| The live game, after a publish | Restore the previous version from the place's version history on the Creator Dashboard, then restart servers | The user |
| The code on `main` | A new commit that reverts the bad one | The agent, telling the user |
| The map | Revert to its `map-v<N>` tag (`WORLD-BUILDING.md`) | The user |
| One player's saved data | Data store keys keep earlier versions for a limited time (`ListVersionsAsync`, `GetVersionAsync`), so a save can be put back by hand | The user, case by case |

- **Never reset or force-push `main`.** Find what brought the problem in with `git log --first-parent --oneline -15`, then back it out with a revert commit: `git revert -m 1 <merge>` for a merged branch, `git revert <commit>` for a plain commit, newest first. It's a card like any other (`rocco help`): check it plays in a lane before it's merged.
- **Landing it again:** merging the old branch again changes nothing, since its commits are already in history. Start a new branch from `main`, revert the revert there, fix it, and merge that.
- **A bad change to how data is saved isn't rolled back.** Players have already saved in the new shape, so fix it forward with a migration.
- **If the broken code is already live,** reverting fixes `main`, and the next publish carries the fix. Until then the live game is the user's call: switch the feature off if it has a switch, or restore the previous version.
