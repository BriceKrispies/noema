/*
 * noema_win.c: the window and input executor of the Noema C backend (WG-6286, M2). TRUSTED BASE.
 *
 * Mechanism only. It creates and destroys windows, moves them to the rectangle the placement
 * policy computed, reads the facts that policy needs (monitor work area, DPI, frame size, the
 * restored placement), applies a pointer capture mode the capture policy requested, and turns
 * window and raw mouse messages into text events. It decides nothing about placement, DPI or
 * capture: those are Noema definitions (docs/design/p8-runtime-port.md sections 3.1 and 3.2).
 *
 * The runtime text is `codegen/runtime/noema_rt.c` followed by this file, as one translation unit
 * (NoemaTests/CBackendTest.lean). The runtime calls only the `nwin_*` functions below. Everything
 * runs on the calling thread: a message pump is run by `nwin_poll`, and while the system runs a
 * move or size loop, its messages reach the window procedure from inside DispatchMessageW.
 *
 * Win32 use (the whole list): RegisterClassExW, CreateWindowExW, DestroyWindow, SetWindowPos,
 * SetWindowLongPtrW, GetWindowLongPtrW, GetWindowRect, GetClientRect, ClientToScreen,
 * SetWindowTextW, MonitorFromWindow, GetMonitorInfoW, GetDpiForWindow, AdjustWindowRectExForDpi,
 * SetProcessDpiAwarenessContext, RegisterRawInputDevices, GetRawInputData, PeekMessageW,
 * TranslateMessage, DispatchMessageW, DefWindowProcW, GetForegroundWindow, ClipCursor, ShowCursor,
 * MultiByteToWideChar, GetModuleHandleW, LoadCursorW.
 *
 * Handles: `(generation << 8) | (slot + 1)`, as in nyn's executor, so a closed handle is never
 * reused. Handle 0 names no window.
 *
 * Returns: a handle or 0 (open refused); 0 success for the unit operations; -1 when the handle
 * names no live window; -2 when an argument is out of range or not UTF-8. The runtime turns -1 and
 * -2 into a host error, which ends the run with its structured outcome.
 *
 * Events (text, one per line, read by `host.input.poll` in the order they happened):
 *   resized <handle> <client width> <client height>
 *   close <handle>                      (the window is not destroyed: the program decides)
 *   focus <handle> <1 gained | 0 lost>
 *   moveloop <handle> <1 begins | 0 ends>
 *   dpi <handle> <dpi>                  (the system's suggested rectangle is applied as well)
 *   key <virtual-key code> <1 down | 0 up>     (autorepeat is not reported)
 *   press <button> <handle>             (1 left, 2 right, 3 middle; client area only)
 *   move <dx> <dy>                      (raw mouse counts, read while the window has focus)
 *   wheel <delta>                       (120 to a notch)
 *   dropped <count>                     (events lost to the buffer limit since the last poll)
 */

/* WG-6428: the executor's functions are the only code that may call the operating system.  They are
 * placed in the section ".nxexec" (and never inlined into the program), which is how the byte-level
 * check of the produced executable (`noema-pecheck`, policy c-backend) tells executor code from program
 * and runtime code: only code in that section may reference the file, window and process functions of
 * the OS.  A function that needs the OS and is not marked is refused by the check. */
#ifndef NX_EXEC
#define NX_EXEC __attribute__((section(".nxexec"), noinline))
#endif
#include <windows.h>
#include <stdarg.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define NWIN_SLOTS 8
#define NWIN_EDGE_MAX 16384
#define NWIN_EVENT_LIMIT (1u << 20)
#define NWIN_HOLD_HALF 8
#define NWIN_CLASS L"NoemaWindow"

#ifndef DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2
#define DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2 ((DPI_AWARENESS_CONTEXT)-4)
#endif

typedef struct {
  HWND hwnd;
  int64_t handle;
  int borderless;   /* style 1 (WS_POPUP) is applied */
  int saved_ok;     /* `saved` holds the windowed rectangle before the last borderless placement */
  RECT saved;
} nwin_slot;

