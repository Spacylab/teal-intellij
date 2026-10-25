Type: task
Status: resolved
Blocked by: 01

## What

Find Usages searches the whole workspace, not just the current document. See [spec.md](../spec.md).

Repro: `picolo-rpg/src/engine/levitation.tl`, Find Usages on `LevPose` (line 20) lists only `levitation.tl`; `cards.tl:572` (`pose: LevPose`) is missing.

## Decisions (settled, don't re-open)

- **Workspace:** every `.tl` file under the root, `.d.tl` included, skipping `tlconfig.lua`'s `build_dir` and hidden folders. Open documents use their editor text; others are read from disk.
- **Timing:** the workspace is checked into the env lazily, on the first workspace-wide request after an env rebuild, and reused until the next rebuild. No re-check per request.
- Results keep the current matching rule (same name, same definition target), now applied to every workspace file's tokens.
- Blocked by 01 so that fields declared in one file and used in another resolve to the same target everywhere.

## Verify

- `LevPose` from `levitation.tl:20` includes `cards.tl:572`.
- A `TealServerTest` case with two files, where one uses a global record declared in the other, and the second file is never opened.
- Saving a file then searching again reflects the saved text (env rebuild invalidates the workspace check).
- Rough timing on `picolo-rpg` with LÖVE definitions loaded, noted in Comments.

## Acceptance (every issue)

- `./gradlew test buildPlugin` passes, with `cyan build` reporting no errors or warnings.
- Existing `TealServerTest` cases are unchanged, or any change is justified in Comments.

## Comments

**2026-10-25: implemented, with two deviations from the timing decision (both stricter).**
- **A second env, not the shared one.** Checking every workspace file into the env the open documents are checked against would declare every file's globals there, hiding `unknown type X` diagnostics (and with them the missing-require quick fix) for files that forgot a require. `Workspace:scan()` checks the workspace in an env of its own: the open documents with their editor text, other files from disk, sorted by path.
- **Dropped on any text change, not only on rebuild.** The scan is discarded on an env rebuild (save, N edits) and also on open, change and close. Otherwise an unsaved edit to an open file after the scan would leave its positions stale, and its usages wouldn't match. The cost moves to the first Find Usages after an edit.
- `Workspace:files()` = `requires.tl_files` (now exported) minus `tlconfig.lua`'s `build_dir`. `Workspace.Config` gained `build_dir`.
- `features.references` resolves the target in the scan, then compares every same-named identifier in every scanned file.
- Verified on `picolo-rpg` (LÖVE definitions loaded): Find Usages on `LevPose` from `levitation.tl:20` returns 15 hits in 4 files, including `cards.tl:572`. The first search takes 0.24s, and later ones reuse the scan (~0s). `LevPose.lift` from line 25 now finds `card_play.tl`, `cards.tl` and `main.tl` uses.
- Three new `TealServerTest` cases (never-opened files, `build_dir` skipped; a field across files; unsaved edits and newly saved files). `start` takes a `prepare` hook that writes project files before `initialize`. Existing cases unchanged. `./gradlew test buildPlugin` passes (66 tests).
