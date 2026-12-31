// UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
//! JSON with one spelling per value, the same as `encode` and `decode` in apps/kos/qstate.lua.
//! Text is bytes: a log line that is not valid UTF-8 must come out as it went in.

use std::collections::BTreeMap;
use std::sync::Arc;

pub type Map = BTreeMap<Vec<u8>, Arc<Val>>;

#[derive(Clone, Debug, PartialEq)]
pub enum Val {
    Bool(bool),
    Num(f64),
    Str(Vec<u8>),
    List(Vec<Arc<Val>>),
    /// Never empty: an empty table is written `[]`, so it is read as an empty list.
    Map(Map),
}

pub const MAX_DEPTH: usize = 40;
/// Whole numbers below 2^53 are exact in every language that uses doubles.
pub const EXACT: f64 = 9007199254740992.0;

impl Val {
    pub fn str(s: &str) -> Val {
        Val::Str(s.as_bytes().to_vec())
    }

    pub fn map(m: Map) -> Val {
        if m.is_empty() { Val::List(Vec::new()) } else { Val::Map(m) }
    }

    /// The items of a list; a map or anything else has none.
    pub fn items(&self) -> &[Arc<Val>] {
        if let Val::List(v) = self { v } else { &[] }
    }

    pub fn is_table(&self) -> bool {
        matches!(self, Val::List(_) | Val::Map(_))
    }

    pub fn encode(&self, out: &mut Vec<u8>) {
        match self {
            Val::Bool(b) => out.extend_from_slice(if *b { b"true" } else { b"false" }),
            Val::Num(n) => out.extend_from_slice(number(*n).as_bytes()),
            Val::Str(s) => text(s, out),
            Val::List(v) => {
                out.push(b'[');
                for (i, item) in v.iter().enumerate() {
                    if i > 0 { out.push(b',') }
                    item.encode(out);
                }
                out.push(b']');
            }
            Val::Map(m) => map(m, out),
        }
    }
}

/// A map, keys in byte order; empty as `[]`.
pub fn map(m: &Map, out: &mut Vec<u8>) {
    if m.is_empty() {
        out.extend_from_slice(b"[]");
        return;
    }
    out.push(b'{');
    for (i, (k, v)) in m.iter().enumerate() {
        if i > 0 { out.push(b',') }
        text(k, out);
        out.push(b':');
        v.encode(out);
    }
    out.push(b'}');
}

pub fn text(s: &[u8], out: &mut Vec<u8>) {
    out.push(b'"');
    for &c in s {
        match c {
            b'"' => out.extend_from_slice(b"\\\""),
            b'\\' => out.extend_from_slice(b"\\\\"),
            b'\n' => out.extend_from_slice(b"\\n"),
            b'\r' => out.extend_from_slice(b"\\r"),
            b'\t' => out.extend_from_slice(b"\\t"),
            0..=31 | 127 => out.extend_from_slice(format!("\\u{:04x}", c).as_bytes()),
            _ => out.push(c),
        }
    }
    out.push(b'"');
}

/// C's "%.0f" for exact whole numbers, "%.17g" for the rest.
pub fn number(n: f64) -> String {
    if n == n.floor() && n.abs() < EXACT {
        return format!("{:.0}", n);
    }
    let sci = format!("{:.16e}", n);
    let (mantissa, exp) = sci.split_once('e').unwrap();
    let exp: i32 = exp.parse().unwrap();
    let trim = |s: &str| -> String {
        if s.contains('.') { s.trim_end_matches('0').trim_end_matches('.').to_string() } else { s.to_string() }
    };
    if !(-4..17).contains(&exp) {
        let sign = if exp < 0 { '-' } else { '+' };
        return format!("{}e{}{:02}", trim(mantissa), sign, exp.abs());
    }
    trim(&format!("{:.*}", (16 - exp) as usize, n))
}

struct Reader<'a> {
    s: &'a [u8],
    i: usize,
}

/// One whole JSON value. `None`: damaged. `Some(None)`: null.
pub fn decode(s: &[u8]) -> Option<Option<Val>> {
    let mut r = Reader { s, i: 0 };
    let v = r.value(0)?;
    r.skip();
    if r.i == s.len() { Some(v) } else { None }
}