static nwin_slot nwin_slots[NWIN_SLOTS];
static uint64_t nwin_generation;
static int nwin_ready;
static int nwin_class_ready;

/* capture: the requested mode and the window it applies to; the cursor state applied */
static int nwin_mode;             /* 0 free, 1 confined to the client area, 2 held at the centre */
static HWND nwin_cap_hwnd;
static int nwin_suspended;        /* a move or size loop is running: the pointer is released */
static int nwin_applied_hide;     /* the applied mode hides the pointer */
static int nwin_show_req = 1;     /* host.input.show's last request */
static int nwin_hidden;           /* ShowCursor(FALSE) is in effect (balanced by sync) */

static char *nwin_ev;
static uint64_t nwin_ev_len, nwin_ev_cap, nwin_ev_dropped;

NX_EXEC static void nwin_ev_append(const char *s, size_t n) {
  if (nwin_ev_len + n > NWIN_EVENT_LIMIT) { nwin_ev_dropped += 1; return; }
  if (nwin_ev_len + n + 1 > nwin_ev_cap) {
    uint64_t cap = nwin_ev_cap ? nwin_ev_cap * 2 : 4096;
    char *grown;
    while (cap < nwin_ev_len + n + 1) cap *= 2;
    grown = (char *)realloc(nwin_ev, cap);
    if (grown == NULL) { nwin_ev_dropped += 1; return; }
    nwin_ev = grown;
    nwin_ev_cap = cap;
  }
  memcpy(nwin_ev + nwin_ev_len, s, n);
  nwin_ev_len += n;
}

NX_EXEC static void nwin_ev_put(const char *fmt, ...) {
  char line[160];
  va_list ap;
  int n;
  va_start(ap, fmt);
  n = vsnprintf(line, sizeof line, fmt, ap);
  va_end(ap);
  if (n > 0) nwin_ev_append(line, (size_t)(n < (int)sizeof line ? n : (int)sizeof line - 1));
}

NX_EXEC static nwin_slot *nwin_find(int64_t h) {
  uint64_t slot;
  if (h <= 0) return NULL;
  slot = ((uint64_t)h & 0xFFu);
  if (slot == 0 || slot > NWIN_SLOTS) return NULL;
  if (nwin_slots[slot - 1].hwnd == NULL || nwin_slots[slot - 1].handle != h) return NULL;
  return &nwin_slots[slot - 1];
}

NX_EXEC static nwin_slot *nwin_by_hwnd(HWND hwnd) {
  for (int i = 0; i < NWIN_SLOTS; i++)
    if (nwin_slots[i].hwnd == hwnd) return &nwin_slots[i];
  return NULL;
}

/* the cursor: hidden when the applied mode hides it, or when the program asked for a hidden cursor */
NX_EXEC static void nwin_sync_cursor(void) {
  int want_hidden = nwin_applied_hide || !nwin_show_req;
  if (want_hidden && !nwin_hidden) { ShowCursor(FALSE); nwin_hidden = 1; }
  if (!want_hidden && nwin_hidden) { ShowCursor(TRUE); nwin_hidden = 0; }
}

/* lets the pointer go: the clip freed, the cursor shown as the show request says; the mode is kept */
NX_EXEC static void nwin_release(void) {
  ClipCursor(NULL);
  nwin_applied_hide = 0;
  nwin_sync_cursor();
}

/* applies the requested mode to its window, when that window is the foreground and no move or size
 * loop runs. Called on a state change (capture, focus, exit of a loop, a move or resize of the
 * window), never per frame. */
