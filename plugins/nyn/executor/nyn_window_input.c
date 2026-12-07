/*
 * nyn_window_input.c: the nyn-protocol adapter for the window and input codes (WG-6286, M4).
 * See nyn_window_input.h. Compiled on its own (a linkable object) against the Noema window executor,
 * whose functions are declared below as codegen/runtime/noema_win.c defines them.
 */
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "nyn_window_input.h"

/* the Noema window executor (codegen/runtime/noema_win.c) */
int64_t nwin_open(const uint8_t *title, uint64_t tn, int64_t width, int64_t height);
int nwin_close(int64_t h);
int nwin_title(int64_t h, const uint8_t *t, uint64_t tn);
int nwin_capture(int64_t h, int64_t mode);
void nwin_show(int visible);
char *nwin_poll(uint64_t *n);
int nwin_present(int64_t h, int64_t width, int64_t height, const uint8_t *pixels, uint64_t n);
int nwin_pointer(int64_t h, int64_t *x, int64_t *y);
int nwin_pad(uint32_t slot, uint8_t state[16]);
int nwin_foreground(int64_t h);
int nwin_raw(int64_t h, int64_t mode);

#define NYNW_VK_ESCAPE 0x1Bu
#define NYNW_LIVE_MAX 8u
#define NYNW_HELD 2
#define NYNW_CONFINED 1
#define NYNW_FREE 0

static void put_u32(uint8_t *out, uint32_t v) {
  for (int i = 0; i < 4; i++) out[i] = (uint8_t)(v >> (8 * i));
}

static void put_u64(uint8_t *out, uint64_t v) {
  for (int i = 0; i < 8; i++) out[i] = (uint8_t)(v >> (8 * i));
}

static uint32_t get_u32(const uint8_t *in) {
  uint32_t v = 0;
  for (int i = 3; i >= 0; i--) v = (v << 8) | in[i];
  return v;
}

static uint64_t get_u64(const uint8_t *in) {
  uint64_t v = 0;
  for (int i = 7; i >= 0; i--) v = (v << 8) | in[i];
  return v;
}

static void reply(nynw_state *st, uint32_t family, uint32_t kind, uint64_t identity, const uint8_t *payload,
                   uint32_t length) {
  st->emit(st->emit_ctx, family, kind, identity, payload, length);
}

static void live_add(nynw_state *st, uint64_t h) {
  for (uint32_t i = 0; i < NYNW_LIVE_MAX; i++)
    if (st->live[i] == 0) { st->live[i] = h; return; }
}

static void live_remove(nynw_state *st, uint64_t h) {
  for (uint32_t i = 0; i < NYNW_LIVE_MAX; i++)
    if (st->live[i] == h) st->live[i] = 0;
}

/* the first live window, which the input commands address (nyn: "the first live window") */
static uint64_t first_live(nynw_state *st) {
  for (uint32_t i = 0; i < NYNW_LIVE_MAX; i++)
    if (st->live[i] != 0) return st->live[i];
  return 0;
}

/* the capture mode the requested pointer behaviour asks for: held while captured, confined while a
 * confinement is requested, free otherwise. The Noema policy (window.applied, window.after,
 * window.look) decides whether it applies (foreground, move and size loops); the executor gates on
 * that state when it applies the mode. */
/* window.look: while the look key is down the pointer is held, whatever was requested */
static int requested_mode(const nynw_state *st) {
  int requested;
  if (st->look_down) return NYNW_HELD;
  if (st->pointer_state == NYNW_POINTER_CAPTURED) return NYNW_HELD;
  requested = st->confine ? NYNW_CONFINED : NYNW_FREE;
  return requested;
}

static void apply_mode(nynw_state *st) {
  uint64_t h = first_live(st);
  if (h != 0) nwin_capture((int64_t)h, requested_mode(st));
}

static void answer_status(nynw_state *st, uint32_t family, uint32_t kind, uint64_t identity, uint32_t status) {
  uint8_t out[4];
  put_u32(out, status);
  reply(st, family, kind, identity, out, 4);
}

