/*
 * nyn_window_input.h: the nyn-protocol adapter for the window (family 3) and input (family 2)
 * commands and events (WG-6286, M4). Written in plugins/nyn because it speaks nyn's envelope and
 * byte layouts; the window and input facts and effects are the Noema executor's
 * (codegen/runtime/noema_win.c, linked into the same executable).
 *
 * The protocol is nyn's, as documented in executors/effect/nyn_effects.h (window family, the
 * "Commands" and "Events" comments) and executors/effect/nyn_effects.c (input family, the comment
 * before the kind definitions). Codes and payload layouts below are the same; little-endian.
 *
 * Usage (WG-6310 wires it): fill an nynw_state with the emit callback, the context and the placement
 * hook, then for each command of a step call nynw_command, and once per step call nynw_step, which
 * polls the executor and emits the events of that step.
 */
#ifndef NYN_WINDOW_INPUT_H
#define NYN_WINDOW_INPUT_H

#include <stdint.h>

/* families */
#define NYNW_FAMILY_INPUT 2u
#define NYNW_FAMILY_WINDOW 3u

/* window family kinds */
#define NYNW_WINDOW_OPEN 0u
#define NYNW_WINDOW_SET_TITLE 1u
#define NYNW_WINDOW_CLOSE 2u
#define NYNW_WINDOW_OPENED 3u
#define NYNW_WINDOW_ANSWERED 4u
#define NYNW_WINDOW_RESIZED 5u
#define NYNW_WINDOW_CLOSE_REQUESTED 6u
#define NYNW_WINDOW_FOCUS 7u
#define NYNW_WINDOW_PRESENT_PIXELS 8u
#define NYNW_WINDOW_PRESENTED 9u
#define NYNW_WINDOW_PRESENT_PIXELS_REF 10u

/* input family kinds: events (identity 0), then the commands and their replies */
#define NYNW_INPUT_KEY 1u
#define NYNW_INPUT_MOUSE_MOVE 2u
#define NYNW_INPUT_MOUSE_BUTTON 3u
#define NYNW_INPUT_WHEEL 5u
#define NYNW_INPUT_CLIENT_PRESS 6u
#define NYNW_INPUT_POINTER_AT 7u
#define NYNW_INPUT_CAPTURE_CURSOR 0x10u
#define NYNW_INPUT_SHOW_CURSOR 0x11u
#define NYNW_INPUT_CAPTURE_ANSWERED 0x12u
#define NYNW_INPUT_SHOW_ANSWERED 0x13u
#define NYNW_INPUT_POINTER_CAPTURE 0x14u
#define NYNW_INPUT_POINTER_CAPTURE_ANSWERED 0x15u
#define NYNW_INPUT_PAD 4u

#define NYNW_PAD_SLOTS 4u

/* statuses of the answers */
#define NYNW_DONE 0u
#define NYNW_NO_SUCH_WINDOW 1u   /* window replies; input replies call this NO_WINDOW */
#define NYNW_REFUSED 2u

/* pointer states of INPUT_POINTER_CAPTURE */
#define NYNW_POINTER_NONE 0u
#define NYNW_POINTER_FOLLOW_FOCUS 1u
#define NYNW_POINTER_INPUT_SINK 2u
#define NYNW_POINTER_CAPTURED 3u

/* Emits one reply or event: its family and kind, the identity of the command it answers (0 for an
 * event), and its payload. */
typedef void (*nynw_emit_fn)(void *ctx, uint32_t family, uint32_t kind, uint64_t identity,
                             const uint8_t *payload, uint32_t length);

/* Placement hook (the Noema policy window.place, bound by the program): places the window of
 * `handle` for a client size of `width` by `height` logical pixels. Returns 0 when placed. Without
 * a hook, OPEN is refused: a window is never shown unplaced. */
typedef int (*nynw_place_fn)(void *ctx, int64_t handle, int64_t width, int64_t height);

/* Resolves a program storage descriptor for PRESENT_PIXELS_REF: the bytes at `address` for `length`
 * bytes, or NULL. Without a hook, PRESENT_PIXELS_REF is refused. */
typedef const uint8_t *(*nynw_resolve_fn)(void *ctx, uint64_t address, uint64_t length);

typedef struct nynw_state {
  nynw_emit_fn emit;
  void *emit_ctx;
  nynw_place_fn place;
  void *place_ctx;
  nynw_resolve_fn resolve;
  void *resolve_ctx;
  /* input state kept by the adapter (the requested pointer behaviour) */
  uint64_t live[8];          /* live windows, in the order they were opened (0 for a free slot) */
  int confine;               /* CAPTURE_CURSOR bit 0 */
  uint32_t pointer_state;    /* POINTER_CAPTURE state */
  int pointer_pending;       /* a captured state requested by a command, applied on the next step */
  uint32_t look_vkey;        /* the look key's virtual-key code (window.look); 0 binds none, so no look */
  int look_down;             /* the look key is held: the pointer is held (window.look) */
  uint8_t key_down[256];     /* keys reported down; released when the window loses focus */
  uint32_t raw_applied;      /* the raw registration in force: 0 none, 1 follow focus, 2 input sink */
  uint64_t raw_handle;       /* the window the registration targets (0 when none) */
  int pad_reported[4];       /* per slot: a PAD event has been sent */
  int pad_connected[4];
  uint32_t pad_packet[4];
  int pointer_sent;          /* a POINTER_AT has been sent for the current position */
  uint64_t pointer_handle;
  int64_t pointer_x, pointer_y;
} nynw_state;

/* Answers one command of the window or input family. Returns 1 when the command is one of the
 * codes above, 0 when it is not (the caller answers NYN's unknown-operation itself). */
int nynw_command(nynw_state *st, uint32_t family, uint32_t kind, uint64_t identity,
                 const uint8_t *payload, uint32_t length);

/* Once per step (identity 0 for every event): the pending capture state, the pads, the window and input
 * events in the order they happened, the pointer position (only while the window is the foreground and
 * the pointer is not held), then the summed mouse move and wheel. The state must be zeroed before first use. */
void nynw_step(nynw_state *st);

#endif
