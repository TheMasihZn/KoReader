// UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
//! What lies behind the keyboard or a touch area, blurred in its place on the screen (functions/keyboardBlur.function).
//! Nothing is kept: the working rows live only as long as one call. Pixels are four bytes, red, green, blue and light (sky.rs).

/// Three boxes one after the other are nearly a normal distribution. A box reaches n whole pixels to each side and the share
/// f of one more, so that every strength in between exists. Answers n and f for the variance of one box.
pub fn reach(v: f32) -> (usize, f32) {
    let (mut n, mut squares) = (0_usize, 0.0_f32); // squares: 1 + 4 + … + n²
    loop {
        let next = ((n + 1) * (n + 1)) as f32;
        if 2.0 * (squares + next) / (2 * n + 3) as f32 > v { break }
        squares += next;
        n += 1;
    }
    let (side, wide) = (((n + 1) * (n + 1)) as f32, (2 * n + 1) as f32);
    (n, ((v * wide - 2.0 * squares) / (2.0 * (side - v))).clamp(0.0, 1.0))
}

/// How many pixels go together to one before the boxes run: 1, 2, 4 or 8. A strong blur needs no single pixels.
pub fn step(sigma: f32) -> usize { if sigma < 2.5 { 1 } else if sigma < 5.0 { 2 } else if sigma < 11.0 { 4 } else { 8 } }

/// Beyond an edge the picture goes on as in a mirror, so that no edge line is drawn out.
fn mirror(i: isize, n: usize) -> usize {
    let i = i.rem_euclid(2 * n as isize) as usize;
    if i < n { i } else { 2 * n - 1 - i }
}

type Px = [f32; 4]; // the fourth is not used: four numbers fit the processor's vectors

/// One box over `n` lines of `len` pixels side by side: line i of the answer is the mean of the lines around i.
fn lines(from: &[Px], to: &mut [Px], len: usize, r: (usize, f32), sum: &mut [Px]) {
    let (n, f) = r;
    let last = from.len() / len - 1;
    let line = |i: isize| { let i = mirror(i, last + 1); &from[i * len..(i + 1) * len] };
    let share = 1.0 / ((2 * n + 1) as f32 + 2.0 * f);
    sum.fill([0.0; 4]);
    for k in -(n as isize)..=n as isize {
        for (s, p) in sum.iter_mut().zip(line(k)) { for c in 0..4 { s[c] += p[c] } }
    }
    for i in 0..=last {
        let (a, b) = (line(i as isize - n as isize - 1), line((i + n + 1) as isize));
        let out = line(i as isize - n as isize);
        let row = &mut to[i * len..(i + 1) * len];
        for ((((to, sum), a), b), out) in row.iter_mut().zip(sum.iter_mut()).zip(a).zip(b).zip(out) {
            for c in 0..4 {
                to[c] = (sum[c] + f * (a[c] + b[c])) * share;
                sum[c] += b[c] - out[c];
            }
        }
    }
}

fn turn(from: &[Px], to: &mut [Px], w: usize) {
    let h = from.len() / w;
    for y0 in (0..h).step_by(16) { // small squares stay in the processor's cache
        for x0 in (0..w).step_by(16) {
            for y in y0..(y0 + 16).min(h) { for x in x0..(x0 + 16).min(w) { to[x * h + y] = from[y * w + x] } }
        }
    }
}

/// The weights of three boxes together, from the middle outwards.
fn weights((n, f): (usize, f32)) -> Vec<f32> {
    let one: Vec<f32> = std::iter::once(f).chain(std::iter::repeat_n(1.0, 2 * n + 1)).chain(std::iter::once(f)).collect();
    let fold = |a: &[f32]| {
        let mut out = vec![0.0; a.len() + one.len() - 1];
        for (i, a) in a.iter().enumerate() { for (j, b) in one.iter().enumerate() { out[i + j] += a * b } }
        out
    };
    let all = fold(&fold(&one));
    let mut half: Vec<f32> = all[all.len() / 2..].to_vec();
    half.truncate(half.iter().rposition(|v| *v > 0.001 * half[0]).unwrap_or(0) + 1);
    let sum = 2.0 * half.iter().sum::<f32>() - half[0];
    half.iter().map(|v| v / sum).collect()
}