NX_EXEC static void nwin_apply(void) {
  RECT r;
  POINT origin = { 0, 0 };
  RECT clip;
  if (nwin_cap_hwnd == NULL || nwin_mode == 0 || nwin_suspended || GetForegroundWindow() != nwin_cap_hwnd
      || GetClientRect(nwin_cap_hwnd, &r) == 0 || ClientToScreen(nwin_cap_hwnd, &origin) == 0) {
    nwin_release();
    return;
  }
  if (nwin_mode == 1) {
    clip.left = r.left + origin.x;
    clip.top = r.top + origin.y;
    clip.right = r.right + origin.x;
    clip.bottom = r.bottom + origin.y;
    nwin_applied_hide = 0;
  } else {
    LONG cx = (r.right / 2) + origin.x;
    LONG cy = (r.bottom / 2) + origin.y;
    if (r.right <= 0 || r.bottom <= 0) { nwin_release(); return; }
    clip.left = cx - NWIN_HOLD_HALF;
    clip.top = cy - NWIN_HOLD_HALF;
    clip.right = cx + NWIN_HOLD_HALF;
    clip.bottom = cy + NWIN_HOLD_HALF;
    nwin_applied_hide = 1;
  }
  if (ClipCursor(&clip) == 0) { nwin_release(); return; }
  nwin_sync_cursor();
}

/* keys reported down, as nyn's table: a key event is sent only on a change of state */
static unsigned char nwin_key_down[256];

/* Decodes one raw input report into events, as nyn's WM_INPUT decoder does: mouse buttons (1 to 5, in
 * the order the flags give), the wheel (RI_MOUSE_WHEEL, signed notches of usButtonData), the relative
 * move; keyboard keys by virtual-key code, left and right modifiers folded to the generic code, a
 * change of state only. Split from the message so a stub check can feed it a report. */
NX_EXEC void nwin_raw_decode(const RAWINPUT *ri) {
  if (ri->header.dwType == RIM_TYPEMOUSE) {
    /* raw button flags, in order: button 1 left, 2 right, 3 middle, 4 first X, 5 second X */
    static const USHORT down_flag[5] = {0x0001, 0x0004, 0x0010, 0x0040, 0x0100};
    static const USHORT up_flag[5] = {0x0002, 0x0008, 0x0020, 0x0080, 0x0200};
    int b;
    for (b = 0; b < 5; b++) {
      if (ri->data.mouse.usButtonFlags & down_flag[b]) nwin_ev_put("button %d 1\n", b + 1);
      if (ri->data.mouse.usButtonFlags & up_flag[b]) nwin_ev_put("button %d 0\n", b + 1);
    }
    if (ri->data.mouse.usButtonFlags & 0x0400)
      nwin_ev_put("wheel %d\n", (int)(int16_t)ri->data.mouse.usButtonData);
    if ((ri->data.mouse.usFlags & MOUSE_MOVE_ABSOLUTE) == 0
        && (ri->data.mouse.lLastX != 0 || ri->data.mouse.lLastY != 0))
      nwin_ev_put("move %ld %ld\n", ri->data.mouse.lLastX, ri->data.mouse.lLastY);
  } else if (ri->header.dwType == RIM_TYPEKEYBOARD) {
    USHORT vk = ri->data.keyboard.VKey;
    unsigned char down = (ri->data.keyboard.Flags & RI_KEY_BREAK) == 0 ? 1 : 0;
    if (vk == 0xA0 || vk == 0xA1) vk = 0x10;
    else if (vk == 0xA2 || vk == 0xA3) vk = 0x11;
    else if (vk == 0xA4 || vk == 0xA5) vk = 0x12;
    if (vk == 0 || vk >= 256) return;
    if (nwin_key_down[vk] != down) {
      nwin_key_down[vk] = down;
      nwin_ev_put("key %u %d\n", (unsigned)vk, (int)down);
    }
  }
}

NX_EXEC static void nwin_raw_input(LPARAM lp) {
  UINT size = 0;
  BYTE *buf;
  if (GetRawInputData((HRAWINPUT)lp, RID_INPUT, NULL, &size, sizeof(RAWINPUTHEADER)) != 0 || size == 0) return;
  buf = (BYTE *)malloc(size);
  if (buf == NULL) return;
  if (GetRawInputData((HRAWINPUT)lp, RID_INPUT, buf, &size, sizeof(RAWINPUTHEADER)) == size)
    nwin_raw_decode((const RAWINPUT *)buf);
  free(buf);
}

