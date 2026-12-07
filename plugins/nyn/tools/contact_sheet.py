"""Composes the PNGs of a `nemora_render --stills` run into a labelled contact sheet.

    python contact_sheet.py <dir with still_<frame>.png> <out.png> [columns]

Each tile is labelled with the frame index of its key (the number in the file name). WG-6010.
"""
import glob, os, re, sys
from PIL import Image, ImageDraw, ImageFont

if len(sys.argv) < 3:
    sys.exit(__doc__)
src, out = sys.argv[1], sys.argv[2]
cols = int(sys.argv[3]) if len(sys.argv) > 3 else 4
shots = sorted(glob.glob(os.path.join(src, "still_*.png")))
if not shots:
    sys.exit("no still_*.png in " + src)
TW, TH, LABEL = 800, 450, 30
rows = (len(shots) + cols - 1) // cols
sheet = Image.new("RGB", (cols * TW, rows * (TH + LABEL)), (18, 18, 18))
draw = ImageDraw.Draw(sheet)
try:
    font = ImageFont.truetype("arial.ttf", 20)
except OSError:
    font = ImageFont.load_default()
for i, path in enumerate(shots):
    r, c = divmod(i, cols)
    x, y = c * TW, r * (TH + LABEL)
    img = Image.open(path).convert("RGB").resize((TW, TH), Image.LANCZOS)
    sheet.paste(img, (x, y + LABEL))
    frame = int(re.search(r"still_(\d+)", os.path.basename(path)).group(1))
    draw.text((x + 8, y + 4), "key %d (frame %d)" % (i, frame), fill=(235, 235, 235), font=font)
sheet.save(out)
print(out, sheet.size, len(shots), "stills")