static void window_open(nynw_state *st, uint64_t identity, const uint8_t *p, uint32_t n) {
  uint8_t out[8];
  uint32_t w, h;
  int64_t handle = 0;
  if (n < 8) { put_u64(out, 0); reply(st, NYNW_FAMILY_WINDOW, NYNW_WINDOW_OPENED, identity, out, 8); return; }
  w = get_u32(p);
  h = get_u32(p + 4);
  if (st->place != NULL) {
    handle = nwin_open(p + 8, n - 8u, (int64_t)w, (int64_t)h);
    if (handle != 0 && st->place(st->place_ctx, handle, (int64_t)w, (int64_t)h) != 0) {
      /* the window could not be placed: it is destroyed, the open is refused (never shown unplaced) */
      nwin_close(handle);
      handle = 0;
    }
    if (handle != 0) live_add(st, (uint64_t)handle);
  }
  put_u64(out, (uint64_t)handle);
  reply(st, NYNW_FAMILY_WINDOW, NYNW_WINDOW_OPENED, identity, out, 8);
}

static void window_set_title(nynw_state *st, uint64_t identity, const uint8_t *p, uint32_t n) {
  uint32_t status;
  if (n < 8) { answer_status(st, NYNW_FAMILY_WINDOW, NYNW_WINDOW_ANSWERED, identity, NYNW_REFUSED); return; }
  {
    int rc = nwin_title((int64_t)get_u64(p), p + 8, n - 8u);
    status = rc == 0 ? NYNW_DONE : rc == -1 ? NYNW_NO_SUCH_WINDOW : NYNW_REFUSED;
  }
  {
    uint8_t out[12];
    put_u64(out, get_u64(p));
    put_u32(out + 8, status);
    reply(st, NYNW_FAMILY_WINDOW, NYNW_WINDOW_ANSWERED, identity, out, 12);
  }
}

static void window_close(nynw_state *st, uint64_t identity, const uint8_t *p, uint32_t n) {
  uint64_t h = n == 8 ? get_u64(p) : 0;
  int rc = n == 8 ? nwin_close((int64_t)h) : -2;
  uint8_t out[12];
  if (rc == 0) live_remove(st, h);
  put_u64(out, h);
  put_u32(out + 8, rc == 0 ? NYNW_DONE : rc == -1 ? NYNW_NO_SUCH_WINDOW : NYNW_REFUSED);
  reply(st, NYNW_FAMILY_WINDOW, NYNW_WINDOW_ANSWERED, identity, out, 12);
}

/* PRESENT_PIXELS (inline) and PRESENT_PIXELS_REF (a storage descriptor) answer PRESENTED: the handle,
 * the status, and the scan lines copied (the height when the frame was stretched). */
static void window_presented(nynw_state *st, uint64_t identity, uint64_t h, int rc, uint32_t height) {
  uint8_t out[16];
  put_u64(out, h);
  put_u32(out + 8, rc == 0 ? NYNW_DONE : rc == -1 ? NYNW_NO_SUCH_WINDOW : NYNW_REFUSED);
  put_u32(out + 12, rc == 0 ? height : 0u);
  reply(st, NYNW_FAMILY_WINDOW, NYNW_WINDOW_PRESENTED, identity, out, 16);
}

static void window_present(nynw_state *st, uint64_t identity, const uint8_t *p, uint32_t n, int by_ref) {
  uint64_t h;
  uint32_t w, height;
  const uint8_t *pixels;
  uint64_t bytes;
  int rc;
  if (n < 16) { window_presented(st, identity, 0, -2, 0); return; }
  h = get_u64(p);
  w = get_u32(p + 8);
  height = get_u32(p + 12);
  if (by_ref) {
    if (n != 16 + 16 || st->resolve == NULL) { window_presented(st, identity, h, -2, 0); return; }
    bytes = get_u64(p + 16 + 8);
    pixels = st->resolve(st->resolve_ctx, get_u64(p + 16), bytes);
    if (pixels == NULL) { window_presented(st, identity, h, -2, 0); return; }
  } else {
    bytes = n - 16u;
    pixels = p + 16;
  }
  if (bytes != (uint64_t)w * (uint64_t)height * 4u) { window_presented(st, identity, h, -2, 0); return; }
  rc = nwin_present((int64_t)h, (int64_t)w, (int64_t)height, pixels, bytes);
  window_presented(st, identity, h, rc, height);
}

