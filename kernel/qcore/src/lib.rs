// UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
//! The kernel of UniOS: the one active state, for every program that can call C functions
//! (LuaJIT through ffi, Kotlin through JNI, a laptop program). It does no input or output of its
//! own: the caller reads and appends files, the kernel says what they mean and what to write.
//! Interface: qcore.h.

mod blur;
pub mod grow;
pub mod json;
pub mod sky;
pub mod state;

use json::{Map, Val};
use state::State;
use std::panic::{catch_unwind, AssertUnwindSafe};

/// Bytes owned by the kernel until `qcore_buf_free`. ok = 0: the bytes are an error message.
#[repr(C)]
pub struct QBuf {
    ptr: *mut u8,
    len: usize,
    ok: i32,
}

fn buf(r: state::Result<Vec<u8>>) -> QBuf {
    let (v, ok) = match r { Ok(v) => (v, 1), Err(e) => (e.into_bytes(), 0) };
    let b = v.into_boxed_slice();
    let len = b.len();
    QBuf { ptr: Box::into_raw(b) as *mut u8, len, ok }
}

/// A bug in here must not unwind into C.
fn guarded(f: impl FnOnce() -> state::Result<Vec<u8>>) -> QBuf {
    buf(catch_unwind(AssertUnwindSafe(f)).unwrap_or_else(|_| Err("kernel error".into())))
}

unsafe fn bytes<'a>(p: *const u8, len: usize) -> &'a [u8] {
    if p.is_null() || len == 0 { &[] } else { std::slice::from_raw_parts(p, len) }
}

fn labels(b: &[u8]) -> state::Result<Map> {
    if b.is_empty() { return Ok(Map::new()) }
    match json::decode(b) {
        Some(Some(Val::Map(m))) => Ok(m),
        Some(Some(Val::List(l))) if l.is_empty() => Ok(Map::new()),
        _ => Err("labels must be a JSON map".into()),
    }
}

#[no_mangle]
pub extern "C" fn qcore_new() -> *mut State { Box::into_raw(Box::new(State::new())) }

/// # Safety
/// `s` comes from `qcore_new` and is not used afterwards.
#[no_mangle]
pub unsafe extern "C" fn qcore_free(s: *mut State) {
    if !s.is_null() { drop(Box::from_raw(s)) }
}

/// # Safety
/// `b` comes from this library and is freed once.
#[no_mangle]
pub unsafe extern "C" fn qcore_buf_free(b: QBuf) {
    if !b.ptr.is_null() { drop(Box::from_raw(std::ptr::slice_from_raw_parts_mut(b.ptr, b.len))) }
}

/// # Safety
/// `s` is a live state, `text` has `len` bytes, `used` is null or writable.
#[no_mangle]
pub unsafe extern "C" fn qcore_feed(s: *mut State, text: *const u8, len: usize, used: *mut usize) -> i64 {
    let (s, text) = (&mut *s, bytes(text, len));
    match catch_unwind(AssertUnwindSafe(|| s.feed(text))) {
        Ok((fresh, n)) => {
            if !used.is_null() { *used = n }
            fresh as i64
        }
        Err(_) => -1,
    }
}

/// # Safety
/// `s` is a live state.
#[no_mangle]
pub unsafe extern "C" fn qcore_phi(s: *const State) -> u64 { (*s).phi }

/// # Safety
/// `s` is a live state.
#[no_mangle]
pub unsafe extern "C" fn qcore_count(s: *const State) -> u64 { (*s).len() as u64 }

/// # Safety
/// `s` is a live state.
#[no_mangle]
pub unsafe extern "C" fn qcore_damaged(s: *const State) -> u64 { (*s).damaged }

/// # Safety
/// `s` is a live state.
#[no_mangle]
pub unsafe extern "C" fn qcore_state(s: *const State, n: i64) -> QBuf {
    let s = &*s;
    guarded(|| {
        let mut out = Vec::new();
        if n < 0 { json::map(s.now(), &mut out) } else { json::map(&s.at(n as usize), &mut out) }
        Ok(out)
    })
}

/// # Safety
/// `s` is a live state; every pointer has the length given beside it.
#[no_mangle]
pub unsafe extern "C" fn qcore_commit(s: *const State, by: *const u8, by_len: usize, changes: *const u8, changes_len: usize,
    label: *const u8, label_len: usize, t: i64) -> QBuf {
    let (s, by, changes, label) = (&*s, bytes(by, by_len), bytes(changes, changes_len), bytes(label, label_len));
    guarded(|| {
        let changes = json::decode(changes).flatten().filter(|v| matches!(v, Val::List(_))).ok_or("changes must be a JSON list")?;
        s.commit(by, &changes, &labels(label)?, u64::try_from(t).ok())
    })
}

