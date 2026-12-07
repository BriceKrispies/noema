/*
 * noema_win_none.c: the window executor's entries for an executable that has no window (WG-6470).
 *
 * `codegen/runtime/noema_rt.c` names the window and input executor (`noema_win.c`: Win32 windows, raw input,
 * cursor capture, a pixel blit) in its host dispatch.  The bake tools of the valley (`valley_export`, `bake_*`)
 * touch no window, so their executor object is built without `noema_win.c`, and these entries stand in for it:
 * every one answers "no such window" (-1) or an empty poll.  The window host kinds are not in the executor's
 * granted authority (`Noema.Authority.executorGranted`), so the dispatch refuses them before it reaches here;
 * these definitions exist only so the link has no undefined reference, and so that the executable's imports hold
 * no window-system function (the `nyn-bake` policy of `Noema/Pe/Policies.lean` has none in its executor role).
 */
#include <stdint.h>
#include <stddef.h>

int64_t nwin_open(const uint8_t *title, uint64_t tn, int64_t width, int64_t height) { (void)title; (void)tn; (void)width; (void)height; return 0; }
int nwin_close(int64_t h) { (void)h; return -1; }
int nwin_title(int64_t h, const uint8_t *t, uint64_t tn) { (void)h; (void)t; (void)tn; return -1; }
int nwin_place(int64_t h, int64_t x, int64_t y, int64_t width, int64_t height, int64_t style) { (void)h; (void)x; (void)y; (void)width; (void)height; (void)style; return -1; }
int nwin_info(int64_t h, int64_t out[16]) { (void)h; (void)out; return -1; }
int nwin_capture(int64_t h, int64_t mode) { (void)h; (void)mode; return -1; }
void nwin_show(int visible) { (void)visible; }
char *nwin_poll(uint64_t *n) { *n = 0; return NULL; }
int nwin_seed(int64_t h, int64_t l, int64_t t, int64_t r, int64_t b) { (void)h; (void)l; (void)t; (void)r; (void)b; return -1; }
int nwin_present(int64_t h, int64_t width, int64_t height, const uint8_t *pixels, uint64_t n) { (void)h; (void)width; (void)height; (void)pixels; (void)n; return -1; }