static void input_capture(nynw_state *st, uint64_t identity, const uint8_t *p, uint32_t n) {
  uint32_t status = NYNW_REFUSED;
  if (n == 4) {
    uint32_t mask = get_u32(p);
    if ((mask & ~1u) == 0) {
      st->confine = (int)(mask & 1u);
      apply_mode(st);
      status = NYNW_DONE;
    }
  }
  answer_status(st, NYNW_FAMILY_INPUT, NYNW_INPUT_CAPTURE_ANSWERED, identity, status);
}

static void input_show(nynw_state *st, uint64_t identity, const uint8_t *p, uint32_t n) {
  uint32_t status = NYNW_REFUSED;
  if (n == 4 && (get_u32(p) & ~1u) == 0) {
    nwin_show((int)(get_u32(p) & 1u));
    status = NYNW_DONE;
  }
  answer_status(st, NYNW_FAMILY_INPUT, NYNW_INPUT_SHOW_ANSWERED, identity, status);
}

static void input_pointer_capture(nynw_state *st, uint64_t identity, const uint8_t *p, uint32_t n) {
  uint32_t status;
  uint32_t state = n == 4 ? get_u32(p) : 0xFFFFFFFFu;
  if (n != 4 || state > NYNW_POINTER_CAPTURED) {
    status = NYNW_REFUSED;
  } else if (state != NYNW_POINTER_NONE && first_live(st) == 0) {
    status = NYNW_NO_SUCH_WINDOW;   /* nyn: NO_WINDOW */
  } else {
    /* leaving captured lets the pointer go at once; any other state applies on the next step */
    st->pointer_state = state;
    if (state == NYNW_POINTER_CAPTURED) st->pointer_pending = 1;
    else { st->pointer_pending = 0; apply_mode(st); }
    status = NYNW_DONE;
  }
  answer_status(st, NYNW_FAMILY_INPUT, NYNW_INPUT_POINTER_CAPTURE_ANSWERED, identity, status);
}

int nynw_command(nynw_state *st, uint32_t family, uint32_t kind, uint64_t identity, const uint8_t *payload,
                 uint32_t length) {
  if (family == NYNW_FAMILY_WINDOW) {
    switch (kind) {
    case NYNW_WINDOW_OPEN: window_open(st, identity, payload, length); return 1;
    case NYNW_WINDOW_SET_TITLE: window_set_title(st, identity, payload, length); return 1;
    case NYNW_WINDOW_CLOSE: window_close(st, identity, payload, length); return 1;
    case NYNW_WINDOW_PRESENT_PIXELS: window_present(st, identity, payload, length, 0); return 1;
    case NYNW_WINDOW_PRESENT_PIXELS_REF: window_present(st, identity, payload, length, 1); return 1;
    default: return 0;
    }
  }
  if (family == NYNW_FAMILY_INPUT) {
    switch (kind) {
    case NYNW_INPUT_CAPTURE_CURSOR: input_capture(st, identity, payload, length); return 1;
    case NYNW_INPUT_SHOW_CURSOR: input_show(st, identity, payload, length); return 1;
    case NYNW_INPUT_POINTER_CAPTURE: input_pointer_capture(st, identity, payload, length); return 1;
    default: return 0;
    }
  }
  return 0;
}

