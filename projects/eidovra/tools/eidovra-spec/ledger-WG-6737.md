# Ledger WG-6737: translator gaps met by the `app.view` blocks

Closed in `translate.py` (fixtures: `python tools/eidovra-spec/translate.py selftest`; forms stated in `traceability/mechanical-forms.md` section 2, "Arrays and text in a block"):

- list literal outside `case`: `arrEmpty` then one `arrPush` per element, the element type from the expected array type or the first element;
- `array.concat`, `array.filter`, `array.any`, `array.all`: `std.array.*`; `array.fold`: `prim(arrFold)`; `array.sort(A, Before)` and `array.sort(A)`: a stable insertion sort built from `prim(arrFold)` and `std.array.insert_at` (no sort in the library);
- two-argument `array.tabulate(N, F)`: `std.array.tabulate` over `F` applied to the index narrowed to the parameter type of `F`;
- `str.slice(S, Off, Len)`: `prim(strSlice)`; `int.to_text`, `<width>.to_text`, `str.of_u64`: `prim(strOfInt)`.

Specification: `view.cat` is `array.concat`; `view.decimal` and `view.digit` are `int.to_text`; the 400 `Label(first byte, rest)` forms are `view.label("text")`, with `view.label(S) := Label(str.byte_at(S, 0), str.slice(S, 1, str.byte_len(S) - 1))`.

Still holes: `array.fold1`, `array.find`, `array.sum`, and a lambda as the function argument.