NX_EXEC static int64_t nwin_handle_of(HWND hwnd) {
  nwin_slot *s = nwin_by_hwnd(hwnd);
  return s == NULL ? 0 : s->handle;
}

NX_EXEC static LRESULT CALLBACK nwin_proc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp) {
  int64_t h = nwin_handle_of(hwnd);
  switch (msg) {
  case WM_CLOSE:
    if (h) nwin_ev_put("close %lld\n", (long long)h);
    return 0;
  case WM_SIZE:
    if (h && wp != SIZE_MINIMIZED) nwin_ev_put("resized %lld %d %d\n", (long long)h, (int)LOWORD(lp), (int)HIWORD(lp));
    if (h && hwnd == nwin_cap_hwnd && !nwin_suspended) nwin_apply();
    break;
  case WM_MOVE:
    if (h && hwnd == nwin_cap_hwnd && !nwin_suspended) nwin_apply();
    break;
  case WM_ENTERSIZEMOVE:
    /* the system drives a modal loop: the pointer is free for its whole length, whatever was asked */
    if (h) { nwin_ev_put("moveloop %lld 1\n", (long long)h); }
    if (hwnd == nwin_cap_hwnd) { nwin_suspended = 1; nwin_release(); }
    break;
  case WM_EXITSIZEMOVE:
    if (h) { nwin_ev_put("moveloop %lld 0\n", (long long)h); }
    if (hwnd == nwin_cap_hwnd) { nwin_suspended = 0; nwin_apply(); }
    break;
  case WM_SETFOCUS:
    if (h) { nwin_ev_put("focus %lld 1\n", (long long)h); }
    if (hwnd == nwin_cap_hwnd) nwin_apply();
    break;
  case WM_KILLFOCUS:
    if (h) { nwin_ev_put("focus %lld 0\n", (long long)h); }
    if (hwnd == nwin_cap_hwnd) nwin_release();
    /* the adapter reports the held keys released; the next raw report of a key is a change again */
    memset(nwin_key_down, 0, sizeof nwin_key_down);
    break;
  case WM_XBUTTONDOWN:
    if (h) nwin_ev_put("press %d %lld\n", HIWORD(wp) == XBUTTON2 ? 5 : 4, (long long)h);
    break;
  case WM_LBUTTONDOWN:
  case WM_RBUTTONDOWN:
  case WM_MBUTTONDOWN:
    if (h) nwin_ev_put("press %d %lld\n", msg == WM_LBUTTONDOWN ? 1 : msg == WM_RBUTTONDOWN ? 2 : 3, (long long)h);
    break;
  case WM_INPUT:
    nwin_raw_input(lp);
    break;
  case WM_DPICHANGED: {
    RECT *suggested = (RECT *)lp;
    if (h) nwin_ev_put("dpi %lld %d\n", (long long)h, (int)HIWORD(wp));
    SetWindowPos(hwnd, NULL, suggested->left, suggested->top, suggested->right - suggested->left,
                 suggested->bottom - suggested->top, SWP_NOZORDER | SWP_NOACTIVATE);
    break;
  }
  default:
    break;
  }
  return DefWindowProcW(hwnd, msg, wp, lp);
}

