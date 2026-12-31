// UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
//! The look of UniOS on its way to the screen: paper is a gradient, not white (functions/skyTheme.function).
//! Programs paint black on white as always; here white becomes the gradient, so nothing on the screen can stay white.
//! Pixels are four bytes, red, green, blue, and "light": 255, or 144 … 254 for what lies in the shade behind a question,
//! or PURE for a colour that is shown exactly as it is (a colour picker).

/// The gradient, from `a` at the top to `b` at the bottom, brighter around a point at the upper right.
/// The noise of half a step hides the steps between 256 colours.
pub fn sky(out: &mut [u8], w: usize, h: usize, a: [f32; 3], b: [f32; 3]) {
    let mut seed = 0x9e37_79b9_u32;
    for r in 0..h {
        let v = r as f32 / h as f32;
        for c in 0..w {
            let g = (c as f32 / w as f32 - 0.72) * w as f32 / h as f32;
            let t = (v * 0.82 + 0.18 * ((g * g + (v - 0.1) * (v - 0.1)).sqrt() * 1.3).min(1.0)).clamp(0.0, 1.0);
            let k = t * t * (3.0 - 2.0 * t);
            seed ^= seed << 13;
            seed ^= seed >> 17;
            seed ^= seed << 5;
            let n = (seed >> 8) as f32 / 16_777_216.0;
            let p = &mut out[(r * w + c) * 4..][..4];
            for i in 0..3 { p[i] = (a[i] + (b[i] - a[i]) * k + n) as u8 }
            p[3] = 255;
        }
    }
}

/// The fourth byte of a pixel that the gradient does not touch.
pub const PURE: u8 = 1;

#[inline(always)]
fn div255(x: u16) -> u16 { (x + 128 + ((x + 128) >> 8)) >> 8 } // 255 * 255 + 383 still fits

/// How a page is to be read.
#[derive(Clone, Copy, PartialEq)]
pub enum Mode {
    /// Paper becomes the sky, ink stays.
    Day,
    /// Paper becomes the sky, black ink white.
    Night,
    /// As Night, for a page whose colours were turned round while it was painted.
    Turned,
}

/// Bytes looked at in one go: 16 pixels.
const BLOCK: usize = 64;

/// One row. A pixel depends only on its page and its sky, so a block like the one before it is copied, not worked out again:
/// most of a page is paper (functions/savings.function has the measured times).
pub fn row(out: &mut [u8], page: &[u8], sky: &[u8], mode: Mode) {
    let (len, mut from) = (page.len(), 0); // from: the first byte not yet worked out
    for at in (BLOCK..len / BLOCK * BLOCK).step_by(BLOCK) {
        let b = at - BLOCK;
        if page[b..at] == page[at..at + BLOCK] && sky[b..at] == sky[at..at + BLOCK] {
            if from < at { worked_out(&mut out[from..at], &page[from..at], &sky[from..at], mode) }
            out.copy_within(b..at, at);
            from = at + BLOCK;
        }
    }
    worked_out(&mut out[from..len], &page[from..], &sky[from..len], mode);
}

fn worked_out(out: &mut [u8], page: &[u8], sky: &[u8], mode: Mode) {
    match mode { // three loops without a question inside, which the compiler turns into vector code
        Mode::Day => mixed(out, page, sky, |p, s| div255(p * s), 0),
        Mode::Night => mixed(out, page, sky, |p, s| s + div255((255 - p) * (255 - s)), 255),
        Mode::Turned => mixed(out, page, sky, |p, s| s + div255(p * (255 - s)), 0),
    }
}

