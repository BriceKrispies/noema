# How established editors paint (research for WG-6867)

This note records what other pixel and raster editors do when a stroke is in progress. Each claim links to the source it came from. Where a source could not be read, the note says "not confirmed."

Source reading was done on the default branches shown in the links, at the time of this research. Line numbers were not checked. Some source files returned 404 for the paths tried and are marked where that affected a claim.

---

## 1. pixel editor

**Stroke state and commands.** A freehand stroke is not a document command per mouse sample. Input goes to a `ToolLoopManager`. `pressButton()`, `movement()` and `releaseButton()` each convert the pointer to sprite coordinates and call `doLoopStep()`. The file creates no command object per sample ([tool_loop_manager.cpp](https://raw.githubusercontent.com/pixel-editor/pixel-editor/main/src/app/tools/tool_loop_manager.cpp)).

**Working image.** Drawing happens in a scratch image owned by `ExpandCelCanvas`. Its constructor sizes `m_bounds` to the cel and creates `m_dstImage` filled with the mask colour. The original pixels are kept in `m_srcImage` when the tool needs them. Drawing does not record undo ([expand_cel_canvas.cpp](https://raw.githubusercontent.com/pixel-editor/pixel-editor/main/src/app/util/expand_cel_canvas.cpp)).

**One undo entry per stroke.** Undo entries are added to a `CmdSequence` only in `ExpandCelCanvas::commit()`. That function compares source and destination with `shrink_bounds2` to find the changed area. It then applies `cmd::PatchCel` to that area, or `cmd::CopyRegion` for backgrounds. An empty result restores the original image. Rollback restores the original cel position and removes a created cel ([expand_cel_canvas.cpp](https://raw.githubusercontent.com/pixel-editor/pixel-editor/main/src/app/util/expand_cel_canvas.cpp)).

The commit and rollback methods of `ToolLoopImpl` were not read. The file `tool_loop_impl.cpp` returned 404 on the path tried. The `ExpandCelCanvas` source above is used instead ([tool_loop.h](https://raw.githubusercontent.com/pixel-editor/pixel-editor/main/src/app/tools/tool_loop.h) declares `commit()` and `rollback()`).

**Undo storage.** `PatchCel` stores a patch image, a `gfx::Region` for the patched area and a position. It does not keep a copy of the old pixels itself. The old pixels are kept by the sub-commands it runs, `CropCel`, `CopyRegion` and `TrimCel` ([patch_cel.cpp](https://raw.githubusercontent.com/pixel-editor/pixel-editor/main/src/app/cmd/patch_cel.cpp)). `CopyRegion` saves only the pixels inside the clipped region into a buffer. Undo and redo both call `swap()`, which exchanges the region's pixels with that buffer ([copy_region.cpp](https://raw.githubusercontent.com/pixel-editor/pixel-editor/main/src/app/cmd/copy_region.cpp)).

**Dirty region.** `calculateDirtyArea()` builds `m_dirtyArea` as a `gfx::Region`. It takes the modified area of the brush shape at each stroke segment, and for the `Last` trace policy it also merges the previous area. `doLoopStep()` calls `updateDirtyArea(m_dirtyArea)` only when the area is non-empty. `limitDirtyAreaToViewport()` clamps preview steps to the visible viewport ([tool_loop_manager.cpp](https://raw.githubusercontent.com/pixel-editor/pixel-editor/main/src/app/tools/tool_loop_manager.cpp)). The call that invalidates the screen itself was not confirmed.

**Joining samples.** The freehand controller adds one point per mouse movement. Points are joined by an `Intertwine` class. The maintainer's article names `IntertwineAsLines` as the common case, which connects consecutive points with Bresenham lines, and a pixel-perfect variant ([dev.pixel-editor.org, "The tool loop"](https://dev.pixel-editor.org/2015/06/06/the-tool-loop/)). The header confirms `joinStroke()` and `fillStroke()` as the entry points ([intertwine.h](https://raw.githubusercontent.com/pixel-editor/pixel-editor/main/src/app/tools/intertwine.h)).

**Mouse handling in the editor.** `DrawingState::onMouseDown`, `onMouseMove` and `onMouseUp` push no document command. A move is delayed and then passed to `ToolLoopManager::movement()`. Mouse up calls `releaseButton()` and then `destroyLoop()`, which calls `ToolLoopManager::end()` ([drawing_state.cpp](https://raw.githubusercontent.com/pixel-editor/pixel-editor/main/src/app/ui/editor/drawing_state.cpp)).

---

## 2. LibreSprite

LibreSprite is a fork of an older pixel editor. Only `tool_loop_manager.cpp` was read on its master branch ([LibreSprite tool_loop_manager.cpp](https://raw.githubusercontent.com/LibreSprite/LibreSprite/master/src/app/tools/tool_loop_manager.cpp)).

- It also creates no command per sample. Painting runs in `doLoopStep()` on every input sample.
- Only `releaseButton()` for selection and filled tools runs a final step.
- The same dirty-area logic is present: `calculateDirtyArea()`, `Last` trace policy, and `getModifiedArea()` on the point shape.

Differences from pixel editor were not checked beyond this file. The commit path (`ExpandCelCanvas` and `PatchCel`) in LibreSprite was not read, so that part is not confirmed.

---

## 3. Pixelorama (Godot)

**Drawing during the stroke.** Pixels are written into the cel image during the stroke. `BaseTool.gd` `draw_start()` sets `can_undo = false`, and `draw_end()` sets `can_undo = true`. No undo action is created during the stroke ([BaseTool.gd](https://raw.githubusercontent.com/Orama-Interactive/Pixelorama/master/src/Tools/BaseTool.gd)).

**Undo.** One undo action is created per stroke, in `commit_undo(action)`. It is called from the tool after drawing. Before the stroke, `prepare_undo()` stores `_undo_data`, a serialized snapshot of the selected cels: image bytes, width, height and offset. After the stroke, the post-draw state is serialized as redo data. The undo entry therefore holds the whole cel image, not a dirty rectangle ([BaseDraw.gd](https://raw.githubusercontent.com/Orama-Interactive/Pixelorama/master/src/Tools/BaseDraw.gd)).

**Texture update.** Each pixel write goes through `_set_pixel_no_cache`, which calls `update_materials`. For 3D materials this calls `albedo_texture.update(image)`. For 2D cels, `commit_undo` calls `Global.canvas.update_selected_cels_textures(project)`. Whether that refresh is full or partial was not confirmed, because the function is not in the files read ([BaseDraw.gd](https://raw.githubusercontent.com/Orama-Interactive/Pixelorama/master/src/Tools/BaseDraw.gd)).

Pixelorama is therefore a whole-cel undo design, unlike pixel editor and GIMP.

---

## 4. Krita

**Stroke jobs.** Painting work is queued as a stroke. `FreehandStrokeStrategy` is created in `initPaintImpl()` and passed to `startStroke()`. Each paint call queues a job with `addJob(strokeId, ...)`. `endPaint()` queues a final update job and calls `endStroke()`. `cancelPaint()` calls `cancelStroke()` ([kis_tool_freehand_helper.cpp](https://raw.githubusercontent.com/KDE/krita/master/libs/ui/tool/kis_tool_freehand_helper.cpp)).

**Freehand helper.** `paintAt()` and `paintLine()` each queue a job with one point or one segment. `paintBezierCurve()` queues a curve segment. The `paint()` method selects a smoothing mode: weighted smoothing (Gaussian average over history), simple smoothing (Bezier segments), no smoothing (`paintLine()`), pixel perfect (snaps to pixel centres), or stabilizer (a sampler and deque polled by `stabilizerPollAndPaint()`) ([kis_tool_freehand_helper.cpp](https://raw.githubusercontent.com/KDE/krita/master/libs/ui/tool/kis_tool_freehand_helper.cpp)).

**Tiles and copy-on-write.** `KisTiledDataManager` stores pixels in tiles. Tile size is 64 by 64, from `KisTileData::WIDTH` and `HEIGHT` ([KDE wiki, tile data format](https://community.kde.org/Krita/Tile_Data_Format); the 64 macros are in `kis_tile_data_interface.h`, listed in the [LXR index](https://lxr.kde.org/source/graphics/krita/libs/image/tiles3/kis_tile_data_interface.h)). `bitBlt()` shares cloned areas between managers "as much as possible using copy-on-write" ([kis_tiled_data_manager.h](https://raw.githubusercontent.com/KDE/krita/master/libs/image/tiles3/kis_tiled_data_manager.h)). Undo is built on mementos: `getMemento()` starts a revision, `commit()` finalises it, and `rollback()` and `rollforward()` restore tiles. `KisMementoManager` keeps the revision history ([kis_tiled_data_manager.h](https://raw.githubusercontent.com/KDE/krita/master/libs/image/tiles3/kis_tiled_data_manager.h)). Only the changed tiles are copied, so the undo cost follows the touched area.

**Projection updates.** `KisUpdateScheduler::updateProjection()` and `fullRefreshAsync()` take a list of dirty rectangles and a crop rectangle. Each is queued as an update job with the current level of detail. `processQueues()` balances the stroke queue and the update queue, and worker threads come from `maxNumberOfThreads()` ([kis_update_scheduler.cpp](https://raw.githubusercontent.com/KDE/krita/master/libs/image/kis_update_scheduler.cpp)). How the rectangles are split into patches was not confirmed; that happens inside `KisSimpleUpdateQueue`, which was not read.

**Canvas textures.** `KisTextureTile::update()` uses `glTexSubImage2D` at the patch offset and size for partial updates. It uses `glTexImage2D` only when the whole tile changed. At tile edges it builds a padded buffer, so the upload can be larger than the dirty rectangle ([kis_texture_tile.cpp](https://raw.githubusercontent.com/KDE/krita/master/libs/ui/opengl/kis_texture_tile.cpp)).

**Threads.** Input, painting and display run on separate threads. The stroke jobs run on the update scheduler's worker threads (see the scheduler source above). The exact thread split between input and display was not confirmed for Krita beyond that.

---

## 5. GIMP

**Stroke start.** `gimp_paint_core_start()` resets the stroke buffer, records the start point, and for each drawable it stores a duplicate of the buffer as the pre-stroke snapshot in `undo_buffers`. It also records the original bounds ([gimppaintcore.c](https://raw.githubusercontent.com/GNOME/gimp/master/app/paint/gimppaintcore.c)).

**Interpolation.** `gimp_paint_core_interpolate()` sets the new coordinates and calls the class `interpolate` method. The default method calls `gimp_paint_core_paint()` in motion state, so the paint covers the segment from the last point to the current one. The per-step walk along the segment is in the tool's paint method, which was not read ([gimppaintcore.c](https://raw.githubusercontent.com/GNOME/gimp/master/app/paint/gimppaintcore.c)). `gimp_paint_core_round_line()` can snap endpoints to pixel centres for hard brushes.

**Undo.** `gimp_paint_core_finish()` runs once at the end of the stroke. It skips drawables with no change. For each changed drawable it takes the snapshot from `undo_buffers` and pushes the original pixels of the dirty rectangle, inside one `GIMP_UNDO_GROUP_PAINT` group. If a layer was resized, it swaps buffers instead ([gimppaintcore.c](https://raw.githubusercontent.com/GNOME/gimp/master/app/paint/gimppaintcore.c)). So undo is one group per stroke, storing only the dirty rectangle.

**Motion.** `gimp_paint_tool_motion()` forwards each motion event to `gimp_paint_tool_paint_motion()`. The motion mode is set to `GIMP_MOTION_MODE_EXACT` in `gimp_paint_tool_init()`. No "fast" mode was found in this file ([gimppainttool.c](https://raw.githubusercontent.com/GNOME/gimp/master/app/tools/gimppainttool.c)).

**Paint thread.** A separate paint thread was not found in `gimppainttool.c` ([gimppainttool.c](https://raw.githubusercontent.com/GNOME/gimp/master/app/tools/gimppainttool.c)). Not confirmed for other files.

GEGL tile buffers and projection chunking were not read, so those points are not confirmed here.

---

## 6. Input coalescing, prediction, and low-latency display

**Windows pointer history.** `GetPointerFrameInfoHistory` returns the history of a pointer frame, including coalesced input, for the pointers in the current `WM_POINTERUPDATE` message. Entries are newest first. If the buffer is too small, the call still returns the newest entries and reports the total count ([Microsoft, GetPointerFrameInfoHistory](https://learn.microsoft.com/windows/win32/api/winuser/nf-winuser-getpointerframeinfohistory)). For pen input the matching call is `GetPointerFramePenInfoHistory` ([Microsoft](https://learn.microsoft.com/windows/win32/api/winuser/nf-winuser-getpointerframepeninfohistory)). Samples are kept by the system so the app can read all of them, not only the last one.

**Web pointer events.** `PointerEvent.getCoalescedEvents()` returns the intermediate samples merged into one event. Chrome sends `pointermove` aligned to the frame, so the event rate drops, and the coalesced list gives back the full path ([Chrome, Aligned input events](https://developer.chrome.com/blog/aligning-input-events)). `getPredictedEvents()` returns estimated future positions ([MDN, getPredictedEvents](https://developer.mozilla.org/en-US/docs/Web/API/PointerEvent/getPredictedEvents)).

**Android.** `MotionEvent` batches several ACTION_MOVE samples in one object. The newest position is read with `getX`/`getY`, and older ones with `getHistoricalX(int, int)`. The docs say to read history first and then the current sample, in time order ([Android, MotionEvent](https://developer.android.com/reference/android/view/MotionEvent.html)). The unbuffered-dispatch method (`requestUnbufferedDispatch`) was not confirmed; the search did not return its page.

**Apple UIKit.** `coalescedTouches(for:)` returns all touches since the last event, including the newest. `predictedTouches(for:)` returns estimated next touches. Apple's guidance is to commit coalesced touches and draw predicted touches as a temporary tail ([Apple, coalesced touches](https://developer.apple.com/documentation/uikit/getting-high-fidelity-input-with-coalesced-touches.md); [Apple, predicted touches](https://developer.apple.com/documentation/uikit/minimizing-latency-with-predicted-touches.md)). These were confirmed from search summaries only; the Apple pages themselves did not load in the fetch tool.

**Chrome low-latency canvas.** `getContext(..., { desynchronized: true })` lets a 2d or WebGL canvas skip most compositing so its buffer reaches the display sooner. It can flicker in WebGL, and attributes cannot change after the first `getContext()` call ([Chrome, desynchronized hint](https://developer.chrome.com/blog/desynchronized)).

**Windows Ink, PencilKit, Photoshop.** Their internal rendering was not confirmed from sources read. The "ink overlay" idea above is the only low-latency display technique confirmed in this note.

---

## 7. GPU sub-rectangle updates

**OpenGL.** `glTexSubImage2D` replaces a rectangle of an existing texture. It takes an offset and a width and height, and the region must lie inside the texture ([Khronos, glTexSubImage2D](https://registry.khronos.org/OpenGL-Refpages/gl4/html/glTexSubImage2D.xhtml)). Krita uses it for dirty tiles, as noted above.

**wgpu.** `Queue::write_texture` writes a region from a byte slice. It takes the texture copy target, the data, a data layout with row spacing, and a size. It fails if the region is larger than the texture or the data is too short. The transfer is staged and starts on the next `Queue::submit()` ([docs.rs, wgpu Queue](https://docs.rs/wgpu/latest/wgpu/struct.Queue.html)).

**egui.** Yes. `ImageDelta` has a field `pos: Option<[usize; 2]>`. If it is `Some`, the delta is a patch that updates a sub-region of an already allocated texture. If it is `None`, the whole texture is replaced ([epaint image.rs](https://raw.githubusercontent.com/emilk/egui/master/crates/epaint/src/image.rs)). `TextureHandle::set_partial` builds such a delta with `ImageDelta::partial`. The signature changed across versions (older releases took a `TextureFilter` or no options), so check the version in use ([docs.rs, epaint ImageDelta](https://docs.rs/epaint/latest/epaint/image/struct.ImageDelta.html)). The patch must lie inside the existing texture; the texture manager asserts this ([docs.rs, epaint 0.34 texture_handle.rs](https://docs.rs/crate/epaint/0.34.0/source/src/texture_handle.rs)).

**egui to wgpu.** `Renderer::update_texture` in `egui-wgpu` passes `pos` to the origin of `queue.write_texture`. A `None` position uses the origin zero ([egui-wgpu renderer.rs](https://raw.githubusercontent.com/emilk/egui/master/crates/egui-wgpu/src/renderer.rs)).

Note: the `set_partial` source file `texture_handle.rs` under `crates/egui/src/` returned 404 on the path tried. The signature above comes from the docs.rs pages.

---

## 8. Undo storage designs

| Design | Who uses it | Source |
|---|---|---|
| Patch of the changed region, from a region-shaped `PatchCel` plus `CopyRegion` swap buffers, one entry per stroke | pixel editor | [patch_cel.cpp](https://raw.githubusercontent.com/pixel-editor/pixel-editor/main/src/app/cmd/patch_cel.cpp), [copy_region.cpp](https://raw.githubusercontent.com/pixel-editor/pixel-editor/main/src/app/cmd/copy_region.cpp) |
| Pre-stroke buffer copy plus a dirty-rectangle push, one undo group per stroke | GIMP | [gimppaintcore.c](https://raw.githubusercontent.com/GNOME/gimp/master/app/paint/gimppaintcore.c) |
| Tile copy-on-write with mementos per revision | Krita | [kis_tiled_data_manager.h](https://raw.githubusercontent.com/KDE/krita/master/libs/image/tiles3/kis_tiled_data_manager.h) |
| Whole-cel snapshot (image bytes, size, offset) before and after the stroke | Pixelorama | [BaseDraw.gd](https://raw.githubusercontent.com/Orama-Interactive/Pixelorama/master/src/Tools/BaseDraw.gd) |

The full-image snapshot is the simplest design. It costs memory and copy time in proportion to the whole cel, not to the stroke.

---

## Principles common to all of them

1. **The in-progress stroke is not a document command per sample.** pixel editor, LibreSprite, Pixelorama and GIMP paint every sample directly, and push at most one undo entry for the stroke. pixel editor does this in `ToolLoopManager` ([tool_loop_manager.cpp](https://raw.githubusercontent.com/pixel-editor/pixel-editor/main/src/app/tools/tool_loop_manager.cpp)). GIMP does it in `gimp_paint_core_finish()` ([gimppaintcore.c](https://raw.githubusercontent.com/GNOME/gimp/master/app/paint/gimppaintcore.c)). Pixelorama does it in `commit_undo()` ([BaseDraw.gd](https://raw.githubusercontent.com/Orama-Interactive/Pixelorama/master/src/Tools/BaseDraw.gd)).

2. **One undo entry per stroke, holding only what changed.** pixel editor stores a region patch ([expand_cel_canvas.cpp](https://raw.githubusercontent.com/pixel-editor/pixel-editor/main/src/app/util/expand_cel_canvas.cpp)). GIMP stores the dirty rectangle's original pixels ([gimppaintcore.c](https://raw.githubusercontent.com/GNOME/gimp/master/app/paint/gimppaintcore.c)). Krita stores changed tiles through mementos ([kis_tiled_data_manager.h](https://raw.githubusercontent.com/KDE/krita/master/libs/image/tiles3/kis_tiled_data_manager.h)). Pixelorama stores the whole cel, which is the exception.

3. **Draw into a working buffer and merge on release.** pixel editor draws into `m_dstImage` and merges on commit ([expand_cel_canvas.cpp](https://raw.githubusercontent.com/pixel-editor/pixel-editor/main/src/app/util/expand_cel_canvas.cpp)). GIMP keeps a `canvas_buffer` and a stroke buffer ([gimppaintcore.c](https://raw.githubusercontent.com/GNOME/gimp/master/app/paint/gimppaintcore.c)).

4. **Redraw and upload only the dirty rectangle.** pixel editor keeps a `gfx::Region` of dirty area and clamps preview steps to the viewport ([tool_loop_manager.cpp](https://raw.githubusercontent.com/pixel-editor/pixel-editor/main/src/app/tools/tool_loop_manager.cpp)). Krita sends dirty rectangles to the update scheduler and uses `glTexSubImage2D` per tile ([kis_update_scheduler.cpp](https://raw.githubusercontent.com/KDE/krita/master/libs/image/kis_update_scheduler.cpp); [kis_texture_tile.cpp](https://raw.githubusercontent.com/KDE/krita/master/libs/ui/opengl/kis_texture_tile.cpp)). egui sends a patch through `ImageDelta.pos` ([epaint image.rs](https://raw.githubusercontent.com/emilk/egui/master/crates/epaint/src/image.rs)).

5. **Join samples with line interpolation, so fast movement leaves no gaps.** pixel editor uses `Intertwine` lines between points ([dev.pixel-editor.org](https://dev.pixel-editor.org/2015/06/06/the-tool-loop/)). GIMP paints from the last point to the current one in `gimp_paint_core_interpolate()` ([gimppaintcore.c](https://raw.githubusercontent.com/GNOME/gimp/master/app/paint/gimppaintcore.c)). Krita calls `paintLine()` between samples in its freehand helper ([kis_tool_freehand_helper.cpp](https://raw.githubusercontent.com/KDE/krita/master/libs/ui/tool/kis_tool_freehand_helper.cpp)).

6. **Process every queued input sample, not only the latest.** Windows returns history from `GetPointerFrameInfoHistory` ([Microsoft](https://learn.microsoft.com/windows/win32/api/winuser/nf-winuser-getpointerframeinfohistory)). Android says to read historical samples before the current one ([Android](https://developer.android.com/reference/android/view/MotionEvent.html)). Chrome exposes them through `getCoalescedEvents()` ([Chrome](https://developer.chrome.com/blog/aligning-input-events)). Apple exposes them through `coalescedTouches(for:)` ([Apple](https://developer.apple.com/documentation/uikit/getting-high-fidelity-input-with-coalesced-touches.md)). the pixel editor's `movement()` is called per sample ([tool_loop_manager.cpp](https://raw.githubusercontent.com/pixel-editor/pixel-editor/main/src/app/tools/tool_loop_manager.cpp)).

7. **Decouple input and paint from display refresh.** Chrome dispatches move events aligned to the frame but keeps the samples and exposes them through coalescing ([Chrome](https://developer.chrome.com/blog/aligning-input-events)). Krita runs stroke jobs on worker threads through `KisUpdateScheduler` ([kis_update_scheduler.cpp](https://raw.githubusercontent.com/KDE/krita/master/libs/image/kis_update_scheduler.cpp)). Apple and Chrome let a temporary "predicted" tail or a low-latency canvas show ink ahead of the committed stroke ([Apple](https://developer.apple.com/documentation/uikit/minimizing-latency-with-predicted-touches.md); [Chrome desynchronized](https://developer.chrome.com/blog/desynchronized)).

8. **Keep predicted or unconfirmed points out of the document.** Apple's guidance is to commit coalesced touches and render predicted touches only as a temporary tail ([Apple](https://developer.apple.com/documentation/uikit/minimizing-latency-with-predicted-touches.md)). This is confirmed only from a search summary.

9. **Make the stroke a single transaction.** Krita's stroke strategy starts once, queues jobs, and ends once with `endStroke()` or cancels with `cancelStroke()` ([kis_tool_freehand_helper.cpp](https://raw.githubusercontent.com/KDE/krita/master/libs/ui/tool/kis_tool_freehand_helper.cpp)). the pixel editor's loop commits or rolls back once ([tool_loop_manager.cpp](https://raw.githubusercontent.com/pixel-editor/pixel-editor/main/src/app/tools/tool_loop_manager.cpp)).

---

## Open items (not confirmed)

- pixel editor: the body of `ToolLoopImpl::commit()` and the call that invalidates the screen for a dirty region. `tool_loop_impl.cpp` returned 404.
- Krita: the exact rectangle splitting in `KisSimpleUpdateQueue`, and `KisImage::refreshGraphAsync`. The `kis_image.cpp` and `kis_strokes_facade` paths returned 404.
- Pixelorama: whether `update_selected_cels_textures` refreshes the whole texture or a sub-rectangle.
- GIMP: GEGL tile buffers, projection chunking, and any paint thread.
- Android: `requestUnbufferedDispatch`.
- Apple PencilKit internals, Windows Ink rendering and Photoshop internals: not confirmed.
- egui: the `TextureHandle::set_partial` source file under `crates/egui/src/` returned 404; the signature came from docs.rs.

---

## Sources

- pixel editor tool loop manager: https://raw.githubusercontent.com/pixel-editor/pixel-editor/main/src/app/tools/tool_loop_manager.cpp
- pixel editor tool loop header: https://raw.githubusercontent.com/pixel-editor/pixel-editor/main/src/app/tools/tool_loop.h
- pixel editor drawing state: https://raw.githubusercontent.com/pixel-editor/pixel-editor/main/src/app/ui/editor/drawing_state.cpp
- pixel editor ExpandCelCanvas: https://raw.githubusercontent.com/pixel-editor/pixel-editor/main/src/app/util/expand_cel_canvas.cpp
- pixel editor PatchCel: https://raw.githubusercontent.com/pixel-editor/pixel-editor/main/src/app/cmd/patch_cel.cpp
- pixel editor CopyRegion: https://raw.githubusercontent.com/pixel-editor/pixel-editor/main/src/app/cmd/copy_region.cpp
- pixel editor Intertwine header: https://raw.githubusercontent.com/pixel-editor/pixel-editor/main/src/app/tools/intertwine.h
- pixel editor maintainer article, "The tool loop" (2015): https://dev.pixel-editor.org/2015/06/06/the-tool-loop/
- LibreSprite tool loop manager: https://raw.githubusercontent.com/LibreSprite/LibreSprite/master/src/app/tools/tool_loop_manager.cpp
- Pixelorama BaseTool: https://raw.githubusercontent.com/Orama-Interactive/Pixelorama/master/src/Tools/BaseTool.gd
- Pixelorama BaseDraw: https://raw.githubusercontent.com/Orama-Interactive/Pixelorama/master/src/Tools/BaseDraw.gd
- Krita freehand helper: https://raw.githubusercontent.com/KDE/krita/master/libs/ui/tool/kis_tool_freehand_helper.cpp
- Krita tiled data manager header: https://raw.githubusercontent.com/KDE/krita/master/libs/image/tiles3/kis_tiled_data_manager.h
- Krita tile size (KDE wiki): https://community.kde.org/Krita/Tile_Data_Format
- Krita tile size (LXR index): https://lxr.kde.org/source/graphics/krita/libs/image/tiles3/kis_tile_data_interface.h
- Krita update scheduler: https://raw.githubusercontent.com/KDE/krita/master/libs/image/kis_update_scheduler.cpp
- Krita canvas texture tile: https://raw.githubusercontent.com/KDE/krita/master/libs/ui/opengl/kis_texture_tile.cpp
- GIMP paint core: https://raw.githubusercontent.com/GNOME/gimp/master/app/paint/gimppaintcore.c
- GIMP paint tool: https://raw.githubusercontent.com/GNOME/gimp/master/app/tools/gimppainttool.c
- Microsoft, GetPointerFrameInfoHistory: https://learn.microsoft.com/windows/win32/api/winuser/nf-winuser-getpointerframeinfohistory
- Microsoft, GetPointerFramePenInfoHistory: https://learn.microsoft.com/windows/win32/api/winuser/nf-winuser-getpointerframepeninfohistory
- Chrome, Aligned input events: https://developer.chrome.com/blog/aligning-input-events
- Chrome, Low-latency rendering with the desynchronized hint: https://developer.chrome.com/blog/desynchronized
- MDN, PointerEvent.getPredictedEvents: https://developer.mozilla.org/en-US/docs/Web/API/PointerEvent/getPredictedEvents
- Android, MotionEvent: https://developer.android.com/reference/android/view/MotionEvent.html
- Apple, getting high fidelity input with coalesced touches: https://developer.apple.com/documentation/uikit/getting-high-fidelity-input-with-coalesced-touches.md
- Apple, minimizing latency with predicted touches: https://developer.apple.com/documentation/uikit/minimizing-latency-with-predicted-touches.md
- Khronos, glTexSubImage2D: https://registry.khronos.org/OpenGL-Refpages/gl4/html/glTexSubImage2D.xhtml
- docs.rs, wgpu Queue: https://docs.rs/wgpu/latest/wgpu/struct.Queue.html
- egui epaint image.rs: https://raw.githubusercontent.com/emilk/egui/master/crates/epaint/src/image.rs
- egui-wgpu renderer.rs: https://raw.githubusercontent.com/emilk/egui/master/crates/egui-wgpu/src/renderer.rs
- docs.rs, epaint ImageDelta: https://docs.rs/epaint/latest/epaint/image/struct.ImageDelta.html
- docs.rs, epaint 0.34.0 texture_handle.rs: https://docs.rs/crate/epaint/0.34.0/source/src/texture_handle.rs