/* DPI awareness and the window class, once, before the first window (lazily, by the first open) */
NX_EXEC static int nwin_init(void) {
  WNDCLASSEXW wc;
  if (nwin_ready) return 1;
  /* per-monitor v2: the process sees physical pixels on every monitor; the policy scales logical sizes */
  if (SetProcessDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2) == 0
      && GetLastError() != ERROR_ACCESS_DENIED)   /* already set by the process: the same mode */
    return 0;
  if (!nwin_class_ready) {
    memset(&wc, 0, sizeof wc);
    wc.cbSize = sizeof wc;
    wc.lpfnWndProc = nwin_proc;
    wc.hInstance = GetModuleHandleW(NULL);
    wc.hCursor = LoadCursorW(NULL, (LPCWSTR)IDC_ARROW);
    wc.lpszClassName = NWIN_CLASS;
    if (RegisterClassExW(&wc) == 0 && GetLastError() != ERROR_CLASS_ALREADY_EXISTS) return 0;
    nwin_class_ready = 1;
  }
  nwin_ready = 1;
  return 1;
}

/* a window, created hidden and unplaced: the policy places it (nwin_place) before it is shown */
NX_EXEC int64_t nwin_open(const uint8_t *title, uint64_t tn, int64_t width, int64_t height) {
  int slot;
  int wl;
  wchar_t *wt;
  HWND hwnd;
  if (width <= 0 || height <= 0 || width > NWIN_EDGE_MAX || height > NWIN_EDGE_MAX) return 0;
  if (!nwin_init()) return 0;
  for (slot = 0; slot < NWIN_SLOTS && nwin_slots[slot].hwnd != NULL; slot++) {}
  if (slot == NWIN_SLOTS) return 0;
  wl = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, (LPCSTR)title, (int)tn, NULL, 0);
  if (wl < 0 || (wl == 0 && tn != 0)) return 0;
  wt = (wchar_t *)malloc(((size_t)wl + 1) * sizeof(wchar_t));
  if (wt == NULL) return 0;
  MultiByteToWideChar(CP_UTF8, 0, (LPCSTR)title, (int)tn, wt, wl);
  wt[wl] = 0;
  hwnd = CreateWindowExW(0, NWIN_CLASS, wt, WS_OVERLAPPEDWINDOW, 0, 0, 1, 1, NULL, NULL,
                         GetModuleHandleW(NULL), NULL);
  free(wt);
  if (hwnd == NULL) return 0;
  nwin_generation += 1;
  nwin_slots[slot].hwnd = hwnd;
  nwin_slots[slot].handle = (int64_t)((nwin_generation << 8) | (uint64_t)(slot + 1));
  nwin_slots[slot].borderless = 0;
  nwin_slots[slot].saved_ok = 0;
  /* raw input is not registered here: the pointer state decides it (nwin_raw, driven by the adapter) */
  return nwin_slots[slot].handle;
}

/* Registers keyboard and mouse as raw input for the window of h, as nyn's pointer state asks: mode 0
 * removes both (none), 1 registers them for delivery while the window has focus (follow focus, and the
 * captured state, which is one registration), 2 for delivery whether or not it is foreground (input
 * sink, RIDEV_INPUTSINK). Returns 0, -1 for no such window (mode 1 or 2), -2 for a bad mode. */
NX_EXEC int nwin_raw(int64_t h, int64_t mode) {
  RAWINPUTDEVICE rid[2];
  nwin_slot *s;
  if (mode == 0) {
    rid[0].usUsagePage = 0x01; rid[0].usUsage = 0x06; rid[0].dwFlags = RIDEV_REMOVE; rid[0].hwndTarget = NULL;
    rid[1].usUsagePage = 0x01; rid[1].usUsage = 0x02; rid[1].dwFlags = RIDEV_REMOVE; rid[1].hwndTarget = NULL;
    return RegisterRawInputDevices(rid, 2, sizeof rid[0]) ? 0 : -2;
  }
  if (mode != 1 && mode != 2) return -2;
  s = nwin_find(h);
  if (s == NULL) return -1;
  rid[0].usUsagePage = 0x01; rid[0].usUsage = 0x06; rid[0].dwFlags = mode == 2 ? RIDEV_INPUTSINK : 0; rid[0].hwndTarget = s->hwnd;
  rid[1].usUsagePage = 0x01; rid[1].usUsage = 0x02; rid[1].dwFlags = mode == 2 ? RIDEV_INPUTSINK : 0; rid[1].hwndTarget = s->hwnd;
  return RegisterRawInputDevices(rid, 2, sizeof rid[0]) ? 0 : -2;
}

