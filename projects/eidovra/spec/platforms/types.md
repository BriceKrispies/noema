# Platform types

Owner: PLAT. Index: [index.md](index.md). These are the types PLAT owns (contracts §9.2 row PLAT-adjacent "effect payloads", `_interfaces.md`). Other areas reference them by name. Errors are in [errors.md](errors.md).

Placement: every type of this file is defined in the core crate `eidovra-platform-model` (crate-graph §2.1, ADR-0107). The core names these types in effect payloads, job inputs and outputs, and notification routes, so the placement rule of rulings-r1 R1.1 puts them in a core crate. The Rust blocks below are the shape of the code that Noema emits for that crate (ADR-0015). The trusted runtime (`eidovra-platform-native`, `eidovra-platform-web`, `eidovra-app-*`) implements the adapters and holds no type of this file's core contract beyond what it passes in.

Common rules for every type here:

- Every type is plain data: `Clone`, `Debug`, `PartialEq`, and serde-serializable through the canonical encoding (ADR-0006) and JSON (ADR-0202). Floating-point fields are `f64` (contracts §10) and are finite (NaN and infinity are rejected by the constructor or by `validate`).
- No type contains a path, a file descriptor, a DOM object or a platform handle. Handles and paths exist only inside adapters, keyed by tokens (native-host §5.3, browser-host §6.1).
- Every byte buffer is `Arc<[u8]>` so that effects can be cloned without copying. The exception is `WorkerMessage` and `WorkerInput` (§7): worker bytes are transferred to the receiving thread, not shared, so they are `Vec<u8>` and move by transfer.
- Every `validate` and constructor in this file returns `Result<_, PlatformError>` (errors.md §1). Its refusal is the code and the details named in the rule, and it runs before any platform call.

## 1. Clipboard

### type:ClipboardKind

- **Owner:** PLAT

```rust
pub enum ClipboardKind { Text, Image, Html }
```

### type:ClipboardRequest

- **Owner:** PLAT

```rust
pub enum ClipboardRequest {
    Read(ClipboardKind),           // result: ClipboardOutput; Html is not readable (see errors)
    WriteText(String),             // UTF-8, at most 1,048,576 bytes; no output
    WriteImage(ClipboardImage),    // no output; validated by ClipboardImage::validate
    WriteHtml { html: String, plain: String }, // both UTF-8, each at most 1,048,576 bytes; no output
}

impl ClipboardRequest {
    /// Pure validation, run before any platform call. For WriteText and WriteHtml each text longer than
    /// 1,048,576 bytes returns err:platform.value_too_large (field "clipboard_text", limit 1048576). For
    /// WriteImage it returns the result of ClipboardImage::validate.
    pub fn validate(&self) -> Result<(), PlatformError>;
    /// true exactly for Read; the egress check of security/grants.md section 4.1 uses it.
    pub fn reads_clipboard(&self) -> bool;
}
```

**Read and write variants.** `ClipboardRequest::Read(ClipboardKind)` is the only variant that reads the clipboard. It is the variant that the effect egress check of `security/grants.md` §4.1 step 2 names: an `Effect::Clipboard(ClipboardRequest::Read(_))` requires `host.user`. `WriteText`, `WriteImage` and `WriteHtml` only write, deliver no output (ADR-0920 §1), and need no `host.user`. The classification is a pure function of the variant, `ClipboardRequest::reads_clipboard(&self) -> bool`, which is `true` exactly for `Read` (AC-PLAT-036.3).

`WriteHtml` on the browser writes `text/html` and `text/plain` in one `ClipboardItem`. On native, arboard's `set_html` writes both with the plain alternative (technology-baseline §3.5).

### type:ClipboardPayload

- **Owner:** PLAT

```rust
pub enum ClipboardPayload { Text(String), Image(ClipboardImage), Html { html: String, plain: String } }
```

Reserved for the adapter's internal write path; the core constructs `ClipboardRequest` directly.

### type:ClipboardImage

- **Owner:** PLAT

