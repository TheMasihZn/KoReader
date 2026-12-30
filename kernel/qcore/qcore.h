/* The kernel of UniOS as C functions. Rules and line format: frontend/apps/kos/qstate.lua, doc/qui.md.
 * The kernel reads and writes no files. To change something:
 *     lines = qcore_commit(...);  append lines to this device's own file;  qcore_feed(s, lines, ...);
 * Text is bytes with a length, no terminating zero. JSON in, JSON lines out. One thread per state. */
#ifndef QCORE_H
#define QCORE_H
#include <stddef.h>
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif

typedef struct QState QState;
typedef struct { uint8_t *ptr; size_t len; int32_t ok; } QBuf; /* ok = 0: the bytes are an error message */

QState *qcore_new(void);
void qcore_free(QState *s);
void qcore_buf_free(QBuf b);
/* Log text in, from any device, in any order. Returns new changes (-1: kernel error). *used = bytes read;
 * a last line without its newline is left for the next call. */
int64_t qcore_feed(QState *s, const uint8_t *text, size_t len, size_t *used);
uint64_t qcore_phi(const QState *s);
uint64_t qcore_count(const QState *s);
uint64_t qcore_damaged(const QState *s);
/* The state as a JSON map: now (n < 0), or after the first n changes. */
QBuf qcore_state(const QState *s, int64_t n);
/* changes: [{"op":"set","path":"a.b","new":1}, {"op":"splice","path":"l","at":0,"remove":1,"new":["x"]}, ...]
 * labels: {"say":"..."} or empty. t: wall clock in ms, or -1. Empty result: nothing would change. */
QBuf qcore_commit(const QState *s, const uint8_t *by, size_t by_len, const uint8_t *changes, size_t changes_len,
                  const uint8_t *labels, size_t labels_len, int64_t t);
/* id: "<cmd>/<by>", or empty for the last command of `by` that is not undone yet. */
QBuf qcore_undo(const QState *s, const uint8_t *by, size_t by_len, const uint8_t *id, size_t id_len,
                const uint8_t *labels, size_t labels_len, int64_t t);
/* name: a snapshot. */
QBuf qcore_restore(const QState *s, const uint8_t *by, size_t by_len, const uint8_t *name, size_t name_len,
                   const uint8_t *labels, size_t labels_len, int64_t t);
/* The look on the way to the screen (src/sky.rs): paper is a gradient, not white. Pixels: 4 bytes, RGB and light. */
void qcore_sky(uint8_t *out, size_t w, size_t h, uint32_t top, uint32_t bottom);
void qcore_present(uint8_t *out, size_t out_stride, const uint8_t *page, size_t page_stride,
                   const uint8_t *sky, size_t sky_stride, size_t w, size_t h, int32_t mode);
void qcore_shade(uint8_t *page, size_t stride, size_t w, size_t h, uint8_t light);
/* What opens, on its way: the part `from` (x, y, w, h) of a w x h picture, whole, in the place `to`; seen: 0 ... 256. */
void qcore_grow(uint8_t *out, size_t out_stride, const uint8_t *picture, size_t picture_stride, int32_t w, int32_t h,
                const int32_t *from, const int32_t *to, int32_t radius, uint32_t seen);
/* Blurs w x h pixels in place; sigma: its width in pixels. spans: NULL, or x0, x1 for each row: only that part is written. */
void qcore_blur(uint8_t *out, size_t stride, size_t w, size_t h, float sigma, const int32_t *spans);

#ifdef __cplusplus
}
#endif
#endif