/* one line of the executor's text events (noema_win.c), answered as nyn's events */
static void event_line(nynw_state *st, const char *line, int32_t *dx, int32_t *dy, int32_t *wheel, int *moved,
                       int *wheeled, int *lost) {
  long long a, b, c;
  int d;
  unsigned long long handle;
  if (sscanf(line, "resized %lld %lld %lld", &a, &b, &c) == 3) {
    uint8_t out[16];
    put_u64(out, (uint64_t)a);
    put_u32(out + 8, (uint32_t)b);
    put_u32(out + 12, (uint32_t)c);
    reply(st, NYNW_FAMILY_WINDOW, NYNW_WINDOW_RESIZED, 0, out, 16);
  } else if (sscanf(line, "close %llu", &handle) == 1) {
    uint8_t out[8];
    put_u64(out, handle);
    reply(st, NYNW_FAMILY_WINDOW, NYNW_WINDOW_CLOSE_REQUESTED, 0, out, 8);
  } else if (sscanf(line, "focus %llu %d", &handle, &d) == 2) {
    uint8_t out[9];
    put_u64(out, handle);
    out[8] = (uint8_t)(d ? 1 : 0);
    reply(st, NYNW_FAMILY_WINDOW, NYNW_WINDOW_FOCUS, 0, out, 9);
    if (!d) *lost = 1;
  } else if (sscanf(line, "key %lld %d", &a, &d) == 2) {
    uint8_t out[5];
    uint32_t vk = (uint32_t)a & 0xFFu;
    put_u32(out, vk);
    out[4] = (uint8_t)(d ? 1 : 0);
    reply(st, NYNW_FAMILY_INPUT, NYNW_INPUT_KEY, 0, out, 5);
    st->key_down[vk] = (uint8_t)(d ? 1 : 0);
    if (st->look_vkey != 0 && vk == st->look_vkey && st->look_down != (d != 0)) {
      st->look_down = d != 0;
      apply_mode(st);
    }
    /* Escape ends the request (window.after, event 1): the pointer is released and the mode returns to free */
    if (d && vk == NYNW_VK_ESCAPE) {
      st->pointer_state = NYNW_POINTER_NONE;
      st->confine = 0;
      st->pointer_pending = 0;
      apply_mode(st);
    }
  } else if (sscanf(line, "button %lld %d", &a, &d) == 2) {
    uint8_t out[2];
    out[0] = (uint8_t)a;
    out[1] = (uint8_t)(d ? 1 : 0);
    reply(st, NYNW_FAMILY_INPUT, NYNW_INPUT_MOUSE_BUTTON, 0, out, 2);
  } else if (sscanf(line, "press %d %llu", &d, &handle) == 2) {
    uint8_t out[1];
    out[0] = (uint8_t)d;
    reply(st, NYNW_FAMILY_INPUT, NYNW_INPUT_CLIENT_PRESS, 0, out, 1);
  } else if (sscanf(line, "move %lld %lld", &a, &b) == 2) {
    *dx += (int32_t)a;
    *dy += (int32_t)b;
    *moved = 1;
  } else if (sscanf(line, "wheel %lld", &a) == 1) {
    *wheel += (int32_t)a;
    *wheeled = 1;
  }
}

/* Raw input registration, as nyn's apply step: none removes it (and so keyboard and mouse), follow focus
 * and captured register it for delivery while the window has focus (one registration), input sink
 * registers it whether or not the window is foreground. A change re-registers without removing first,
 * as nyn does; the registration is dropped when there is no live window. */
static void raw_step(nynw_state *st) {
  uint64_t h = first_live(st);
  uint32_t want = 0;
  if (h != 0) {
    if (st->pointer_state == NYNW_POINTER_INPUT_SINK) want = 2;
    else if (st->pointer_state == NYNW_POINTER_FOLLOW_FOCUS || st->pointer_state == NYNW_POINTER_CAPTURED) want = 1;
  }
  if (want == st->raw_applied && (want == 0 || h == st->raw_handle)) return;
  if (want == 0) {
    nwin_raw(0, 0);
    st->raw_applied = 0;
    st->raw_handle = 0;
  } else if (nwin_raw((int64_t)h, want) == 0) {
    st->raw_applied = want;
    st->raw_handle = h;
  }
}

/* INPUT_PAD, as nyn polls it: each slot whose connection or packet number moved since it was last
 * reported, and every slot on the first step that polls it. Without an XInput DLL there are no pads. */