NX_EXEC int nwin_close(int64_t h) {
  nwin_slot *s = nwin_find(h);
  HWND hwnd;
  if (s == NULL) return -1;
  hwnd = s->hwnd;
  if (hwnd == nwin_cap_hwnd) { nwin_cap_hwnd = NULL; nwin_mode = 0; nwin_suspended = 0; nwin_release(); }
  s->hwnd = NULL;   /* freed before DestroyWindow: the messages it sends reach no event */
  s->handle = 0;
  DestroyWindow(hwnd);
  return 0;
}

NX_EXEC int nwin_title(int64_t h, const uint8_t *t, uint64_t tn) {
  nwin_slot *s = nwin_find(h);
  int wl;
  wchar_t *wt;
  if (s == NULL) return -1;
  wl = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, (LPCSTR)t, (int)tn, NULL, 0);
  if (wl < 0 || (wl == 0 && tn != 0)) return -2;
  wt = (wchar_t *)malloc(((size_t)wl + 1) * sizeof(wchar_t));
  if (wt == NULL) return -2;
  MultiByteToWideChar(CP_UTF8, 0, (LPCSTR)t, (int)tn, wt, wl);
  wt[wl] = 0;
  SetWindowTextW(s->hwnd, wt);
  free(wt);
  return 0;
}

/* style 0: overlapped frame; style 1: borderless (WS_POPUP, the Alt+Enter form). Entering a
 * borderless placement records the windowed rectangle for the policy to restore. */
NX_EXEC int nwin_place(int64_t h, int64_t x, int64_t y, int64_t width, int64_t height, int64_t style) {
  nwin_slot *s = nwin_find(h);
  LONG_PTR visible;
  if (s == NULL) return -1;
  if ((style != 0 && style != 1) || width <= 0 || height <= 0 || width > NWIN_EDGE_MAX || height > NWIN_EDGE_MAX)
    return -2;
  if (style == 1 && !s->borderless) {
    if (GetWindowRect(s->hwnd, &s->saved)) s->saved_ok = 1;
  }
  visible = GetWindowLongPtrW(s->hwnd, GWL_STYLE) & WS_VISIBLE;
  SetWindowLongPtrW(s->hwnd, GWL_STYLE, (style == 1 ? WS_POPUP : WS_OVERLAPPEDWINDOW) | visible);
  s->borderless = (style == 1);
  SetWindowPos(s->hwnd, NULL, (int)x, (int)y, (int)width, (int)height,
               SWP_NOZORDER | SWP_FRAMECHANGED | SWP_SHOWWINDOW);
  return 0;
}

/* the facts the placement policy reads, in this order: work area (left, top, right, bottom), monitor
 * rectangle (the same four), DPI, frame width and height (outer minus client, at that DPI), restored
 * windowed rectangle (left, top, right, bottom), and whether a restored rectangle exists. */
NX_EXEC int nwin_info(int64_t h, int64_t out[16]) {
  nwin_slot *s = nwin_find(h);
  MONITORINFO mi;
  HMONITOR mon;
  UINT dpi;
  RECT frame = { 0, 0, 100, 100 };
  if (s == NULL) return -1;
  mon = MonitorFromWindow(s->hwnd, MONITOR_DEFAULTTONEAREST);
  memset(&mi, 0, sizeof mi);
  mi.cbSize = sizeof mi;
  if (!GetMonitorInfoW(mon, &mi)) return -2;
  dpi = GetDpiForWindow(s->hwnd);
  if (dpi == 0) return -2;
  AdjustWindowRectExForDpi(&frame, WS_OVERLAPPEDWINDOW, FALSE, 0, dpi);
  out[0] = mi.rcWork.left;
  out[1] = mi.rcWork.top;
  out[2] = mi.rcWork.right;
  out[3] = mi.rcWork.bottom;
  out[4] = mi.rcMonitor.left;
  out[5] = mi.rcMonitor.top;
  out[6] = mi.rcMonitor.right;
  out[7] = mi.rcMonitor.bottom;
  out[8] = (int64_t)dpi;
  out[9] = (int64_t)(frame.right - frame.left - 100);
  out[10] = (int64_t)(frame.bottom - frame.top - 100);
  out[11] = s->saved_ok ? s->saved.left : 0;
  out[12] = s->saved_ok ? s->saved.top : 0;
  out[13] = s->saved_ok ? s->saved.right : 0;
  out[14] = s->saved_ok ? s->saved.bottom : 0;
  out[15] = s->saved_ok ? 1 : 0;
  return 0;
}

