Type: task
Status: resolved

## What

Make a record's field declaration a first-class position for definition and Find Usages. See [spec.md](../spec.md). Everything stays within the current document here; workspace-wide reach is ticket 02.

Today (`features.tl`, `definition_at`):
- A use of a field (`Session:replyStrokes`, `pose.shadow`) resolves to the field's *type* position. For `replyStrokes: function(...)` that's col 17, not the name at col 3. For a field with no type position of its own (`dy: number`) it falls back to the record.
- The field name inside the record body (`replyStrokes` on `session.tl:91`) isn't a member access and isn't a variable, so `definition_at` returns nil, and so does `features.references`.

## Decisions (settled, don't re-open)

- Definition on a field use lands on the field declaration's name, for every field (function-typed or not).
- Definition on the field declaration's name resolves to itself, so LSP4IJ's Cmd+click shows usages, as it already does for `local record Session`.
- Find Usages from the field declaration, a call, or a method body returns the same list: the declaration (when requested), every method body, and every use.
- A method body with no field declaration (`function M.f()` on `local M = {}`) keeps resolving to itself.

## Verify

Against `journal-rpg/src/journal/session.tl` (driving the built `server.lua` over stdio with `textDocument/definition` and `textDocument/references` is quickest):
- Definition from 159:18 → 91:3. From 91:3 → 91:3.
- References from 91:3 (includeDeclaration) → 91:3, 159:18, 192:23, 217:29. The same from 192:23.
- A non-function field: `dy` in `picolo-rpg/src/engine/levitation.tl`'s `LevPose` resolves to its name, and its in-file uses are found from the declaration.
- Add `TealServerTest` cases for the record-field and method-body shapes above (a small fixture, not the user's projects).

## Acceptance (every issue)

- `./gradlew test buildPlugin` passes, with `cyan build` reporting no errors or warnings.
- Existing `TealServerTest` cases are unchanged, or any change is justified in Comments.

## Comments

**2026-10-25: implemented.**
- `lookup.field_declaration_owner` (is this identifier a `name: T` directly in a record/interface body?) walks back to the innermost block still open, and `lookup.field_declaration` finds a field's name in a record body, starting from where tl places the record type (the `record` keyword, or the `local`/`global` before it). Both read tokens only: inside a record body `end` closes nothing but record/interface/enum, and brackets rule out parameters and map keys.
- `definition_at` uses them: a field declaration's name resolves to itself, and a member use resolves to the field's name when the record body declares it, before falling back to the old type-position behavior (`function M.f()` on `local M = {}` is unchanged).
- `lookup.is_member_op` treated `draw: function(` as a method call (`a:b(`). It now requires an identifier after the `:`, since a method name can't be a keyword.
- Verified against `journal-rpg/src/journal/session.tl`: definition from 159:18 → 91:3, from 91:3 → itself; references from 91:3 → 91:3, 159:18, 192:23, 217:29. `picolo-rpg/src/engine/levitation.tl`: `Levitations.Entry.lift` (34) and `LevPose.lift` (25) stay separate. Six new `TealServerTest` cases; existing ones unchanged. `./gradlew test buildPlugin` passes (63 tests).
- Seen, not fixed (pre-existing, outside this ticket): a table constructor key (`{ lift = lift }`, levitation.tl:86) counts as a usage of the local `lift`, and constructor keys never count as usages of the record field they fill.