static void pads_step(nynw_state *st) {
  uint32_t slot;
  /* XInputGetState on a slot with no pad costs about 30 microseconds a call, the whole poll about 130, on every
   * step; a slot that was reported as not connected is looked at again every 32nd step (a pad plugged in is
   * seen within that many steps), a connected slot or one never reported on every step. */
  static uint32_t tick;
  int recheck = (tick++ & 31u) == 0;
  for (slot = 0; slot < NYNW_PAD_SLOTS; slot++) {
    uint8_t state[16];
    uint8_t payload[21];
    int rc;
    if (!recheck && st->pad_reported[slot] && !st->pad_connected[slot]) continue;
    rc = nwin_pad(slot, state);
    int connected;
    uint32_t packet;
    if (rc < 0) return;
    connected = rc == 1;
    packet = get_u32(state);
    if (st->pad_reported[slot] && st->pad_connected[slot] == connected && st->pad_packet[slot] == packet) continue;
    put_u32(payload, slot);
    payload[4] = (uint8_t)connected;
    put_u32(payload + 5, packet);
    payload[9] = state[4];
    payload[10] = state[5];
    payload[11] = state[6];
    payload[12] = state[7];
    memcpy(payload + 13, state + 8, 8);
    reply(st, NYNW_FAMILY_INPUT, NYNW_INPUT_PAD, 0, payload, 21);
    st->pad_reported[slot] = 1;
    st->pad_connected[slot] = connected;
    st->pad_packet[slot] = packet;
  }
}

/* Once per step, in nyn's order: the pending capture state, the pads, the window and input events in
 * the order they happened (keys released by a lost focus after them), the pointer position (only while
 * the window is the foreground and the pointer is not held), then the summed move and wheel. */
void nynw_step(nynw_state *st) {
  uint64_t n = 0;
  char *text;
  int32_t dx = 0, dy = 0, wheel = 0;
  int moved = 0, wheeled = 0, lost = 0;
  uint32_t vk;
  if (st->pointer_pending) {
    st->pointer_pending = 0;
    apply_mode(st);
  }
  raw_step(st);
  pads_step(st);
  text = nwin_poll(&n);
  if (text != NULL) {
    char *p = text;
    while (*p != 0) {
      char *eol = strchr(p, '\n');
      if (eol != NULL) *eol = 0;
      event_line(st, p, &dx, &dy, &wheel, &moved, &wheeled, &lost);
      if (eol == NULL) break;
      p = eol + 1;
    }
    free(text);
  }
  if (lost) {
    for (vk = 0; vk < 256u; vk++) {
      if (!st->key_down[vk]) continue;
      {
        uint8_t out[5];
        put_u32(out, vk);
        out[4] = 0;
        reply(st, NYNW_FAMILY_INPUT, NYNW_INPUT_KEY, 0, out, 5);
      }
      st->key_down[vk] = 0;
      if (st->look_vkey != 0 && vk == st->look_vkey && st->look_down) {
        st->look_down = 0;
        apply_mode(st);
      }
    }
  }
  {
    uint64_t h = first_live(st);
    if (h != 0 && nwin_foreground((int64_t)h) == 1 && requested_mode(st) != NYNW_HELD) {
      int64_t x = 0, y = 0;
      if (nwin_pointer((int64_t)h, &x, &y) == 0) {
        if (!st->pointer_sent || st->pointer_handle != h || st->pointer_x != x || st->pointer_y != y) {
          uint8_t out[16];
          put_u64(out, h);
          put_u32(out + 8, (uint32_t)x);
          put_u32(out + 12, (uint32_t)y);
          reply(st, NYNW_FAMILY_INPUT, NYNW_INPUT_POINTER_AT, 0, out, 16);
          st->pointer_sent = 1;
          st->pointer_handle = h;
          st->pointer_x = x;
          st->pointer_y = y;
        }
      }
    } else {
      /* a position is sent again after the window regains focus or the hold ends */
      st->pointer_sent = 0;
    }
  }
  if (moved) {
    uint8_t out[8];
    put_u32(out, (uint32_t)dx);
    put_u32(out + 4, (uint32_t)dy);
    reply(st, NYNW_FAMILY_INPUT, NYNW_INPUT_MOUSE_MOVE, 0, out, 8);
  }
  if (wheeled) {
    uint8_t out[4];
    put_u32(out, (uint32_t)wheel);
    reply(st, NYNW_FAMILY_INPUT, NYNW_INPUT_WHEEL, 0, out, 4);
  }
}
