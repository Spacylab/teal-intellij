Type: task
Status: ready-for-agent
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