/// A weak blur looks at so few neighbours that they are weighed directly, one row at a time.
fn narrow(px: &mut [u8], stride: usize, w: usize, h: usize, r: (usize, f32), spans: &[i32]) {
    let k = weights(r);
    let (n, len) = (k.len() - 1, 4 * w);
    // `rows` holds the 2 n + 1 rows around y, each blurred along itself already
    let mut rows = vec![0.0_f32; (2 * n + 1) * len];
    let mut wide = vec![0.0_f32; len + 8 * n];
    let mut row = vec![0.0_f32; len];
    let mut along = |line: &[u8], out: &mut [f32]| {
        for (i, p) in line.iter().enumerate() { wide[4 * n + i] = *p as f32 }
        for i in 0..n {
            let (a, b) = (4 * mirror(i as isize - n as isize, w), 4 * mirror((w + i) as isize, w));
            for c in 0..4 { wide[4 * i + c] = line[a + c] as f32; wide[4 * (n + w + i) + c] = line[b + c] as f32 }
        }
        for (o, p) in out.iter_mut().zip(&wide[4 * n..]) { *o = p * k[0] }
        for (d, k) in k.iter().enumerate().skip(1) {
            for ((o, a), b) in out.iter_mut().zip(&wide[4 * (n - d)..]).zip(&wide[4 * (n + d)..]) { *o += (a + b) * k }
        }
    };
    let slot = |y: usize| y % (2 * n + 1) * len;
    let row_at = |y: isize| slot(mirror(y, h)); // never further from y than n, so it is still there
    for y in 0..=n.min(h - 1) { along(&px[y * stride..][..len], &mut rows[slot(y)..][..len]) }
    for y in 0..h {
        if y > 0 && y + n < h { along(&px[(y + n) * stride..][..len], &mut rows[slot(y + n)..][..len]) }
        for (o, p) in row.iter_mut().zip(&rows[slot(y)..][..len]) { *o = p * k[0] + 0.5 }
        for (d, k) in k.iter().enumerate().skip(1) {
            let (a, b) = (row_at(y as isize - d as isize), row_at((y + d) as isize));
            for ((o, a), b) in row.iter_mut().zip(&rows[a..][..len]).zip(&rows[b..][..len]) { *o += (a + b) * k }
        }
        let (x0, x1) = span(spans, y, w);
        if x1 <= x0 { continue }
        for (o, p) in px[y * stride..][4 * x0..4 * x1].chunks_exact_mut(4).zip(row[4 * x0..].chunks_exact(4)) {
            for c in 0..3 { o[c] = p[c] as u8 }
            o[3] = 255;
        }
    }
}

fn span(spans: &[i32], y: usize, w: usize) -> (usize, usize) {
    match spans.get(2 * y..2 * y + 2) {
        Some(s) => (s[0].clamp(0, w as i32) as usize, s[1].clamp(0, w as i32) as usize),
        None => (0, w),
    }
}

