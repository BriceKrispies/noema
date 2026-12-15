# Prose classification brief

You classify prose from the Eidovra application spec. Eidovra is a pixel-art editor. Its spec is markdown, with formal code blocks (`noema`, `formal`, `rust`, `test`) that a translator turns into code. Your input is ONLY the prose: the text outside code fences, split into items. Your job is to say what each item is, and whether its content is backed by something formal.

## Input

`batches/batch-NN.jsonl` (your number is in your task). Each line is one item:
`{"id": 123, "file": "spec/...", "line": 45, "hint": "paragraph|list|table", "text": "..."}`

Read it in parts with the Read tool (offset and limit, about 150 lines per part; lines can be long). Classify every item. Skip none.

## Output

Append to `out/batch-NN.tsv`, one line per item, tab-separated, exactly 5 fields:

`id <TAB> class <TAB> backing <TAB> formalizable <TAB> note`

Write each part's lines as you go, with a Bash heredoc that appends (`cat >> out/batch-NN.tsv <<'EOF' ... EOF`), so nothing is lost if you stop. When finished, append a final line `#DONE <number of items classified>`.

### class: pick ONE, the dominant content

- `behaviour`: states what the system does. A rule, an effect of a command, a state change, an error and when it happens, an algorithm step.
- `interaction`: a UI gesture and its effect. A click, drag, key, hover, menu row, shortcut, or what a control does when used.
- `constraint`: a limit, bound, invariant, required number, performance or budget figure, or ordering rule.
- `definition`: says what a term, type, field, value or id means. A glossary or field description.
- `criterion`: an acceptance or test statement written in prose (what must be true or measured to pass).
- `example`: a worked example, scenario walk-through or sample value.
- `rationale`: why: motivation, a trade-off, a rejected alternative, background, context.
- `layout`: visual or UI arrangement: positions, sizes, colours, a mockup description, what is shown where.
- `navigation`: pointers, cross-references, "see X", indexes, tables of contents, file maps, lists of related docs.
- `process`: meta about the spec itself: status, ownership, ledgers, open questions, TODOs, history, change logs, "not yet defined", review notes, task keys.
- `mapping`: a table or list that maps ids or names to other ids, commands, files or values (data, not explanation).

### backing: is the content of THIS item stated formally somewhere?

- `formal`: the item explicitly names the formal definition, block, AC id or command that encodes it (for example "`ws.pixel_edit.layer_click`", "AC-RAS-031.2", "the `noema` block below", "`cmd:selection.set`" together with the exact behaviour). Or it is only a restatement of an adjacent formal block.
- `partial`: it names some formal pieces, but states more than they cover (extra cases, conditions, modifiers, edge cases only in words).
- `none`: the content exists only as words here.
- `n/a`: classes where backing does not apply (`rationale`, `navigation`, `process`, most `example`).

### formalizable: could this item's content be written as a formal definition, table row or checkable criterion?

`yes`, `no` or `n/a` (the last for rationale, navigation and process).

### note

At most 12 words. REQUIRED when class is `behaviour`, `interaction`, `constraint` or `criterion` AND backing is `none` or `partial`: say what the uncovered claim is, for example "Ctrl-click toggles layer selection, Shift-click range: no formal route". Otherwise leave it empty (but keep the tab).

## Rules

- Judge from the item's own text (and its file name for context). Do not open other files.
- Be literal. Uncertain between two classes? Pick the one carrying the claim that matters most to someone building the app (`interaction` > `behaviour` > `constraint` > `criterion` > `definition` > the rest).
- No tabs or newlines inside the note.
- Classify every item, in input order.
- Don't edit any file except your own `out/batch-NN.tsv`. No other tools or programs. Don't run builds.
- Finish with one short report: the count of items, a count per class, a count per backing, and the 10 most important uncovered (`none`) `interaction`/`behaviour` claims you saw, each with its id and file.