```rust
pub struct ClipboardImage {
    pub width: u32,
    pub height: u32,
    pub rgba: Arc<[u8]>,   // straight-alpha RGBA8, row-major, top row first, length = 4 * width * height
}

impl ClipboardImage {
    /// Pure validation. Returns the error of §4 limits.
    pub fn validate(&self) -> Result<(), PlatformError>;
}
```

`validate` rules, in order:

1. `width >= 1` and `height >= 1`, else `err:platform.clipboard_format_unsupported`.
2. `width <= 4096` and `height <= 4096`, else `err:platform.clipboard_image_too_large`.
3. `rgba.len() == 4 * width as usize * height as usize`, else `err:platform.clipboard_format_unsupported`.

The arithmetic in rule 3 is performed in `u64` and cannot overflow for the bounds of rule 2.

### type:ClipboardOutput

- **Owner:** PLAT

```rust
pub enum ClipboardOutput {
    Text(String),
    Image(ClipboardImage),
    Html { html: String, plain: String },   // not produced in version 1; reserved for a readable HTML source
}
```

Read of `Html` returns `err:platform.clipboard_format_unsupported` in version 1 (the `Html` output variant is defined so the enum shape is stable).

Write requests deliver no output. `ClipboardOutput` has no write variant, and `ClipboardAdapter::start` delivers nothing for `WriteText`, `WriteImage` and `WriteHtml` (boundary-adapters §3.2). This is the rule of effects-jobs §1.1 (`expects_result` is false for `ClipboardWrite`) and ADR-0126. A refused write returns its `err:platform.*` code as the `Err` of `start`, and the runtime logs it as an `Effect::Log` record (boundary-adapters §2.1).

## 2. Files

### type:FileToken

- **Owner:** PLAT

```rust
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub struct FileToken(pub u64);   // unique per adapter instance, never reused in a session
```

`FileToken` is a key of `StoreLocation::BrowserHandle` and of `StoreLocation::Native` (persistence/store-api.md §2, `type:StoreLocation`), which derives `Clone, Debug, PartialEq, Eq, PartialOrd, Ord, Hash`; the derives above are the set that makes that enum derivable. A token is valid for one session only: a token issued in one session is never issued again in a later session, and the host issues new tokens for stores it lists at start (native-host §10.1).

### type:FileRef

- **Owner:** PLAT

```rust
pub struct FileRef {
    pub display_name: SmolStr,   // file name only, at most 255 bytes, no separators
    pub token: FileToken,
}

impl FileRef {
    /// Returns err:platform.value_too_large (field "display_name", limit 255) when the name is longer than
    /// 255 bytes, and err:platform.value_invalid (field "display_name", reason "separator") when it contains
    /// '/' or '\'.
    pub fn new(display_name: SmolStr, token: FileToken) -> Result<FileRef, PlatformError>;
}
```

`display_name` is the file name without its folder. The folder and the path never appear in a `FileRef` (native-host §5.3). An adapter that receives a longer platform name refuses the pick with the same error.

### type:FileFilter

- **Owner:** PLAT

```rust
pub struct FileFilter {
    pub label: String,              // shown in the dialog, at most 64 bytes
    pub extensions: Vec<SmolStr>,   // lower-case, without dot, each matching [a-z0-9]{1,16}
}
```

### type:FilePurpose

- **Owner:** PLAT

```rust
pub enum FilePurpose { ProjectFile, ImageImport, PaletteImport, SpriteImport, ExportImage, ExportSheet, ExportPackage }
```

`FilePurpose` selects default filters and the size limit only. It does not change the bytes.

### type:FilePickRequest

- **Owner:** PLAT