/* the pointer capture mode for a window: 0 free, 1 confined, 2 held. The mode persists; the clip is
 * applied when the window is the foreground and no move or size loop runs. */
NX_EXEC int nwin_capture(int64_t h, int64_t mode) {
  nwin_slot *s = nwin_find(h);
  if (s == NULL) return -1;
  if (mode < 0 || mode > 2) return -2;
  nwin_mode = (int)mode;
  nwin_cap_hwnd = (mode == 0) ? NULL : s->hwnd;
  if (mode == 0) nwin_release(); else nwin_apply();
  return 0;
}

/* the cursor show request (host.input.show) */
NX_EXEC void nwin_show(int visible) {
  nwin_show_req = visible ? 1 : 0;
  nwin_sync_cursor();
}

/* pumps the window messages that are waiting, then returns the events since the last poll as
 * UTF-8 text (malloc'd, NUL-terminated; *n is its length; NULL when memory runs out). The caller frees it. */
NX_EXEC char *nwin_poll(uint64_t *n) {
  MSG m;
  char *out;
  uint64_t pumped = 0;
  NTEL_BEGIN(NT_WINPUMP);
  while (PeekMessageW(&m, NULL, 0, 0, PM_REMOVE)) {
    TranslateMessage(&m);
    DispatchMessageW(&m);
    pumped += 1;
  }
  NTEL_END_ARG(NT_WINPUMP, pumped);
  if (nwin_ev_dropped) {
    char line[64];
    int len = snprintf(line, sizeof line, "dropped %llu\n", (unsigned long long)nwin_ev_dropped);
    nwin_ev_dropped = 0;
    nwin_ev_append(line, (size_t)len);
  }
  out = (char *)malloc(nwin_ev_len + 1);
  if (out == NULL) { *n = 0; return NULL; }
  if (nwin_ev_len) memcpy(out, nwin_ev, nwin_ev_len);
  out[nwin_ev_len] = 0;
  *n = nwin_ev_len;
  nwin_ev_len = 0;
  return out;
}

/* seeds the restored windowed rectangle of a window (host.window.restore). The caller persists it;
 * the shim keeps it for this process only. */
NX_EXEC int nwin_seed(int64_t h, int64_t l, int64_t t, int64_t r, int64_t b) {
  nwin_slot *s = nwin_find(h);
  if (s == NULL) return -1;
  if (r < l || b < t) return -2;
  s->saved.left = (LONG)l;
  s->saved.top = (LONG)t;
  s->saved.right = (LONG)r;
  s->saved.bottom = (LONG)b;
  s->saved_ok = 1;
  return 0;
}

/* stretches a BGRA frame (32 bits a pixel, top row first, width * height * 4 bytes) to the client area
 * (host.window.present). A window with an empty client area (minimised) is not an error. */
