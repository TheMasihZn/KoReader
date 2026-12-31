// UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
//! What opens or closes, at any size on its way: the whole picture of it, smaller, never cut (functions/motionRules.function).

/// x, y, w, h in pixels.
pub type Rect = [i32; 4];

/// A picture with its bytes in a row.
pub struct Pixels<'a> { pub data: &'a [u8], pub stride: usize }

/// `f` = 0 … 256 of b, the rest of a, for the four bytes of a pixel at once.
#[inline(always)]
fn mix(a: u32, b: u32, f: u32) -> u32 {
    let m = 0x00ff_00ff;
    let low = ((a & m) * (256 - f) + (b & m) * f) >> 8 & m;
    let high = ((a >> 8 & m) * (256 - f) + (b >> 8 & m) * f) & !m;
    low | high
}

#[inline(always)]
fn at(row: &[u8], x: usize) -> u32 { u32::from_le_bytes(row[4 * x..4 * x + 4].try_into().unwrap()) }

/// How far a round corner of radius r cuts into row i.
fn cut(r: i32, i: i32) -> i32 {
    if i >= r { return 0 }
    let (r, y) = (r as f32, r as f32 - i as f32 - 0.5);
    (r - (r * r - y * y).max(0.0).sqrt()).round() as i32
}

/// Draws the part `from` of `picture` into the place `to` of `out`, w x h pixels big, over what is there:
/// `seen` = 0 … 256. What lies outside of `out` is left away.
pub fn grow(out: &mut [u8], stride: usize, w: i32, h: i32, picture: &Pixels, from: Rect, to: Rect, radius: i32, seen: u32) {
    let ([sx, sy, sw, sh], [dx, dy, dw, dh]) = (from, to);
    if sw <= 0 || sh <= 0 || dw <= 0 || dh <= 0 || sx < 0 || sy < 0 || sx + sw > w || sy + sh > h { return }
    let radius = radius.min(dw / 2).min(dh / 2);
    // the middle of a pixel there is the middle of a pixel here; 8 bits behind the point
    let place = |i: i32, long: i32, short: i32| -> (usize, u32) {
        let v = (((2 * i as i64 + 1) * long as i64 * 128) / short as i64 - 128).clamp(0, (long as i64 - 1) * 256);
        ((v >> 8) as usize, (v & 255) as u32)
    };
    let columns: Vec<(usize, u32)> = (0..dw).map(|i| place(i, sw, dw)).collect();
    let mut last: Option<(usize, usize, i32, i32)> = None; // a row whose picture is the same above and below: its picture row, its place in out, a, b
    for i in 0..dh {
        let y = dy + i;
        if y < 0 || y >= h { continue }
        let (j, fy) = place(i, sh, dh);
        let row = |j: usize| {
            let start = (sy as usize + j) * picture.stride + 4 * sx as usize;
            &picture.data[start..start + 4 * sw as usize]
        };
        let (upper, lower) = (row(j), row((j + 1).min(sh as usize - 1)));
        let c = cut(radius, i.min(dh - 1 - i));
        let (a, b) = (c.max(-dx), (dw - c).min(w - dx));
        if a >= b { continue }
        let start = y as usize * stride + 4 * (dx + a) as usize;
        let long = 4 * (b - a) as usize;
        // paper between two lines of words: the row drawn before it is copied, not worked out again
        let even = seen >= 256 && upper == lower;
        if let Some((k, at, la, lb)) = last {
            if even && la == a && lb == b && row(k) == upper {
                out.copy_within(at..at + long, start);
                continue;
            }
        }
        last = if even { Some((j, start, a, b)) } else { None };
        let line = &mut out[start..start + long];
        if seen >= 256 && sw == dw && sh == dh {
            line.copy_from_slice(&upper[4 * a as usize..4 * b as usize]);
            continue;
        }
        for (o, &(x, fx)) in line.chunks_exact_mut(4).zip(&columns[a as usize..b as usize]) {
            let x1 = (x + 1).min(sw as usize - 1);
            let (p, q, r, s) = (at(upper, x), at(upper, x1), at(lower, x), at(lower, x1));
            let v = if p == q && p == r && p == s { p } else { mix(mix(p, q, fx), mix(r, s, fx), fy) };
            let v = if seen < 256 { mix(u32::from_le_bytes((&*o).try_into().unwrap()), v, seen) } else { v };
            o.copy_from_slice(&v.to_le_bytes());
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn picture(w: usize, h: usize) -> Vec<u8> {
        (0..w * h).flat_map(|i| [(i % w * 4) as u8, (i / w * 4) as u8, 9, 255]).collect()
    }

    #[test]
    fn at_full_size_it_is_the_picture() {
        let p = picture(40, 30);
        let mut o = vec![0; p.len()];
        let r = [5, 4, 20, 16];
        grow(&mut o, 160, 40, 30, &Pixels { data: &p, stride: 160 }, r, r, 0, 256);
        for y in 0..30 { for x in 0..40 { for c in 0..4 {
            let inside = (5..25).contains(&x) && (4..20).contains(&y);
            let i = (y * 40 + x) * 4 + c;
            assert_eq!(o[i], if inside { p[i] } else { 0 });
        } } }
    }

    #[test]
    fn smaller_shows_all_of_it() {
        let p = picture(40, 30);
        let mut o = vec![0; p.len()];
        grow(&mut o, 160, 40, 30, &Pixels { data: &p, stride: 160 }, [0, 0, 40, 30], [10, 9, 20, 15], 0, 256);
        let px = |x: usize, y: usize| (o[(y * 40 + x) * 4] as i32, o[(y * 40 + x) * 4 + 1] as i32);
        assert!(px(10, 9).0 <= 4 && px(10, 9).1 <= 4 && px(29, 23).0 >= 150 && px(29, 23).1 >= 108);
        assert_eq!(px(9, 12), (0, 0));
        assert_eq!(px(30, 12), (0, 0));
    }

    /// Every pixel by itself, as it was before equal ones were copied.
    fn by_itself(out: &mut [u8], w: i32, h: i32, p: &[u8], [sx, sy, sw, sh]: Rect, [dx, dy, dw, dh]: Rect, radius: i32, seen: u32) {
        let radius = radius.min(dw / 2).min(dh / 2);
        let place = |i: i32, long: i32, short: i32| {
            let v = ((2 * i + 1) * long * 128 / short - 128).clamp(0, (long - 1) * 256);
            (v >> 8, (v & 255) as u32)
        };
        for i in 0..dh { for k in 0..dw {
            let (x, y, c) = (dx + k, dy + i, cut(radius, i.min(dh - 1 - i)));
            if x < 0 || y < 0 || x >= w || y >= h || k < c || k >= dw - c { continue }
            let ((a, fx), (b, fy)) = (place(k, sw, dw), place(i, sh, dh));
            let px = |a: i32, b: i32| at(p, ((sy + b.min(sh - 1)) * w + sx + a.min(sw - 1)) as usize);
            let v = mix(mix(px(a, b), px(a + 1, b), fx), mix(px(a, b + 1), px(a + 1, b + 1), fx), fy);
            let o = ((y * w + x) * 4) as usize;
            let v = if seen < 256 { mix(at(&out[o..], 0), v, seen) } else { v };
            out[o..o + 4].copy_from_slice(&v.to_le_bytes());
        } }
    }

    #[test]
    fn copied_rows_are_the_same_as_ones_worked_out() {
        let (w, h) = (90, 120);
        let mut p = vec![255; w * h * 4]; // paper with lines of "words" and one line down the side
        for y in 0..h { for x in 0..w { if y % 17 < 6 && (x * 7 + y * 3) % 11 < 4 || x == 70 { p[(y * w + x) * 4..][..3].copy_from_slice(&[x as u8, y as u8, 40]) } } }
        for (to, radius, seen) in [([5, 6, 60, 80], 8, 256), ([-9, -20, 85, 119], 8, 256), ([20, 60, 80, 100], 5, 256), ([5, 6, 60, 80], 8, 90), ([0, 0, 90, 120], 0, 256), ([3, 0, 40, 200], 4, 256)] {
            let mut a: Vec<u8> = (0..w * h * 4).map(|i| (i * 31 % 251) as u8).collect();
            let mut b = a.clone();
            grow(&mut a, w * 4, w as i32, h as i32, &Pixels { data: &p, stride: w * 4 }, [0, 0, 90, 120], to, radius, seen);
            by_itself(&mut b, w as i32, h as i32, &p, [0, 0, 90, 120], to, radius, seen);
            assert!(a == b, "{to:?} {seen}");
        }
    }

    #[test]
    fn half_outside_and_half_seen_is_fine() {
        let p = vec![200; 40 * 30 * 4];
        let mut o = vec![100; p.len()];
        grow(&mut o, 160, 40, 30, &Pixels { data: &p, stride: 160 }, [0, 0, 40, 30], [-10, 20, 30, 22], 4, 128);
        assert_eq!((o[(29 * 40) * 4], o[(29 * 40 + 20) * 4]), (150, 100));
    }
}