```rust
pub enum FilePickRequest {
    Open { purpose: FilePurpose, filters: Vec<FileFilter> },
    Save { purpose: FilePurpose, suggested_name: SmolStr, filters: Vec<FileFilter>, bytes: Arc<[u8]> },
    PickDirectory { purpose: FilePurpose },   // result: FilePickOutput::Directory; used as the destination of FileWriteRequest
}

impl FilePickRequest {
    /// Pure validation, run before any dialog opens. A filter list of more than 16 filters, or a filter
    /// with more than 16 extensions, returns err:platform.value_too_large (field "file_filter", limit 16).
    /// A label longer than 64 bytes returns err:platform.value_too_large (field "label", limit 64). An
    /// extension that does not match [a-z0-9]{1,16} returns err:platform.value_invalid (field "extension").
    /// A Save whose bytes exceed 536,870,912 returns err:platform.file_too_large.
    pub fn validate(&self) -> Result<(), PlatformError>;
}
```

The request is an effect (`Effect::PickFile`, ARCH). `bytes` in `Save` are the complete encoded file, at most 512 MiB. `PickDirectory` opens a folder dialog (native: `rfd` folder dialog; browser: `showDirectoryPicker()` when present, otherwise `err:platform.directory_pick_unsupported`). The chosen folder is returned as a `FileToken` whose `display_name` is the folder name.

Size checks for `Open`: the size of a chosen file is unknown before the dialog returns. After the pick and before any byte is read, the adapter reads the file's size from metadata (`std::fs::metadata(path).len()` on native hosts, `File.size` on the browser, without reading content). A size above 536,870,912 bytes returns `err:platform.file_too_large` and no byte is read (AC-PLAT-009.2).

### type:FilePickOutput

- **Owner:** PLAT

```rust
pub enum FilePickOutput {
    Opened { file: FileRef, bytes: Arc<[u8]> },   // bytes at most 512 MiB
    Saved { file: FileRef },
    Cancelled,
    Directory { folder: FileRef },                 // result of FilePickRequest::PickDirectory
}
```

`Cancelled` is a successful output, not an error (the user closed the dialog). `Saved` on the download path reports `display_name` as the suggested name and the token of the download.

### type:FileWriteRequest

- **Owner:** PLAT

```rust
pub struct FileWriteRequest {
    pub destination: FileToken,        // a folder token from FilePickOutput::Directory, or a headless destination (native-host §1)
    pub overwrite: bool,               // false: refuse when the final name exists (compile-pipeline §8)
    pub files: Vec<FileWriteEntry>,    // in package order; the adapter writes in this order
}

pub struct FileWriteEntry {
    pub relative_path: SmolStr,        // '/'-separated, relative to the destination folder
    pub bytes: Arc<[u8]>,              // the complete file
    pub sha256: [u8; 32],              // SHA-256 (FIPS 180-4, sha2 pin) of bytes
}

impl FileWriteRequest {
    /// Pure validation, run before any platform call. Returns the error of the rules below.
    pub fn validate(&self) -> Result<(), PlatformError>;
}
```

The request is the payload of `Effect::WriteFiles` (ARCH; contracts §5; rulings-r1 R2.6). It is the PLAT half of the write protocol of `export/compile-pipeline.md` §8, which EXP owns: the protocol decides the staging folder, the verification and the rename order, and PLAT supplies the file and folder operations of [boundary-adapters.md](boundary-adapters.md) §3.3 and [native-host.md](native-host.md) §5.4. `validate` rules, in order. A violation of any rule refuses the whole request: no entry is written.

1. Every `relative_path` is non-empty, at most 1024 bytes, contains no `\`, no leading `/`, no drive letter, and no `.` or `..` component, and every component is at most 255 bytes. A violation returns `err:platform.file_write_failed` with reason "path invalid".
2. No two entries have the same `relative_path`, else `err:platform.file_write_failed` with reason "duplicate path".
3. The sum of the byte lengths is at most 536,870,912 (512 MiB), else `err:platform.file_too_large`.
4. Each `sha256` equals the SHA-256 (FIPS 180-4) of its `bytes`, computed by `validate` with the `sha2` pin of technology-baseline §2.2 (the allow-list row for `eidovra-platform-model` is ADR-0922). A mismatch returns `err:platform.file_write_failed` with reason "sha256 mismatch" and names no entry in the reason. Because the check runs before the first write, a bad entry blocks the whole package.

The adapter computes no digest. After each file is written it reads the file back and compares the bytes read back with the entry's `bytes`; equal bytes have the digest `sha256` already verified by rule 4. A difference returns `err:platform.file_write_failed` with reason "read back mismatch" (AC-PLAT-034.2). The EXP protocol then removes the staging folder, so no final name is left.

### type:FileWriteOutput

- **Owner:** PLAT

```rust
pub struct FileWriteOutput {
    pub files_written: u32,
    pub bytes_written: u64,
    pub atomic: bool,                  // true when the native protocol of §8 of compile-pipeline ran
    pub files: Vec<FileWriteRecord>,   // in the order of the request
}