impl Reader<'_> {
    fn peek(&self) -> u8 {
        self.s.get(self.i).copied().unwrap_or(0)
    }

    fn skip(&mut self) {
        while matches!(self.s.get(self.i), Some(b' ' | b'\t' | b'\r' | b'\n')) { self.i += 1 }
    }

    fn word(&mut self, w: &[u8]) -> bool {
        let hit = self.s[self.i..].starts_with(w);
        if hit { self.i += w.len() }
        hit
    }

    fn hex4(&self, at: usize) -> Option<u32> {
        let h = self.s.get(at..at + 4)?;
        if !h.iter().all(u8::is_ascii_hexdigit) { return None }
        u32::from_str_radix(std::str::from_utf8(h).ok()?, 16).ok()
    }

    fn string(&mut self) -> Option<Vec<u8>> {
        self.i += 1;
        let mut out = Vec::new();
        loop {
            let c = *self.s.get(self.i)?;
            self.i += 1;
            match c {
                b'"' => return Some(out),
                0..=31 | 127 => return None,
                b'\\' => {
                    let e = *self.s.get(self.i)?;
                    self.i += 1;
                    match e {
                        b'b' => out.push(8),
                        b'f' => out.push(12),
                        b'n' => out.push(b'\n'),
                        b'r' => out.push(b'\r'),
                        b't' => out.push(b'\t'),
                        b'"' | b'\\' | b'/' => out.push(e),
                        b'u' => {
                            let mut n = self.hex4(self.i)?;
                            self.i += 4;
                            if (0xD800..0xDC00).contains(&n) && self.s[self.i..].starts_with(b"\\u") {
                                if let Some(low) = self.hex4(self.i + 2).filter(|l| (0xDC00..0xE000).contains(l)) {
                                    n = 0x10000 + (n - 0xD800) * 1024 + low - 0xDC00;
                                    self.i += 6;
                                }
                            }
                            utf8(n, &mut out);
                        }
                        _ => return None,
                    }
                }
                _ => out.push(c),
            }
        }
    }

    fn value(&mut self, depth: usize) -> Option<Option<Val>> {
        if depth > MAX_DEPTH { return None }
        self.skip();
        match self.peek() {
            b'"' => return Some(Some(Val::Str(self.string()?))),
            b'{' => {
                let mut m = Map::new();
                self.i += 1;
                self.skip();
                if self.peek() == b'}' {
                    self.i += 1;
                    return Some(Some(Val::map(m)));
                }
                loop {
                    self.skip();
                    if self.peek() != b'"' { return None }
                    let k = self.string()?;
                    self.skip();
                    if self.peek() != b':' { return None }
                    self.i += 1;
                    match self.value(depth + 1)? {
                        Some(v) => { m.insert(k, Arc::new(v)); }
                        None => { m.remove(&k); }
                    }
                    self.skip();
                    let d = self.peek();
                    self.i += 1;
                    match d {
                        b'}' => return Some(Some(Val::map(m))),
                        b',' => {}
                        _ => return None,
                    }
                }
            }
            b'[' => {
                let mut v = Vec::new();
                self.i += 1;
                self.skip();
                if self.peek() == b']' {
                    self.i += 1;
                    return Some(Some(Val::List(v)));
                }
                loop {
                    v.push(Arc::new(self.value(depth + 1)??));
                    self.skip();
                    let d = self.peek();
                    self.i += 1;
                    match d {
                        b']' => return Some(Some(Val::List(v))),
                        b',' => {}
                        _ => return None,
                    }
                }
            }
            _ => {}
        }
        if self.i > self.s.len() { return None }
        if self.word(b"true") { return Some(Some(Val::Bool(true))) }
        if self.word(b"false") { return Some(Some(Val::Bool(false))) }
        if self.word(b"null") { return Some(None) }
        let start = self.i;
        let digits = |r: &mut Self| { let a = r.i; while r.peek().is_ascii_digit() { r.i += 1 } r.i > a };
        if self.peek() == b'-' { self.i += 1 }
        if !digits(self) { return None }
        if self.peek() == b'.' { self.i += 1 }
        digits(self);
        if matches!(self.peek(), b'e' | b'E') { self.i += 1 }
        if matches!(self.peek(), b'+' | b'-') { self.i += 1 }
        digits(self);
        let n: f64 = std::str::from_utf8(&self.s[start..self.i]).ok()?.parse().ok()?;
        if n.is_finite() { Some(Some(Val::Num(n))) } else { None }
    }
}

/// Lone surrogates are written as three bytes, as the Lua version does.
fn utf8(n: u32, out: &mut Vec<u8>) {
    let tail = |shift: u32| 0x80 | ((n >> shift) & 63) as u8;
    match n {
        0..=0x7F => out.push(n as u8),
        0x80..=0x7FF => out.extend_from_slice(&[0xC0 | (n >> 6) as u8, tail(0)]),
        0x800..=0xFFFF => out.extend_from_slice(&[0xE0 | (n >> 12) as u8, tail(6), tail(0)]),
        _ => out.extend_from_slice(&[0xF0 | (n >> 18) as u8, tail(12), tail(6), tail(0)]),
    }
}
