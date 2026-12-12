import Codegen.Runtime
/-!
# The egui host runtime declaration (WG-6581, WG-6583)

`runtime/noema-host-egui` is a hand-written Rust crate on pinned egui, eframe and wgpu.  This is its declaration:
the crate's identity and pins, the targets it builds for and the host operations it implements, each with the
authority that must be granted.  `NoemaTests.HostTest` recomputes `sourceSha256` and `lockSha256` from the files
and refuses a declaration that does not match them.
-/
namespace Codegen.HostEgui


def text : Ty := .array (.uint 8)

def runtime : TrustedRuntime :=
  { id := "runtime.host-egui", crate := "noema-host-egui", version := "0.1.0",
    sourceSha256 := "b305c6c2aa61de5c2f21af5440238df1ca97d47772ab360bfcbc8bd08169b6b2",
    lockSha256 := "db39776fcb9786b4529f98eae769ff9c886fed86ff42d67f30e0a9af406a9375",
    pins :=
      [ { name := "eframe", version := "0.37.0", sha256 := "9c5642501a65ca657d05f00c643a5c14ff2346cb3818032bfe23d58e1f8e5f84" },
        { name := "egui", version := "0.37.0", sha256 := "bec9144f49b7a28b5f395d3147e325b4fe3e77ba686eac11d1bdf0a7da3f375f" },
        { name := "egui-wgpu", version := "0.37.0", sha256 := "0309cbe1febed48af5b974e4bcc424b35e9664863a4d402697147b57a488c864" },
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
        { name := "window.close", params := [], authority := "ui.window" } ] }

end Codegen.HostEgui
