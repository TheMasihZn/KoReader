// Stands in for Android's touch queue and the launcher's glue: what Android waits for, and for how long.
#include <pthread.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>
typedef struct { int type, action, count, code; int64_t time; double put; } Ev;
static Ev list[9000]; static int put, got; static double worst; static int cmds[64], cput, cgot, cdone;
static pthread_mutex_t q = PTHREAD_MUTEX_INITIALIZER;
static double now(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return t.tv_sec * 1e3 + t.tv_nsec / 1e6; }
void t_event(int type, int action, int code) { pthread_mutex_lock(&q); Ev *e = &list[put++]; e->type = type; e->action = action; e->code = code; e->count = 1; e->put = now(); e->time = (int64_t)(e->put * 1e6); pthread_mutex_unlock(&q); }
void t_command(int c) { pthread_mutex_lock(&q); cmds[cput++] = c; pthread_mutex_unlock(&q); }
double t_worst(void) { double w = worst; worst = 0; return w; }
int t_waiting(void) { return put - got; }
int t_commands(void) { return cdone; }
int AInputQueue_getEvent(void *a, void **e) { pthread_mutex_lock(&q); int r = -1; if (got < put) { *e = &list[got++]; r = 0; } pthread_mutex_unlock(&q); return r; }
int AInputQueue_preDispatchEvent(void *a, void *e) { return 0; }
void AInputQueue_finishEvent(void *a, void *e, int h) { double d = now() - ((Ev *)e)->put; if (d > worst) worst = d; }
int AInputEvent_getType(const void *e) { return ((Ev *)e)->type; }
int AMotionEvent_getAction(const void *e) { return ((Ev *)e)->action; }
int64_t AMotionEvent_getEventTime(const void *e) { return ((Ev *)e)->time; }
size_t AMotionEvent_getPointerCount(const void *e) { return 1; }
int AMotionEvent_getPointerId(const void *e, size_t i) { return 0; }
float AMotionEvent_getX(const void *e, size_t i) { return (Ev *)e - list; }
float AMotionEvent_getY(const void *e, size_t i) { return 7; }
int AMotionEvent_getToolType(const void *e, size_t i) { return 2; }
size_t AMotionEvent_getHistorySize(const void *e) { return ((Ev *)e)->code; }
int64_t AMotionEvent_getHistoricalEventTime(const void *e, size_t h) { return ((Ev *)e)->time - 1000000; }
float AMotionEvent_getHistoricalX(const void *e, size_t i, size_t h) { return 1000 + h; }
float AMotionEvent_getHistoricalY(const void *e, size_t i, size_t h) { return 7; }
int AKeyEvent_getMetaState(const void *e) { return 5; }
int AKeyEvent_getRepeatCount(const void *e) { return 0; }
int AKeyEvent_getKeyCode(const void *e) { return ((Ev *)e)->code; }
int AKeyEvent_getAction(const void *e) { return ((Ev *)e)->action; }
int64_t AKeyEvent_getEventTime(const void *e) { return ((Ev *)e)->time; }
int8_t android_app_read_cmd(void *a) { int8_t c = -1; pthread_mutex_lock(&q); if (cgot < cput) c = cmds[cgot++]; pthread_mutex_unlock(&q); return c; }
void android_app_pre_exec_cmd(void *a, int8_t c) {}
void android_app_post_exec_cmd(void *a, int8_t c) { cdone++; }
// the window: 200 x 100, every lock gives a picture back only for the asked part when it was shown before
typedef struct { int32_t width, height, stride, format; uint32_t *bits; uint32_t rest[6]; } Win;
static uint32_t pic[100 * 208]; static int posted, fresh = 1;
int ANativeWindow_lock(void *w, Win *b, int *r) { b->width = 200; b->height = 100; b->stride = 208; b->format = 1; b->bits = pic; if (fresh) { r[0] = r[1] = 0; r[2] = 200; r[3] = 100; fresh = 0; } return 0; }
int ANativeWindow_unlockAndPost(void *w) { posted++; return 0; }
int t_posted(void) { int n = posted; posted = 0; return n; }
uint32_t t_pixel(int x, int y) { return pic[y * 208 + x]; }
void t_paint(uint32_t c) { for (int i = 0; i < 100 * 208; i++) pic[i] = c; fresh = 0; }
void t_fresh(void) { fresh = 1; }