/// Blurs the w x h pixels in place. sigma: the width of the blur in pixels, 0 changes nothing. spans: for each row the part
/// x0 … x1 that is written, for areas that are no rectangle; empty for all of it.
pub fn blur(px: &mut [u8], stride: usize, w: usize, h: usize, sigma: f32, spans: &[i32]) {
    if w == 0 || h == 0 || !sigma.is_finite() || sigma < 0.05 { return }
    let k = step(sigma);
    let (sw, sh, k2) = (w.div_ceil(k), h.div_ceil(k), (k * k) as f32);
    // putting pixels together and drawing them apart again blurs a little too
    let own = if k == 1 { 0.0 } else { (k2 - 1.0) / 12.0 + k2 / 6.0 };
    let r = reach(((sigma * sigma - own) / k2 / 3.0).max(0.0));

    if k == 1 { return narrow(px, stride, w, h, r, spans) }

    let mut a: Vec<Px> = vec![[0.0; 4]; sw * sh];
    for y in 0..h {
        let row = &px[y * stride..][..4 * w];
        let to = &mut a[y / k * sw..][..sw];
        for (cell, part) in to.iter_mut().zip(row.chunks(4 * k)) {
            let mut s = [0_u32; 3];
            for p in part.chunks_exact(4) { for c in 0..3 { s[c] += p[c] as u32 } }
            for c in 0..3 { cell[c] += s[c] as f32 }
        }
    }
    if k > 1 {
        for y in 0..sh {
            let rows = k.min(h - y * k);
            for x in 0..sw {
                let n = 1.0 / (rows * k.min(w - x * k)) as f32;
                for c in 0..3 { a[y * sw + x][c] *= n }
            }
        }
    }
    let mut b = a.clone();
    let mut sum = vec![[0.0; 4]; sw.max(sh)];
    for _ in 0..3 { lines(&a, &mut b, sw, r, &mut sum[..sw]); std::mem::swap(&mut a, &mut b) }
    turn(&a, &mut b, sw);
    for _ in 0..3 { lines(&b, &mut a, sh, r, &mut sum[..sh]); std::mem::swap(&mut a, &mut b) }
    turn(&b, &mut a, sh);

    // drawn apart again: between the middles of the cells in a straight line
    let place = |i: usize, n: usize| -> (usize, usize, f32) {
        let t = ((i as f32 + 0.5) / k as f32 - 0.5).clamp(0.0, (n - 1) as f32);
        let l = t as usize;
        (l, (l + 1).min(n - 1), t - l as f32)
    };
    let across: Vec<_> = (0..w).map(|x| place(x, sw)).collect();
    let mut row: Vec<Px> = vec![[0.0; 4]; sw];
    for y in 0..h {
        let (x0, x1) = span(spans, y, w);
        if x1 <= x0 { continue }
        let (u, v, t) = place(y, sh);
        for ((r, a), b) in row.iter_mut().zip(&a[u * sw..]).zip(&a[v * sw..]) { for c in 0..4 { r[c] = a[c] + (b[c] - a[c]) * t + 0.5 } }
        let out = &mut px[y * stride..][4 * x0..4 * x1];
        for (o, &(l, m, t)) in out.chunks_exact_mut(4).zip(&across[x0..x1]) {
            let (p, q) = (&row[l], &row[m]);
            for c in 0..4 { o[c] = (p[c] + (q[c] - p[c]) * t) as u8 }
            o[3] = 255;
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn page(w: usize, h: usize) -> Vec<u8> {
        (0..w * h).flat_map(|i| { let v = if (i % w / 3 + i / w / 5) % 2 == 0 { 0 } else { 255 }; [v, v / 2, 255 - v, 255] }).collect()
    }

    #[test]
    fn a_point_spreads_by_sigma() {
        for sigma in [0.7_f32, 2.0, 3.9, 4.1, 7.9, 8.1, 15.0, 17.0, 40.0] {
            let n = 401;
            let mut px = vec![0_u8; 4 * n * 8];
            for y in 0..8 { for x in 0..n { if x >= n / 2 { px[4 * (y * n + x)] = 255 } } } // an edge: its slope is the blur's shape
            blur(&mut px, 4 * n, n, 8, sigma, &[]);
            let v: Vec<f32> = (0..n).map(|x| px[4 * (4 * n + x)] as f32).collect();
            let (mut m, mut s) = (0.0, 0.0);
            for x in 1..n { let d = (v[x] - v[x - 1]) / 255.0; m += d * x as f32 }
            for x in 1..n { let d = (v[x] - v[x - 1]) / 255.0; s += d * (x as f32 - m).powi(2) }
            assert!((s.sqrt() - sigma).abs() < 0.08 * sigma + 0.15, "sigma {sigma}: {}", s.sqrt());
        }
    }

    #[test]
    fn every_strength_is_a_small_step_from_the_one_before() {
        let (w, h) = (160, 90);
        let mut last: Option<Vec<u8>> = None;
        for i in 1..400 {
            let mut px = page(w, h);
            blur(&mut px, 4 * w, w, h, i as f32 * 0.05, &[]);
            if let Some(l) = &last {
                let most = px.iter().zip(l).map(|(a, b)| a.abs_diff(*b)).max().unwrap();
                assert!(most <= 24, "sigma {}: {most}", i as f32 * 0.05);
            }
            last = Some(px);
        }
    }

    /// cargo test --release -- --ignored --nocapture how_long
    #[test]
    #[ignore]
    fn how_long() {
        let (w, h) = (1304, 640);
        for sigma in [0.5, 1.0, 2.0, 4.0, 8.0, 12.0, 24.0, 48.0] {
            let mut px = page(w, h);
            let t = std::time::Instant::now();
            for _ in 0..10 { blur(&mut px, 4 * w, w, h, sigma, &[]) }
            println!("{w} x {h}, sigma {sigma}: {:.2} ms", t.elapsed().as_secs_f64() * 100.0);
        }
    }

    #[test]
    fn keeps_the_colour_and_what_is_outside() {
        let mut even = vec![200_u8; 4 * 50 * 30];
        blur(&mut even, 200, 50, 30, 9.0, &[]);
        assert!(even.chunks(4).all(|p| p[..3] == [200; 3]));
        let (w, h) = (64, 40);
        let before = page(w, h);
        let mut px = before.clone();
        let spans: Vec<i32> = (0..h as i32).flat_map(|y| [y, 40]).collect();
        blur(&mut px, 4 * w, w, h, 5.0, &spans);
        for y in 0..h { for x in 0..w {
            let i = 4 * (y * w + x);
            if x < y || x >= 40 { assert_eq!(px[i..i + 4], before[i..i + 4]) }
        } }
        let mut none = before.clone();
        blur(&mut none, 4 * w, w, h, 0.0, &[]);
        assert_eq!(none, before);
    }
}