pub struct FileWriteRecord {
    pub relative_path: SmolStr,
    pub bytes_written: u64,
    pub sha256: [u8; 32],              // the request's digest (rule 4 of FileWriteRequest::validate), whose bytes were read back equal
}
```

`FileWriteOutput` is `EffectOutput::WriteFiles` (effects-jobs §2). `atomic` is set by the adapter that ran the protocol: `true` on the native host, `false` in the browser, where the protocol is per file and reports `err:export.write_partial` through EXP.

### type:WindowPixelRequest

- **Owner:** PLAT

```rust
/// Read one pixel of the last frame the application presented in its own window (ADR-1273). Reveals nothing the application does not already draw; needs no capability.
pub struct WindowPixelRequest { pub x: u32, pub y: u32 }          // physical pixels of the presented frame, origin top-left

pub enum WindowPixelOutput { Sampled(Rgba8), OutOfFrame }          // OutOfFrame when x or y is outside the frame; alpha is always 255
```

### type:DesktopPixelRequest

- **Owner:** PLAT

```rust
/// One interactive pick of a desktop pixel outside the application window (ADR-1273). Native hosts only; the user's click is the grant. The effect is issued only when `CAP-PLAT-DESKTOP-PICK` is `Available` and the preference `color.pick_desktop` is on (`parity-gaps/colour-ui.md` section 9); a host that cannot satisfy it fails the effect with `err:platform.capability_unavailable`.
pub struct DesktopPixelRequest {}

pub enum DesktopPixelOutput { Sampled(Rgba8), Cancelled }           // Cancelled by Escape or a second press of the pick button; alpha is always 255
```

### type:FileDropEvent

- **Owner:** PLAT

```rust
/// A drop of files from the operating system or the browser onto the application window. An event, not an effect: the user's gesture is the grant, as for `FilePickRequest::Open`.
pub struct FileDropEvent {
    pub files: Vec<DroppedFile>,           // 0 to 16 entries, in the drop order of the host
    pub omitted: u32,                      // files beyond the first 16, not read
    pub rejected: Vec<DropRejection>,      // files of the first 16 that were not read
    pub pos: (f64, f64),                   // logical points of the drop; finite, checked as PointerSample
    pub time_us: u64,                      // as PointerSample.time_us
}

pub struct DroppedFile {
    pub file: FileRef,                     // display name only, never a path (native-host §5.3)
    pub bytes: Arc<[u8]>,                  // at most 536,870,912 bytes
}

pub struct DropRejection { pub display_name: SmolStr, pub reason: DropRejectReason }
pub enum DropRejectReason { TooLarge, Unreadable, Directory }
```

A drop is a user pick (owner decision of 2026-12-12, as recommended): the adapter reads each dropped file exactly as it reads the file of `FilePickRequest::Open` (the size check on metadata first, `err:platform.file_too_large` as `TooLarge`, no byte read for a file above the limit) and reports it as a `DroppedFile`; a directory is `Directory`, a file that cannot be read is `Unreadable`. Native: winit `DroppedFile` events of one gesture are gathered into one event; browser: the `drop` event's `DataTransfer.files`, after `preventDefault` of `dragover` and `drop` so the page does not navigate. A non-finite `pos` drops the event as for a `PointerSample`. The boundary stages each `bytes` as a blob of the store (`contracts.md` §5, the same staging as the result of a pick) and gives the UI the `ContentHash`es in drop order; the core never sees a path or a `FileToken` of a drop. Each file is then used exactly once, by the UI's command (`parity-gaps/frame-layer-tag-commands.md` §6 rule 9).

## 3. External targets

### type:ExternalTarget

- **Owner:** PLAT

```rust
pub enum ExternalTarget {
    Url(SmolStr),             // https:// or mailto: only; at most 2048 bytes
    RevealFile(FileToken),    // native only: reveal the file behind a token in its folder
}

