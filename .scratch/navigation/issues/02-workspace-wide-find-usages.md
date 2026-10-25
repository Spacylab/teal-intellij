Type: task
Status: ready-for-agent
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
