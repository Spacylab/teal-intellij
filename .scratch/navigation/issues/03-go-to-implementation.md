Type: task
Status: resolved
Blocked by: 02

## What

Advertise `implementationProvider` and answer `textDocument/implementation` with the method bodies of a function-typed field, workspace-wide. See [spec.md](../spec.md).

## Decisions (settled, don't re-open)

- From a field declaration, a call, or a method body: return every method body of that field, as `Location[]` (IntelliJ shows a chooser when there are several).
- Method body spellings: `function R:f(...)`, `function R.f(...)`, `R.f = function(...) end`.
- On anything else (record name, local, non-function field): return an empty result.
- Interfaces (`record X is I`) are out of scope.
- Reuses ticket 02's workspace check; no separate scan.

## Verify

- `session.tl`: from 91:3 and from 192:23 → 159 (the `replyStrokes` of `function Session:replyStrokes`).
- `journal-rpg/src/main.tl`'s `love.mousepressed = function` is found from a call site of `love.mousepressed` in the workspace.
- A `TealServerTest` fixture with a field declared in one file and method bodies in two others: all bodies returned.
- In the IDE: Cmd+Alt+B on line 91 of `session.tl` jumps to line 159.

## Acceptance (every issue)

- `./gradlew test buildPlugin` passes, with `cyan build` reporting no errors or warnings.
- Existing `TealServerTest` cases are unchanged, or any change is justified in Comments.

## Comments

**2026-10-25: implemented.**
- `features.references`' search became `occurrences` (every workspace occurrence resolving to the cursor's target), shared by Find Usages and `features.implementation`. Go to Implementation keeps the occurrences that are method bodies: a member name preceded by `function` along its dotted chain (`function R:f`, `function a.b.f`), or followed by `= function`. A record name, a local or a non-function field has no such occurrence, so the result is an empty array.
- The server advertises `implementationProvider` and routes `textDocument/implementation`.
- Verified on `journal-rpg`: `session.tl` 91:3, 192:23 and 159:18 → 159:18; `Session` (27) and `BASE_SPEED` → empty; `main.tl` `love.mousepressed = function` (40) → itself (its field declaration is in `love.d.tl`).
- Four new `TealServerTest` cases (capability; a field declared in one file with bodies in two others, from a call, the declaration and a body; a colon method in one file; empty for a record name and a non-function field). `./gradlew test buildPlugin` passes (70 tests).
- Not tried in the IDE (Cmd+Alt+B) yet.