impl ExternalTarget {
    /// A Url longer than 2048 bytes returns err:platform.value_too_large (field "url", limit 2048). A Url
    /// whose scheme is not https or mailto returns err:platform.open_external_refused.
    pub fn validate(&self) -> Result<(), PlatformError>;
}
```

The adapter calls `validate` before any platform call. A target outside the allow-list returns `err:platform.open_external_refused` (native-host §5.2, browser-host §9.4).

## 4. Notifications

Version 1 delivers every notification in the in-app notification area only (native-host §8). The notification effect carries the UI type `type:Notification` (frontend/application-shell/types.md) unchanged, and `NotifyAdapter` takes that value (boundary-adapters §3.5). No `NotificationDelivery` and no route exist in the platform. The UI renders `message`, `detail` and `action` from the state. The adapter makes no platform call for a notification and never fails, so no field length is checked by PLAT: the UI bounds `message` (1 to 512 bytes) and `detail` (at most 2048 bytes).

## 5. Pointer sources and pressure

### type:PointerDeviceId

- **Owner:** PLAT

```rust
pub struct PointerDeviceId(pub u32);   // assigned by the host per device, session-scoped
```

### type:PointerKind

- **Owner:** PLAT

```rust
pub enum PointerKind { Mouse, Touch, Pen, Trackpad }
```

### type:PressureSource

- **Owner:** PLAT

```rust
pub enum PressureSource {
    WinitTouchForce,        // reserved: produced by no version 1 code (ADR-0916 replaced the Windows source)
    PlatformAdapter,        // reserved: produced by no version 1 code (ADR-0910)
    BrowserPointerEvent,    // PointerEvent.pressure with pointerType "pen" (ADR-0916)
    NoPressure,             // mouse and trackpad: the device has no pressure concept (ADR-0920 §2)
    Fallback,               // constant 1.0 because no source is available: every touch contact, and a pen whose host has no binding (ADR-0920 §2)
    WindowsPointerPen,      // Windows: GetPointerPenInfo pressure / 1024 from WM_POINTER (ADR-0916)
    MacOsTabletPoint,       // macOS: NSEvent.pressure of a tablet point (ADR-0916)
    X11Xinput2,             // Linux X11: XInput2 pressure valuator mapped by native-host §4.3 (ADR-0916, ADR-0920 §3)
    WaylandTabletV2,        // Linux Wayland: zwp_tablet_v2 pressure (ADR-0916)
}
```

### type:TiltSource

- **Owner:** PLAT

```rust
pub enum TiltSource {
    BrowserPointerEvent,    // PointerEvent.tiltX and tiltY, pointerType "pen" (ADR-0916)
    WindowsPointerPen,      // GetPointerPenInfo tiltX and tiltY (ADR-0916)
    MacOsTabletPoint,       // NSEvent.tilt scaled to degrees (ADR-0916)
    X11Xinput2,             // XInput2 tilt valuators mapped by native-host §4.3 (ADR-0916, ADR-0920 §3)
    WaylandTabletV2,        // zwp_tablet_v2 tilt (ADR-0916)
    NoTilt,                 // mouse, trackpad and touch contacts: no tilt is reported and the sample tilt is (0.0, 0.0)
    Fallback,               // pen with no tilt source: tilt (0.0, 0.0); the capability is Degraded
}
```

### type:PointerPhase

- **Owner:** PLAT

```rust
pub enum PointerPhase { Down, Move, Up, Cancel }
```

The mapping of host events to phases is native-host §4.4 and browser-host §8.1. A stroke starts at `Down` and ends at `Up` or `Cancel`; the UI owner maps phases to stroke commands.

### type:PointerAuxEvent

- **Owner:** PLAT

```rust
pub enum AuxButton { Back, Forward }   // the X1 and X2 mouse buttons

