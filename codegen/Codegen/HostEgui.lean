import Codegen.Runtime
/-!
# The egui host runtime declaration (WG-6581, WG-6583, WG-6728)

`runtime/noema-host-egui` is a hand-written Rust crate on pinned egui, eframe and wgpu (egui 0.38).  This is its declaration:
the crate's identity and pins, the targets it builds for and the host operations it implements, each with the
authority that must be granted.  `NoemaTests.HostTest` recomputes `sourceSha256` and `lockSha256` from the files
and refuses a declaration that does not match them.
-/
namespace Codegen.HostEgui


def text : Ty := .array (.uint 8)

def runtime : TrustedRuntime :=
  { id := "runtime.host-egui", crate := "noema-host-egui", version := "0.1.0",
    sourceSha256 := "cd591f640b1d57a6a761df094e6d797e5c15356308bbc8eee0193fdd8dfc5845",
    lockSha256 := "9758388cc19ebbb0cec36cc74e962be559dd605ab7a163cde86d6984449db2f2",
    pins :=
      [ { name := "eframe", version := "0.38.0", sha256 := "3b97e2e4b2c3b6322927d71869d13046eccaf0e7c8dd6f41da503a4d5aca5278" },
        { name := "egui", version := "0.38.0", sha256 := "e31ec8afef9124ff0d878187fc02023e61af8823e328bbefd4a4c2b112ca438b" },
        { name := "egui-wgpu", version := "0.38.0", sha256 := "aa5855839e41b3c9728fe509daa35e0c4f765216d60f93eef9c5b48290eaf63e" },
        { name := "rfd", version := "0.18.0", sha256 := "c4b9d4857b10297ffb0f64cae711e983a7aeaee561848d56d429d3858bd8ed93" },
        { name := "wgpu", version := "30.0.2", sha256 := "146fc3d654250e6207921a66c87534c621bc886c70df83dcf466c1d66813810e" },
        { name := "winit", version := "0.30.13", sha256 := "a6755fa58a9f8350bd1e472d4c3fcc25f824ec358933bba33306d0b63df5978d" },
        { name := "wasm-bindgen", version := "0.2.130", sha256 := "a0181c14ddd6c7b8b0b0132a5f1ea2f32be0d893cd3ea97b6e3b28886b8a3d1c" } ],
    targets := ["native", "wasm32-unknown-unknown"],
    ops :=
      [ { name := "window.set_title", params := [("title", text)], authority := "ui.window" },
        { name := "clipboard.write", params := [("text", text)], authority := "ui.clipboard" },
        { name := "log.write", params := [("line", text)], authority := "log.write" },
        { name := "storage.write", params := [("key", text), ("contents", text)], authority := "storage.write" },
        { name := "store.append", params := [("id", .uint 64), ("entry", text)], authority := "storage.write" },
        { name := "timer.wake_at", params := [("at", .uint 64)], authority := "timer" },
        { name := "timer.cancel", params := [], authority := "timer" },
        { name := "window.close", params := [], authority := "ui.window" },
        { name := "open_url", params := [("url", text)], authority := "app.open_url" },
        { name := "pick_file", params := [("id", .uint 64), ("title", text)], authority := "app.pick_file" },
        { name := "write_file", params := [("id", .uint 64), ("path", text), ("contents", text)], authority := "app.write_file" },
        { name := "surface.alloc", params := [("id", .uint 32), ("w", .uint 32), ("h", .uint 32), ("fill", .uint 32)], authority := "ui.surface" },
        { name := "surface.patch", params := [("id", .uint 32), ("x", .uint 32), ("y", .uint 32), ("w", .uint 32), ("h", .uint 32),
                                              ("pixels", .array (.uint 32))], authority := "ui.surface" },
        { name := "surface.fill", params := [("id", .uint 32), ("x", .uint 32), ("y", .uint 32), ("w", .uint 32), ("h", .uint 32),
                                             ("color", .uint 32)], authority := "ui.surface" },
        { name := "surface.free", params := [("id", .uint 32)], authority := "ui.surface" } ] }

end Codegen.HostEgui
