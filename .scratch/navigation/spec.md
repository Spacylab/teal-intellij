# Spec: navigation across fields and files

Status: done (all issues resolved). Glossary in [CONTEXT.md](../../CONTEXT.md) (**field declaration**, **method body**, **workspace**).

## Problem

Two reports from real projects:

- `journal-rpg/src/journal/session.tl`: Cmd+click on `replyStrokes` in `function Session:replyStrokes` (line 159) goes to the record field on line 91, but lands on col 17 (the `function` type) instead of the name. From the field declaration on line 91, Cmd+click, Find Usages and definition all return nothing, so there is no way to get from a field declaration to its method body or its calls. (`Session` on line 27 works: definition resolves to itself, and LSP4IJ falls back to usages.)
- `picolo-rpg/src/engine/levitation.tl`: Find Usages on `global record LevPose` (line 20) lists only hits in `levitation.tl`, missing e.g. `cards.tl:572`. `features.references` only scans the current document.

## Goal

From a field declaration, a call or a method body, you can reach every usage and every method body of that field, in any file of the workspace.

## Decisions (settled, don't re-open)

- **Go to Definition on a field use lands on the field declaration's name** (`replyStrokes` at 91:3), for every field, function-typed or not. Calls (`self:replyStrokes(...)`) go to the field declaration, not the method body. A method body with no field declaration (`function M.f()` on `local M = {}`) stays its own definition, as today.
- **Find Usages lists method bodies alongside calls.** From the field declaration, a call or a method body, the list is the same.
- **Go to Implementation (`implementationProvider`) leads to the method bodies** of a function-typed field, from the field declaration, a call or a method body. It lists all of them when there are several (IntelliJ shows a chooser). On anything else (a record name, a local, a non-function field) it returns nothing.
- **Method body spellings:** `function R:f(...)`, `function R.f(...)`, and an assignment `R.f = function(...) end` (`love.mousepressed = function` in `journal-rpg/src/main.tl`).
- **Search reach: the whole workspace**, for both Find Usages and Go to Implementation: every `.tl` file under the root, `.d.tl` included, skipping `tlconfig.lua`'s `build_dir` and hidden folders (`.git`, `.scratch`, …). Open documents count with their editor text, other files as on disk.
- **Workspace check timing:** the workspace is type-checked lazily, on the first workspace-wide request, into an env of its own (so other files' globals never reach the open documents' diagnostics), and reused until any text it saw may have changed: an env rebuild, or an open, edit or close (amended by ticket 02). Measured cost: `picolo-rpg`, 60 files / ~10k lines, 0.12s and ~19 MB without the LÖVE definitions loaded; expect somewhat more with them.
- **Out of scope:** Go to Implementation from an interface to the records that implement it (`record X is I`). Possible later.

## Issues

1. [01: A field declaration resolves to itself](issues/01-field-declaration-resolution.md)
2. [02: Workspace-wide Find Usages](issues/02-workspace-wide-find-usages.md)
3. [03: Go to Implementation](issues/03-go-to-implementation.md) (blocked by 02)