#[inline(always)]
fn mixed(out: &mut [u8], page: &[u8], sky: &[u8], f: impl Fn(u16, u16) -> u16, turn: u8) {
    let mix = |p: u8, s: u8, l: u16| -> u8 {
        div255(f(p as u16, s as u16) * l) as u8
    };
    for ((o, p), s) in out.chunks_exact_mut(4).zip(page.chunks_exact(4)).zip(sky.chunks_exact(4)) {
        let l = if p[3] >= 144 { p[3] as u16 } else { 255 };
        o[0] = mix(p[0], s[0], l);
        o[1] = mix(p[1], s[1], l);
        o[2] = mix(p[2], s[2], l);
        o[3] = 255;
    }
    // apart from the loop above, which stays without a question; few rows have such a pixel
    if page.chunks_exact(4).fold(false, |any, p| any | (p[3] == PURE)) {
        for (o, p) in out.chunks_exact_mut(4).zip(page.chunks_exact(4)).filter(|(_, p)| p[3] == PURE) {
            for i in 0..3 { o[i] = p[i] ^ turn }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const A: [f32; 3] = [10.0, 16.0, 32.0];
    const B: [f32; 3] = [14.0, 30.0, 66.0];

    #[test]
    fn the_sky_goes_from_a_to_b() {
        let (w, h) = (40, 80);
        let mut s = vec![0; w * h * 4];
        sky(&mut s, w, h, A, B);
        assert!(s[2] < 40 && s[(w * h - 1) * 4 + 2] > 58);
        for y in 1..h { // smooth: no step bigger than the noise
            let (a, b) = (s[((y - 1) * w + 5) * 4 + 2] as i32, s[(y * w + 5) * 4 + 2] as i32);
            assert!((a - b).abs() <= 2, "row {y}: {a} {b}");
        }
    }

    #[test]
    fn a_copied_block_is_the_same_as_one_worked_out() {
        let mut seed = 7_u32;
        let mut next = || { seed = seed.wrapping_mul(1_103_515_245).wrapping_add(12_345); (seed >> 16) as u8 };
        for w in [1, 15, 16, 17, 64, 1080, 1083] {
            for mode in [Mode::Day, Mode::Night, Mode::Turned] {
                for flat in [true, false] {
                    let sky: Vec<u8> = (0..w).flat_map(|_| if flat { [12, 20, 50, 255] } else { [12 + next() % 2, 20, 50, 255] }).collect();
                    let mut page = Vec::new(); // paper, with a coloured, shaded or pure pixel now and then
                    for _ in 0..w { page.extend(if next() % 40 == 0 { [next(), next(), next(), [255, 173, PURE, 0][next() as usize % 4]] } else { [255; 4] }) }
                    let (mut fast, mut slow) = (vec![9; w * 4], vec![9; w * 4]);
                    row(&mut fast, &page, &sky, mode);
                    worked_out(&mut slow, &page, &sky, mode);
                    assert!(fast == slow, "{w} pixels, flat {flat}");
                }
            }
        }
    }

    #[test]
    fn a_pure_colour_stays() {
        let mut o = [0; 8];
        let sky = [12, 20, 50, 255, 12, 20, 50, 255];
        row(&mut o, &[0, 0, 0, PURE, 200, 100, 7, PURE], &sky, Mode::Day);
        assert_eq!(o, [0, 0, 0, 255, 200, 100, 7, 255]);
        row(&mut o, &[0, 0, 0, PURE, 200, 100, 7, PURE], &sky, Mode::Turned);
        assert_eq!(o, [0, 0, 0, 255, 200, 100, 7, 255]);
        row(&mut o, &[255, 255, 255, PURE, 55, 155, 248, PURE], &sky, Mode::Night);
        assert_eq!(o, [0, 0, 0, 255, 200, 100, 7, 255]);
    }

    #[test]
    fn paper_is_sky_and_ink_stands_out() {
        let sky = [12, 20, 50, 255, 12, 20, 50, 255, 12, 20, 50, 255, 12, 20, 50, 255];
        let page = [255, 255, 255, 255, 0, 0, 0, 255, 255, 255, 255, 173, 255, 255, 255, 0];
        let mut o = [0; 16];
        row(&mut o, &page, &sky, Mode::Night);
        assert_eq!(o, [12, 20, 50, 255, 255, 255, 255, 255, 8, 14, 34, 255, 12, 20, 50, 255]);
        let turned: Vec<u8> = page.iter().enumerate().map(|(i, v)| if i % 4 == 3 { *v } else { 255 - v }).collect();
        let mut t = [0; 16];
        row(&mut t, &turned, &sky, Mode::Turned);
        assert_eq!(o, t);
        let sky = [214, 230, 247, 255, 214, 230, 247, 255, 214, 230, 247, 255, 214, 230, 247, 255];
        row(&mut o, &page, &sky, Mode::Day);
        assert_eq!(&o[..8], &[214, 230, 247, 255, 0, 0, 0, 255]);
    }
}