pub struct PointerAuxEvent {
    pub device: PointerDeviceId,
    pub button: AuxButton,
    pub phase: PointerPhase,           // Down or Up only
    pub pos: (f64, f64),               // logical points; finite, checked as PointerSample
    pub time_us: u64,                  // as PointerSample.time_us
}
```

The event carries the two mouse buttons that are not drawing buttons, so `PointerSample` is unchanged. Native: winit `MouseInput` with `MouseButton::Back` or `MouseButton::Forward` (native-host §4.4). Browser: `pointerdown` and `pointerup` with `PointerEvent.button` 3 (Back) or 4 (Forward), the default action of which, the history navigation, is cancelled (browser-host §8.1). The keymap binds them as the chord keys `MouseBack` and `MouseForward` (`editor/pixel-editor/parity-gaps/input-run-command.md` §5); the capability is `CAP-PLAT-POINTER-AUX`. A non-finite `pos` drops the event with an `Effect::Log` as for a `PointerSample`.

### type:PointerSourceInfo

- **Owner:** PLAT

```rust
pub struct PointerSourceInfo {
    pub device: PointerDeviceId,
    pub kind: PointerKind,
    pub pressure: PressureSource,
    pub tilt: TiltSource,
    pub state: CapabilityState,     // Available when the device's own source supplies pressure; Degraded for Fallback (touch, and a pen without a binding)
}
```

### type:PointerSample

- **Owner:** PLAT

```rust
pub struct PointerSample {
    pub device: PointerDeviceId,
    pub phase: PointerPhase,
    pub pos: (f64, f64),           // logical points (x, y); finite
    pub pressure: f64,             // in [0.0, 1.0]
    pub source: PressureSource,    // source of pressure
    pub tilt: (f64, f64),          // degrees (x, y), each in [-90.0, 90.0]; (0.0, 0.0) when no tilt is reported
    pub eraser: bool,              // true while the eraser end of a pen is in contact; false for every other device
    pub time_us: u64,              // host event time in microseconds on the host pointer clock (ADR-0920 §5)
}

impl PointerSample {
    /// Returns None when pos.0 or pos.1 is not finite: the adapter then drops the sample and emits
    /// Effect::Log (contracts §10.4). Otherwise the pressure is clamped to [0, 1]; a NaN or infinite
    /// pressure becomes 1.0 and sets source to Fallback. Each tilt component is clamped to [-90, 90];
    /// if either tilt component is not finite, tilt becomes (0.0, 0.0). time_us is stored as given;
    /// the order of time_us values is checked by the consumer (ASE, DEF-ASE-R7-873).
    pub fn new(
        device: PointerDeviceId,
        phase: PointerPhase,
        pos: (f64, f64),
        pressure: f64,
        source: PressureSource,
        tilt: (f64, f64),
        eraser: bool,
        time_us: u64,
    ) -> Option<PointerSample>;
}
```

### type:ContactInfo

- **Owner:** PLAT

Contact geometry of a touch or pen sample, a sibling of `PointerSample` (WG-6849 request of the editing slice, row 19, applied 2026-12-12; the adapter emits one beside every `PointerSample` whose device kind is `Touch` or `Pen`, with the same `device` and `time_us`). `PointerSample` and its constructor are unchanged.

```rust
pub struct ContactInfo {
    pub device: PointerDeviceId,
    pub contact: u32,              // stable from the `Down` to the `Up` or `Cancel` of one contact; never reused while another contact with that id is live
    pub radius_px: f64,            // reported contact radius in logical points, finite, clamped to [0.0, 1024.0]; 0.0 when the device reports none (the palm rule of `editor/non-destructive/pt-input.md` §4 is then off)
    pub pen_in_proximity: bool,    // true while a pen of the same host is in hover range; false when the host reports no proximity
    pub time_us: u64,
}
```

Native: Windows pointer info (`ptContactArea`, pen proximity from `POINTER_FLAG_INRANGE`), other hosts report `0.0` and `false` unless winit supplies the data. Browser: `PointerEvent.width` and `height` give `radius_px = max(width, height) / 2` in CSS px (logical points) and `pointerType == "pen"` events set proximity for touch events of the same page. A non-finite `radius_px` becomes `0.0`. The platform interface of `editor/non-destructive/pt-input.md` §2 (`TouchEvent.radius_px`, `pen_in_proximity`) is this record joined to its sample.

### type:PinchInput

- **Owner:** PLAT

```rust
pub struct PinchInput {
    pub pos: (f64, f64),   // logical points; finite, checked as PointerSample
    pub delta: f64,        // multiplicative zoom step, finite and greater than 0; 1.0 means no change
}