NX_EXEC int nwin_present(int64_t h, int64_t width, int64_t height, const uint8_t *pixels, uint64_t n) {
  nwin_slot *s = nwin_find(h);
  RECT client;
  HDC dc;
  BITMAPINFO bi;
  if (s == NULL) return -1;
  if (width <= 0 || height <= 0 || width > NWIN_EDGE_MAX || height > NWIN_EDGE_MAX) return -2;
  if (n != (uint64_t)width * (uint64_t)height * 4u) return -2;
  if (GetClientRect(s->hwnd, &client) == 0) return -2;
  if (client.right <= 0 || client.bottom <= 0) return 0;
  memset(&bi, 0, sizeof bi);
  bi.bmiHeader.biSize = sizeof(BITMAPINFOHEADER);
  bi.bmiHeader.biWidth = (LONG)width;
  bi.bmiHeader.biHeight = -(LONG)height;   /* negative: top row first */
  bi.bmiHeader.biPlanes = 1;
  bi.bmiHeader.biBitCount = 32;
  bi.bmiHeader.biCompression = BI_RGB;
  dc = GetDC(s->hwnd);
  if (dc == NULL) return -2;
  StretchDIBits(dc, 0, 0, client.right, client.bottom, 0, 0, (int)width, (int)height, pixels, &bi,
                DIB_RGB_COLORS, SRCCOPY);
  ReleaseDC(s->hwnd, dc);
  return 0;
}

/* the native handles of a window, for the device family's Vulkan surface (WG-6309): the HWND of a
 * handle (NULL when it names no live window) and the HINSTANCE of the process. */
NX_EXEC void *nwin_native_of(int64_t h) {
  nwin_slot *s = nwin_find(h);
  return s == NULL ? NULL : (void *)s->hwnd;
}

NX_EXEC void *nwin_instance(void) {
  return (void *)GetModuleHandleW(NULL);
}

/* the pointer's position in a window's client area, in pixels (it may lie outside the client area). */
NX_EXEC int nwin_pointer(int64_t h, int64_t *x, int64_t *y) {
  nwin_slot *s = nwin_find(h);
  POINT p;
  if (s == NULL) return -1;
  if (GetCursorPos(&p) == 0) return -2;
  if (ScreenToClient(s->hwnd, &p) == 0) return -2;
  *x = (int64_t)p.x;
  *y = (int64_t)p.y;
  return 0;
}

/* ---- pads and foreground (WG-6286, for the nyn-protocol adapter, WG-6310) ---- */

typedef DWORD (WINAPI *nwin_xinput_get_state_fn)(DWORD, void *);
static HMODULE nwin_xinput_module;
static int nwin_xinput_probed;
static nwin_xinput_get_state_fn nwin_xinput_get_state;

/* Reads pad slot 0 to 3 into state (16 bytes, the XINPUT_STATE layout). XInput is loaded once, from
 * xinput1_4.dll, then the older DLLs, as nyn does. Returns 1 when the slot is connected (state filled),
 * 0 when it is not (state zeroed), -2 for a bad slot, and -3 when no XInput DLL is present (the caller
 * then reports no pads at all). */
NX_EXEC int nwin_pad(uint32_t slot, uint8_t state[16]) {
  if (slot > 3) return -2;
  if (!nwin_xinput_probed) {
    static const wchar_t *const names[] = {L"xinput1_4.dll", L"xinput1_3.dll", L"xinput9_1_0.dll"};
    int i;
    nwin_xinput_probed = 1;
    for (i = 0; i < 3 && nwin_xinput_module == NULL; i++) nwin_xinput_module = LoadLibraryW(names[i]);
    if (nwin_xinput_module != NULL)
      nwin_xinput_get_state = (nwin_xinput_get_state_fn)(void *)GetProcAddress(nwin_xinput_module, "XInputGetState");
  }
  memset(state, 0, 16);
  if (nwin_xinput_get_state == NULL) return -3;
  if (nwin_xinput_get_state(slot, state) == 0) return 1;
  memset(state, 0, 16);
  return 0;
}

/* 1 when the window is the desktop's foreground, 0 when it is not, -1 when there is no such window. */
NX_EXEC int nwin_foreground(int64_t h) {
  nwin_slot *s = nwin_find(h);
  if (s == NULL) return -1;
  return GetForegroundWindow() == s->hwnd ? 1 : 0;
}
