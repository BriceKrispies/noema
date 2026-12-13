# Pinned fonts (WG-6898)

`Ubuntu-B.ttf` is the bold face of `Font::Strong` (`ui::install_fonts`).  It is the Ubuntu Font Family, version 0.83, Bold.

- Source: Canonical's official archive, https://assets.ubuntu.com/v1/0cef8205-ubuntu-font-family-0.83.zip, linked from
  https://design.ubuntu.com/font (fetched 2026-12-13 over HTTPS).
- SHA-256 of the archive: `61a2b342526fd552f19fef438bb9211a8212de19ad96e32a1209c039f1d68ecf` (2,190,387 bytes).
- SHA-256 of `ubuntu-font-family-0.83/Ubuntu-B.ttf`: `c90e629e932f768909bdce1481ccd259d8aff1490a4bc1cf94d5413492317336` (333,612 bytes).
- Publisher digest: Canonical publishes none for this archive (the download page lists no checksum, and the family has no
  signed release), so the hash above is recorded, not compared against a publisher's.  Checked: the archive came from the
  official host over HTTPS; Windows Defender scanned the download with no detection; the archive is the one the official
  page links.  The licence is the Ubuntu Font Licence 1.0 (`LICENCE.txt`, copied from the archive), which allows
  redistribution and embedding with the licence text.
- The regular face the host draws is egui's bundled `Ubuntu-Light` (`epaint_default_fonts` 0.38); the bold face is the same family.