impl PinchInput {
    pub fn new(pos: (f64, f64), delta: f64) -> Option<PinchInput>; // None when pos or delta is not finite or delta <= 0
}
```

Native: produced from winit's touchpad magnify gesture (native-host §4.2, not verified per OS in this session; TEST-PLAT-006 records it). Browser: produced from Safari `gesturechange` (`event.scale`, delta = scale of that event relative to the previous one); on other browsers pinch is delivered as `wheel` with `ctrlKey` and the capability `CAP-PLAT-PINCH` uses `Fallback` (browser-host §8.3).

Positions are a plain `(f64, f64)` pair at the boundary; GEO's `Vec2` is not used there. `PointerSample` is data, produced at the boundary and converted by the UI into commands; it is the only pointer sample type of the application (rulings-r1 R5.5). Per ADR-0916 and ADR-0920 §2, a sample with `PressureSource::Fallback` keeps `pressure == 1.0`, and a sample with `TiltSource::Fallback` or `NoTilt` has `tilt == (0.0, 0.0)`.

## 6. Capabilities

### type:CapabilityState

- **Owner:** PLAT

```rust
pub enum CapabilityState { Pending, Available, Degraded, Unavailable }
```

### type:CapabilityHandling

- **Owner:** PLAT

```rust
pub enum CapabilityHandling { Fallback, Degraded, Redirect, HostRequired, Refuse }
```

Definitions: capability-matrix §1.

### type:CapabilityId

- **Owner:** PLAT

```rust
pub struct CapabilityId(SmolStr);   // one of the row IDs of capability-matrix §3, e.g. "CAP-PLAT-PEN"
```

Validation: the text matches `CAP-PLAT-[A-Z0-9]+(-[A-Z0-9]+)*` and equals one row ID of capability-matrix §3. Construction from text that fails validation returns `err:platform.value_invalid` with field "capability_id" and reason "not a row ID" (errors.md). The type is owned and serde-serializable so that reports round-trip through JSON (ADR-0104 reason; TEST-PLAT-028 includes a round-trip test per row ID).

### type:CapabilityEntry

- **Owner:** PLAT

```rust
pub struct CapabilityEntry {
    pub id: CapabilityId,
    pub state: CapabilityState,
    pub handling: Option<CapabilityHandling>,   // required when state is Degraded or Unavailable
    pub reason: SmolStr,                        // English, at most 128 bytes; empty when Available
}
```

### type:CapabilityReport

- **Owner:** PLAT

```rust
pub struct CapabilityReport {
    pub profile: PlatformProfile,
    pub build_id: [u8; 32],                 // BLAKE3 of the canonical build manifest minus build_id, build-packaging §8; delivered by provenance of build-packaging §8.1
    pub gpu_backend: GpuBackendName,
    pub gpu_adapter: GpuAdapterKind,        // Software when the adapter is a fallback adapter (ADR-0917)
    pub entries: Vec<CapabilityEntry>,      // ordered by CapabilityId
}

pub enum PlatformProfile { NativeWindows, NativeMacOs, NativeLinux, Browser, Headless }