/// # Safety
/// `s` is a live state; every pointer has the length given beside it.
#[no_mangle]
pub unsafe extern "C" fn qcore_undo(s: *const State, by: *const u8, by_len: usize, id: *const u8, id_len: usize,
    label: *const u8, label_len: usize, t: i64) -> QBuf {
    let (s, by, id, label) = (&*s, bytes(by, by_len), bytes(id, id_len), bytes(label, label_len));
    guarded(|| s.undo(by, if id.is_empty() { None } else { Some(id) }, &labels(label)?, u64::try_from(t).ok()))
}

/// # Safety
/// `s` is a live state; every pointer has the length given beside it.
#[no_mangle]
pub unsafe extern "C" fn qcore_restore(s: *const State, by: *const u8, by_len: usize, name: *const u8, name_len: usize,
    label: *const u8, label_len: usize, t: i64) -> QBuf {
    let (s, by, name, label) = (&*s, bytes(by, by_len), bytes(name, name_len), bytes(label, label_len));
    guarded(|| s.restore(by, name, &labels(label)?, u64::try_from(t).ok()))
}

/// The gradient that stands for paper: w x h pixels of 4 bytes, without gaps, into `out`. Colours are 0xRRGGBB.
/// # Safety
/// `out` has room for 4 * w * h bytes.
#[no_mangle]
pub unsafe extern "C" fn qcore_sky(out: *mut u8, w: usize, h: usize, top: u32, bottom: u32) {
    if out.is_null() || w == 0 || h == 0 { return }
    let c = |v: u32| [(v >> 16 & 255) as f32, (v >> 8 & 255) as f32, (v & 255) as f32];
    sky::sky(std::slice::from_raw_parts_mut(out, 4 * w * h), w, h, c(top), c(bottom));
}

/// Copies a page of w x h pixels to the screen, with the gradient where it is white.
/// mode: 0 day, 1 night, 2 night with a page whose colours are turned round already.
/// # Safety
/// Each buffer has h rows of its stride (in bytes), and every stride is at least 4 * w.
#[no_mangle]
pub unsafe extern "C" fn qcore_present(out: *mut u8, out_stride: usize, page: *const u8, page_stride: usize,
                                       sky_px: *const u8, sky_stride: usize, w: usize, h: usize, mode: i32) {
    if out.is_null() || page.is_null() || sky_px.is_null() { return }
    let mode = match mode { 0 => sky::Mode::Day, 1 => sky::Mode::Night, _ => sky::Mode::Turned };
    for y in 0..h {
        sky::row(std::slice::from_raw_parts_mut(out.add(y * out_stride), 4 * w),
                 std::slice::from_raw_parts(page.add(y * page_stride), 4 * w),
                 std::slice::from_raw_parts(sky_px.add(y * sky_stride), 4 * w), mode);
    }
}

/// Puts w x h pixels into the shade behind a question: light = 144 … 255 of 255, or 1: these colours stay as they are.
/// # Safety
/// `page` has h rows of `stride` bytes, at least 4 * w each.
#[no_mangle]
pub unsafe extern "C" fn qcore_shade(page: *mut u8, stride: usize, w: usize, h: usize, light: u8) {
    if page.is_null() { return }
    for y in 0..h {
        for p in std::slice::from_raw_parts_mut(page.add(y * stride), 4 * w).chunks_exact_mut(4) { p[3] = light }
    }
}

/// Draws the part `from` of the w x h picture into the place `to` of `out`, which is as big. Rectangles: x, y, w, h.
/// # Safety
/// Both have h rows of their stride (in bytes), at least 4 * w, and do not overlap; from and to are four numbers.
#[no_mangle]
pub unsafe extern "C" fn qcore_grow(out: *mut u8, out_stride: usize, picture: *const u8, picture_stride: usize, w: i32, h: i32,
                                    from: *const i32, to: *const i32, radius: i32, seen: u32) {
    if out.is_null() || picture.is_null() || from.is_null() || to.is_null() || w <= 0 || h <= 0 { return }
    let rect = |p: *const i32| -> grow::Rect { [*p, *p.add(1), *p.add(2), *p.add(3)] };
    let size = |stride: usize| stride * (h as usize - 1) + 4 * w as usize;
    let picture = grow::Pixels { data: std::slice::from_raw_parts(picture, size(picture_stride)), stride: picture_stride };
    grow::grow(std::slice::from_raw_parts_mut(out, size(out_stride)), out_stride, w, h, &picture, rect(from), rect(to), radius,
               seen.min(256));
}

/// Blurs w x h pixels in place. sigma: the width of the blur in pixels. spans: null, or 2 * h numbers, the part of each row that is written.
/// # Safety
/// `out` has h rows of `stride` bytes, at least 4 * w each.
#[no_mangle]
pub unsafe extern "C" fn qcore_blur(out: *mut u8, stride: usize, w: usize, h: usize, sigma: f32, spans: *const i32) {
    if out.is_null() || w == 0 || h == 0 || stride < 4 * w { return }
    let spans = if spans.is_null() { &[][..] } else { std::slice::from_raw_parts(spans, 2 * h) };
    blur::blur(std::slice::from_raw_parts_mut(out, stride * (h - 1) + 4 * w), stride, w, h, sigma, spans);
}
