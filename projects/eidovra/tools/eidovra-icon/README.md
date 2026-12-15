# Drawing an icon through Eidovra (WG-6784)

`draw_icon.py` lets an icon author (an agent) draw a 16 x 16 icon using Eidovra's own interface, and get the result
back as images and a mask.

The icon is never painted into a file directly. The tool does the following:
1. It opens a project with File > New project, then creates a sprite in it with File > New sprite.
2. It picks the tools on the tool strip.
3. It presses, drags and releases on the viewport canvas.

Each of those steps goes through Eidovra's commands:
- `cmd:project.new`, from the New project form;
- `cmd:document.create`, `cmd:document.activate` and `cmd:sprite.create`, from the New sprite form;
- `cmd:tool.select`;
- `cmd:draw.stroke` and `cmd:draw.fill`.

What comes back is what Eidovra composed and shows: the canvas node's pixels. The run is then replayed and must give
an identical transcript.

## What the author writes

An icon script is a text file with one action per line. Coordinates are sprite pixels, with `(0, 0)` at the top left.
`#` followed by a space (or the end of the line) starts a comment, so `#3C8DDE` stays a colour.

```text
size 16 16            # optional, first line; 16 x 16 when absent
rect 2 2 13 13        # Rectangle shape tool: outline from corner to corner
line 2 13 13 2        # Line tool: from the first pixel to the second
pencil 7 4 7 5 8 5    # Pencil: press on the first pixel, move through each following pixel, release on the last
fill 7 7              # Paint bucket at this pixel
swatch 15             # click palette swatch 15: it is the foreground colour of the actions after it
palette 3 #3C8DDE     # set palette entry 3 to this colour; click `swatch 3` after it to draw with it
```

How the actions behave:
- Each action uses the tool strip's tool of that name: Pencil is slot 7, Paint bucket 11, Line 13 and Rectangle 14.
  The Eraser is not offered yet: the first drawing slice defers it (ledger WG-6781-c).
- The tool's settings are the session defaults: 1 px brush, Simple ink, foreground colour black.
- `swatch N` clicks the palette panel's swatch of index N (id 21000 + N), which sends `cmd:color.set_foreground`
  with that palette entry. A new sprite's palette is the default of `spec/raster/palette.md` section 8.8, 16 greys:
  swatch N is (17N, 17N, 17N, 255). `palette N #RRGGBB` (or `#RRGGBBAA`) sets entry N through the app: it clicks swatch N, types the colour in the palette's Hex field
  (id 20101) and presses Enter, which sends `cmd:palette.edit`. The click also makes the entry's old colour the foreground,
  so click `swatch N` again before drawing with the new colour.
- For a button icon only the mask matters (alpha > 0), since the theme tints it; `icon.colours.txt` lists the
  colours the app drew, for colour icons.
- A pixel outside the sprite is refused before anything runs.

## How to run it

```sh
python tools/eidovra-icon/draw_icon.py my-icon.txt --app <noema-app.exe> --out <dir>
```

- `--app` is the `noema-app` executable of the Noema host built with Eidovra's emitted application. The coordinator
  names its path for the round.
- `--out` is a directory of your own; the tool overwrites the files listed below in it.
- The app runs under a memory cap (`--mem-gb`, default and maximum 6) and a wall limit (`--wall`, seconds).
- A run is an app run. On a shared machine it is a heavy step, so ask the coordinator before each run.

## What comes back (in `--out`)

| File | Contents |
|---|---|
| `icon.png` | the sprite at 1x: straight-alpha RGBA, as Eidovra composes it |
| `icon@8x.png` | the same image, each pixel drawn as an 8 x 8 block: look at this one |
| `icon.mask` | `w * h` bytes, row-major from the top left: `1` where alpha > 0, else `0`. This is the `bits` of a `std.ui.Mask` |
| `icon.mask.txt` | the mask as text, `#` for set and `.` for clear, one row per line |
| `host.script` | the input script the tool generated (widget ids only) |
| `run.trace`, `run.transcript` | the recorded input and the event/command/outcome transcript |
| `report.json` | exit codes, wall time, peak memory, the replay verdict, and the count of set pixels |

The tool prints the mask as text and exits with status 0 only when the replay is identical.

## How an author works with it

1. Write the icon script.
2. Run the tool.
3. Read `icon.mask.txt` and look at `icon@8x.png`.
4. Change the script and run it again.

A blind critic sees only `icon@8x.png` (and the icon's name).

The deliverable of an icon is its script together with the `icon.mask` that the script produced. The mask is the data
the tool strip draws as a 16 px `IconButton`, tinted by the theme.

## Limits of this version

- The pixels are read back from the canvas node at the end of the run (`noema-app record --canvas 60000:PNG`). Export
  through Eidovra's own `cmd:sheet.export` needs a binary file write, which `std.app` does not have yet; that is a
  follow-up task.
- Colour, other inks, brush sizes and symmetry are not offered. Single-colour masks do not need them.