pub enum GpuBackendName { Dx12, Vulkan, Metal, Gl, WebGpu, None }

pub enum GpuAdapterKind { Hardware, Software, None }
```

Invariant: `entries` contains each row ID of capability-matrix §3 exactly once, and every entry with `Degraded` or `Unavailable` has a `handling` (INV-PLAT-002). `gpu_adapter` is `None` exactly when `gpu_backend` is `None`. The report and the adapter `GpuLimits` (REN) reach the core together in the start-up input of the runtime (ADR-0920 §10; DEF-ARCH-R7-871).

## 7. Workers

### type:WorkerMessage

- **Owner:** PLAT

```rust
pub enum WorkerMessage {
    Ready { protocol: u32, build_id: [u8; 32] },
    Run { job: u64, kind: JobKindTag, input: WorkerInput, step_budget: u32 },
    Progress { job: u64, done: u32, total: u32 },
    Done { job: u64, output: Vec<u8> },
    Failed { job: u64, code: ErrorCode },
    Cancel { job: u64 },
    Cache { hash: ContentHash, bytes: Vec<u8> },
    StoreRun { request: u64, bytes: Vec<u8> },    // store worker only: canonical encoding of PER's StoreRequest
    StoreDone { request: u64, bytes: Vec<u8> },   // store worker only: canonical encoding of PER's StoreOutput
    StoreFailed { request: u64, code: ErrorCode }, // store worker only
}

pub enum WorkerInput { Bytes(Vec<u8>), Cached(ContentHash) }

pub struct JobKindTag(pub u16);   // the ARCH JobKind discriminant, stable (ARCH owns the table)
```

Cache rules (browser-host §7.2 owns the eviction rule; AC-PLAT-014.9 verifies it). `Cache` is the only message that inserts into a worker's cache. `Run` with `Cached(hash)` touches the entry. `Run` with `Bytes` never inserts. A `Run` with `Cached(hash)` for a hash the worker does not hold returns `Failed` with `err:platform.cache_miss`, `details { "hash": hex }`.

Rules: `protocol` is `1` (browser-host §7.3; the store variants are appended to protocol 1 because a pool and its workers always come from one bundle, AC-PLAT-014.2). `step_budget` is between 1 and 1024, default 16. The pool's `Run` constructor refuses a value outside that range with `err:platform.value_invalid` (field "step_budget") before posting (AC-PLAT-035.2). Each `Vec<u8>` is transferred (not copied) and its length is at most 128 MiB; a larger message returns `err:platform.message_too_large` on the sender side before posting. The message is encoded with the canonical encoding of ADR-0006 on both ends. A message that fails decoding, or whose variant belongs to the other role (job messages to the store worker, store messages to a job worker), returns `err:platform.message_decode_failed` (browser-host §7.4; browser-store-worker.md §4). The store variants carry the canonical bytes of PER's types: PLAT transfers those bytes and does not interpret them (browser-store-worker.md §3).

### type:WorkerPoolConfig

- **Owner:** PLAT

```rust
pub struct WorkerPoolConfig {
    pub count: u8,            // 1..=4 in the browser, 1..=8 native
    pub cache_bytes: u64,     // 256 MiB default per worker in the browser
    pub startup_timeout_ms: u32, // 5000
}

impl WorkerPoolConfig {
    /// count = clamp(hardware_concurrency - 1, 1, 4) when known, else 2 (ADR-0912; browser-host §7.1).
    /// The value of hardware_concurrency 0 is 1 after the clamp.
    pub fn browser(hardware_concurrency: Option<u32>) -> WorkerPoolConfig;
}
```

## 8. Storage and platform adapters

The store types (`StoreRequest`, `StoreOutput`) are PER's. PLAT provides no storage types. Quota numbers used by the browser store are in browser-host §5. The browser store worker that carries them is specified in [browser-store-worker.md](browser-store-worker.md).

## 9. Ordering of the enums

Variant order of every enum in this file is part of the canonical encoding of effects and capability reports and must not change (the same rule as ARCH's `Effect`). New variants are appended.
