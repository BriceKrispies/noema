/* Command gate: the C mirror of Noema.Gate.filter (Noema/Gate/Filter.lean).
 *
 * The policy is data (generated from the Lean Policy by Noema.Gate.CGen as a header that defines
 * GATE_POLICY); gate.c is a fixed interpreter of that data.  The differential test
 * (NoemaTests/GateTest.lean) checks that this code and the Lean definition decide identically.
 *
 * Decisions: 0 allow, 1 deny unknownCommand, 2 deny illTyped, 3 deny notGranted.
 */
#ifndef NOEMA_GATE_H
#define NOEMA_GATE_H
#include <stddef.h>
#include <stdint.h>

typedef struct { const unsigned char *p; size_t n; } gate_str;

enum { GATE_INT = 0, GATE_STR = 1, GATE_PATH = 2 };

/* A command argument.  `big` is set by whoever decoded the command when an integer did not fit in
 * 64 bits (such a value is ill typed). */
typedef struct { int ty; int64_t i; int big; gate_str s; } gate_val;
typedef struct { gate_str name; size_t nargs; const gate_val *args; } gate_cmd;

typedef struct { gate_str name; int ty; } gate_field;
typedef struct { gate_str name; size_t nfields; const gate_field *fields; } gate_cmddecl;

enum { GATE_INT_RANGE = 0, GATE_STR_IN = 1, GATE_STR_MAXLEN = 2, GATE_PATH_UNDER = 3, GATE_NATIVE_UNDER = 4 };
typedef struct {
  gate_str field; int kind;
  int64_t lo, hi;            /* GATE_INT_RANGE */
  uint64_t maxlen;           /* GATE_STR_MAXLEN */
  size_t nstrs; const gate_str *strs;  /* GATE_STR_IN, GATE_PATH_UNDER, GATE_NATIVE_UNDER (the roots) */
} gate_constraint;
typedef struct { gate_str cmd; size_t ncons; const gate_constraint *cons; } gate_grant;

typedef struct {
  size_t ncmds; const gate_cmddecl *cmds;
  size_t ngrants; const gate_grant *grants;
} gate_policy;

int gate_path_ok(gate_str s);
int gate_filter(const gate_policy *p, const gate_cmd *c);

#endif
