/*
 * Noema SQLite boundary.  This file is part of the trusted computing base and
 * deliberately contains NO semantic logic: it opens/closes a database and runs
 * one parameterised statement, returning every row as an array of nullable
 * text cells.  All interpretation of the rows happens in Lean.
 */
#include <lean/lean.h>
#include <stdlib.h>
#include <string.h>
#include "sqlite3.h"

/* All aliases of a Db share this cell.  close borrows the Lean object, so it
 * cannot use lean_set_external_data, which consumes a reference when shared. */
typedef struct { sqlite3 *db; } noema_db;

static void noema_db_close(noema_db *handle) {
  if (handle->db) {
    sqlite3_close_v2(handle->db);
    handle->db = NULL;
  }
}

static void noema_db_finalize(void *p) {
  noema_db_close((noema_db *)p);
  free(p);
}
static void noema_db_foreach(void *p, b_lean_obj_arg f) { (void)p; (void)f; }
static lean_external_class *g_db_class = NULL;

static lean_external_class *db_class(void) {
  if (!g_db_class) g_db_class = lean_register_external_class(noema_db_finalize, noema_db_foreach);
  return g_db_class;
}

static lean_obj_res io_err(const char *msg) {
  return lean_io_result_mk_error(lean_mk_io_user_error(lean_mk_string(msg)));
}

static lean_obj_res open_db(b_lean_obj_arg path, int flags) {
  sqlite3 *db = NULL;
  int rc = sqlite3_open_v2(lean_string_cstr(path), &db, flags | SQLITE_OPEN_NOMUTEX, NULL);
  if (rc != SQLITE_OK) {
    lean_obj_res r = io_err(db ? sqlite3_errmsg(db) : "sqlite3_open_v2 failed");
    if (db) sqlite3_close_v2(db);
    return r;
  }
  noema_db *handle = malloc(sizeof(*handle));
  if (!handle) {
    sqlite3_close_v2(db);
    return io_err("out of memory allocating SQLite handle");
  }
  handle->db = db;
  sqlite3_busy_timeout(db, 5000);
  sqlite3_extended_result_codes(db, 1);
  return lean_io_result_mk_ok(lean_alloc_external(db_class(), handle));
}

/* noema_sqlite_open : @& String -> IO Db */
LEAN_EXPORT lean_obj_res noema_sqlite_open(b_lean_obj_arg path, lean_obj_arg w) {
  return open_db(path, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE);
}

/* noema_sqlite_open_readonly : @& String -> IO Db */
LEAN_EXPORT lean_obj_res noema_sqlite_open_readonly(b_lean_obj_arg path, lean_obj_arg w) {
  return open_db(path, SQLITE_OPEN_READONLY);
}

/* noema_sqlite_close : @& Db -> IO Unit  (idempotent) */
LEAN_EXPORT lean_obj_res noema_sqlite_close(b_lean_obj_arg h, lean_obj_arg w) {
  noema_db_close((noema_db *)lean_get_external_data(h));
  return lean_io_result_mk_ok(lean_box(0));
}

/* noema_sqlite_query : @& Db -> @& String -> @& Array (Option String) -> IO (Array (Array (Option String))) */
LEAN_EXPORT lean_obj_res noema_sqlite_query(b_lean_obj_arg h, b_lean_obj_arg sql, b_lean_obj_arg params, lean_obj_arg w) {
  sqlite3 *db = ((noema_db *)lean_get_external_data(h))->db;
  if (!db) return io_err("database is closed");
  sqlite3_stmt *st = NULL;
  const char *tail = NULL;
  if (sqlite3_prepare_v2(db, lean_string_cstr(sql), -1, &st, &tail) != SQLITE_OK) return io_err(sqlite3_errmsg(db));
  if (!st) return lean_io_result_mk_ok(lean_mk_empty_array());
  if (tail && *tail) { /* exactly one statement per call; trailing whitespace allowed */
    const char *t = tail; while (*t == ' ' || *t == '\n' || *t == '\r' || *t == '\t' || *t == ';') t++;
    if (*t) { sqlite3_finalize(st); return io_err("multiple statements in one query"); }
  }
  size_t np = lean_array_size(params);
  if ((int)np != sqlite3_bind_parameter_count(st)) { sqlite3_finalize(st); return io_err("parameter count mismatch"); }
  for (size_t i = 0; i < np; i++) {
    lean_object *o = lean_array_get_core(params, i);
    int rc;
    if (lean_is_scalar(o)) rc = sqlite3_bind_null(st, (int)i + 1);
    else {
      lean_object *s = lean_ctor_get(o, 0);
      rc = sqlite3_bind_text(st, (int)i + 1, lean_string_cstr(s), (int)(lean_string_size(s) - 1), SQLITE_TRANSIENT);
    }
    if (rc != SQLITE_OK) { sqlite3_finalize(st); return io_err(sqlite3_errmsg(db)); }
  }
  lean_object *rows = lean_mk_empty_array();
  for (;;) {
    int rc = sqlite3_step(st);
    if (rc == SQLITE_DONE) break;
    if (rc != SQLITE_ROW) { lean_dec(rows); lean_obj_res e = io_err(sqlite3_errmsg(db)); sqlite3_finalize(st); return e; }
    int nc = sqlite3_column_count(st);
    lean_object *row = lean_alloc_array(0, nc);
    for (int c = 0; c < nc; c++) {
      lean_object *cell;
      if (sqlite3_column_type(st, c) == SQLITE_NULL) cell = lean_box(0);
      else {
        const unsigned char *txt = sqlite3_column_text(st, c);
        int n = sqlite3_column_bytes(st, c);
        lean_object *s = lean_mk_string_from_bytes((const char *)txt, (size_t)n);
        cell = lean_alloc_ctor(1, 1, 0);
        lean_ctor_set(cell, 0, s);
      }
      row = lean_array_push(row, cell);
    }
    rows = lean_array_push(rows, row);
  }
  sqlite3_finalize(st);
  return lean_io_result_mk_ok(rows);
}
