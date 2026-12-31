// UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
//! One active state and its changes. The rules and the line format are at the top of
//! frontend/apps/kos/qstate.lua; this is the same behaviour, checked by tests/kos/qcoretest.lua.

use crate::json::{self, Map, Val, EXACT};
use std::collections::{BTreeMap, HashSet};
use std::sync::Arc;

const FIELDS: [&[u8]; 9] = [b"phi", b"by", b"cmd", b"op", b"path", b"at", b"old", b"new", b"t"];

#[derive(Clone, Copy, PartialEq, Debug)]
pub enum Op { Set, Splice, Start, Mark }

/// One line of the log. `fields` holds everything the line said, labels too.
#[derive(Clone, Debug)]
pub struct Change {
    pub phi: u64,
    pub cmd: u64,
    pub by: Vec<u8>,
    pub op: Op,
    pub path: Vec<u8>,
    at: usize,
    fields: Map,
}

/// What a step took away, so that it can be stepped back.
#[derive(Debug)]
enum Back {
    Nothing,
    Value(Option<Arc<Val>>),
    Cut { at: usize, gone: Vec<Arc<Val>>, put: usize },
    State(Map),
}

fn whole(v: Option<&Arc<Val>>) -> Option<u64> {
    match v.map(|v| &**v) {
        Some(Val::Num(n)) if *n >= 0.0 && *n == n.floor() && *n < EXACT => Some(*n as u64),
        _ => None,
    }
}

fn num(n: u64) -> Arc<Val> { Arc::new(Val::Num(n as f64)) }

fn encoded(v: &Val) -> Vec<u8> {
    let mut out = Vec::new();
    v.encode(&mut out);
    out
}

fn same(a: Option<&Arc<Val>>, b: Option<&Arc<Val>>) -> bool {
    match (a, b) {
        (None, None) => true,
        (Some(a), Some(b)) => Arc::ptr_eq(a, b) || encoded(a) == encoded(b),
        _ => false,
    }
}

impl Change {
    fn from_fields(mut fields: Map) -> Option<Change> {
        if fields.keys().any(|k| k.first() == Some(&b'_')) { return None }
        let get = |k: &str| fields.get(k.as_bytes());
        let phi = whole(get("phi"))?;
        let Val::Str(by) = &**get("by")? else { return None };
        let by = by.clone();
        let op = match &**get("op")? {
            Val::Str(s) => match s.as_slice() {
                b"set" => Op::Set,
                b"splice" => Op::Splice,
                b"start" => Op::Start,
                b"mark" => Op::Mark,
                _ => return None,
            },
            _ => return None,
        };
        let cmd = if get("cmd").is_none() { phi } else { whole(get("cmd"))? };
        let path = match get("path").map(|v| &**v) {
            Some(Val::Str(p)) if !p.is_empty() => p.clone(),
            _ if op == Op::Start => Vec::new(),
            _ => return None,
        };
        let table = |k: &str| get(k).is_some_and(|v| v.is_table());
        let mut at = 0;
        if op == Op::Splice {
            at = usize::try_from(whole(get("at"))?).unwrap_or(usize::MAX);
            if !table("old") || !table("new") { return None }
        }
        if op == Op::Mark && !table("new") { return None }
        fields.insert(b"cmd".to_vec(), num(cmd));
        Some(Change { phi, cmd, by, op, path, at, fields })
    }

    /// Reads one line; `None` when it is damaged or of an unknown kind.
    pub fn parse(line: &[u8]) -> Option<Change> {
        match json::decode(line)?? {
            Val::Map(m) => Change::from_fields(m),
            _ => None,
        }
    }

    /// The line, without its newline: known fields first, then labels in byte order.
    pub fn line(&self, out: &mut Vec<u8>) {
        out.push(b'{');
        let known = FIELDS.iter().filter_map(|k| self.fields.get(*k).map(|v| (*k, v)));
        let labels = self.fields.iter().filter(|(k, _)| !FIELDS.contains(&k.as_slice())).map(|(k, v)| (k.as_slice(), v));
        for (i, (k, v)) in known.chain(labels).enumerate() {
            if i > 0 { out.push(b',') }
            json::text(k, out);
            out.push(b':');
            v.encode(out);
        }
        out.push(b'}');
    }

    fn field(&self, k: &str) -> Option<&Arc<Val>> { self.fields.get(k.as_bytes()) }

    /// Commands are named "<cmd>/<by>".
    fn command(&self) -> Vec<u8> { [self.cmd.to_string().as_bytes(), b"/", &self.by].concat() }

    fn before(&self, other: &Change) -> bool { (self.phi, &self.by) < (other.phi, &other.by) }
}

/// State + change.
fn plus(state: &mut Map, c: &Change) -> Back {
    match c.op {
        Op::Mark => Back::Nothing,
        Op::Start => Back::State(std::mem::take(state)),
        Op::Set => Back::Value(match c.field("new") {
            Some(v) => state.insert(c.path.clone(), v.clone()),
            None => state.remove(&c.path),
        }),
        Op::Splice => {
            let (remove, put) = (c.fields[&b"old"[..]].items().len(), c.fields[&b"new"[..]].items());
            match state.get_mut(&c.path).map(Arc::make_mut) {
                Some(Val::List(list)) => {
                    let at = c.at.min(list.len());
                    let end = at + remove.min(list.len() - at);
                    let gone = list.splice(at..end, put.iter().cloned()).collect();
                    Back::Cut { at, gone, put: put.len() }
                }
                _ => Back::Value(state.insert(c.path.clone(), Arc::new(Val::List(put.to_vec())))),
            }
        }
    }
}

/// State − change.
fn minus(state: &mut Map, c: &Change, back: Back) {
    match back {
        Back::Nothing => {}
        Back::State(s) => *state = s,
        Back::Value(Some(v)) => { state.insert(c.path.clone(), v); }
        Back::Value(None) => { state.remove(&c.path); }
        Back::Cut { at, gone, put } => {
            if let Some(Val::List(list)) = state.get_mut(&c.path).map(Arc::make_mut) {
                list.splice(at..at + put, gone);
            }
        }
    }
}

/// Paths whose value differs, with the value in `to`.
fn diff(from: &Map, to: &Map) -> Vec<(Vec<u8>, Option<Arc<Val>>)> {
    let mut paths: Vec<&Vec<u8>> = from.keys().chain(to.keys()).collect();
    paths.sort();
    paths.dedup();
    paths.into_iter().filter(|p| !same(from.get(*p), to.get(*p))).map(|p| (p.clone(), to.get(p).cloned())).collect()
}

struct Group<'a> {
    id: Vec<u8>,
    first: usize,
    last: usize,
    undoes: Option<Vec<u8>>,
    changes: Vec<&'a Change>,
}

#[derive(Default)]
pub struct State {
    now: Map,
    log: Vec<(Change, Back)>,
    known: HashSet<(u64, Vec<u8>)>,
    seen: BTreeMap<Vec<u8>, u64>,
    pub phi: u64,
    pub damaged: u64,
}

pub type Result<T> = std::result::Result<T, String>;

impl State {
    pub fn new() -> State { State::default() }
    pub fn len(&self) -> usize { self.log.len() }
    pub fn is_empty(&self) -> bool { self.log.is_empty() }
    pub fn now(&self) -> &Map { &self.now }

    /// Puts one change at its place in the order: back to that place, add it, forward again.
    pub fn add(&mut self, c: Change) -> bool {
        if !self.known.insert((c.phi, c.by.clone())) { return false }
        let mut later = Vec::new();
        while self.log.last().is_some_and(|(last, _)| c.before(last)) {
            let (last, back) = self.log.pop().unwrap();
            minus(&mut self.now, &last, back);
            later.push(last);
        }
        self.phi = self.phi.max(c.phi);
        let seen = self.seen.entry(c.by.clone()).or_insert(0);
        *seen = c.phi.max(*seen);
        for c in std::iter::once(c).chain(later.into_iter().rev()) {
            let back = plus(&mut self.now, &c);
            self.log.push((c, back));
        }
        true
    }

    /// Reads log text. A last line without its newline is still being written, so it is left.
    /// Returns (new changes, bytes used).
    pub fn feed(&mut self, text: &[u8]) -> (usize, usize) {
        let (mut fresh, mut used) = (0, 0);
        while let Some(n) = text[used..].iter().position(|b| *b == b'\n') {
            let line = &text[used..used + n];
            used += n + 1;
            if line.iter().all(|b| b.is_ascii_whitespace() || *b == 11) { continue }
            match Change::parse(line) {
                Some(c) => fresh += self.add(c) as usize,
                None => self.damaged += 1,
            }
        }
        (fresh, used)
    }

    /// The state after the first `n` changes.
    pub fn at(&self, n: usize) -> Map {
        let mut s = Map::new();
        for (c, _) in self.log.iter().take(n) { plus(&mut s, c); }
        s
    }

    /// The state a snapshot saw: `seen` is { instance: phi }.
    fn at_seen(&self, seen: &Val) -> Map {
        let mut s = Map::new();
        let Val::Map(seen) = seen else { return s };
        for (c, _) in &self.log {
            if let Some(Val::Num(phi)) = seen.get(&c.by).map(|v| &**v) {
                if c.phi as f64 <= *phi { plus(&mut s, c); }
            }
        }
        s
    }

    /// The lines of one command; the caller appends them to its own file, then feeds them back.
    /// `changes` and `labels` are as in `QState:commit`. Empty when nothing would change.
    pub fn commit(&self, by: &[u8], changes: &Val, labels: &Map, t: Option<u64>) -> Result<Vec<u8>> {
        if by.is_empty() || !by.iter().all(|c| c.is_ascii_alphanumeric() || b".-_".contains(c)) {
            return Err("instance: letters, digits, . - _ only".into());
        }
        for k in labels.keys() {
            if FIELDS.contains(&k.as_slice()) || k.first() == Some(&b'_') {
                return Err(format!("reserved field: {}", String::from_utf8_lossy(k)));
            }
        }
        let first = self.phi + 1;
        let (mut out, mut count) = (Vec::new(), 0u64);
        let mut own: BTreeMap<Vec<u8>, Option<Arc<Val>>> = BTreeMap::new(); // this command, not yet written
        let mut cleared = false;
        let empty = Arc::new(Val::List(Vec::new()));
        for (i, change) in changes.items().iter().enumerate() {
            let Val::Map(c) = &**change else { return Err("a change is a map".into()) };
            let get = |k: &str| c.get(k.as_bytes());
            let op = match get("op").map(|v| &**v) { Some(Val::Str(s)) => s.clone(), _ => Vec::new() };
            let path = match get("path").map(|v| &**v) {
                Some(Val::Str(p)) if !p.is_empty() && !p.iter().any(u8::is_ascii_control) => p.clone(),
                _ if op == b"start" => Vec::new(),
                _ => return Err("bad path".into()),
            };
            let now = own.get(&path).cloned().unwrap_or_else(|| if cleared { None } else { self.now.get(&path).cloned() });
            let phi = first + count;
            let mut f = labels.clone();
            let mut put = |k: &str, v: Arc<Val>| { f.insert(k.as_bytes().to_vec(), v); };
            match op.as_slice() {
                b"set" => {
                    let new = get("new").cloned();
                    if same(now.as_ref(), new.as_ref()) { continue }
                    if let Some(v) = now { put("old", v) }
                    if let Some(v) = &new { put("new", v.clone()) }
                    own.insert(path.clone(), new);
                }
                b"splice" => {
                    let mut list = now.as_ref().map(|v| v.items().to_vec()).unwrap_or_default();
                    let int = |k: &str| match get(k).map(|v| &**v) {
                        None => Ok(None),
                        Some(Val::Num(n)) if *n == n.floor() => Ok(Some(n.max(0.0) as usize)),
                        _ => Err(format!("{k} must be a whole number")),
                    };
                    let at = int("at")?.unwrap_or(list.len()).min(list.len());
                    let end = at + int("remove")?.unwrap_or(0).min(list.len() - at);
                    let new = get("new").unwrap_or(&empty);
                    if !matches!(&**new, Val::List(_)) { return Err("new must be a list".into()) }
                    let old = Arc::new(Val::List(list.splice(at..end, new.items().iter().cloned()).collect()));
                    own.insert(path.clone(), Some(Arc::new(Val::List(list))));
                    if same(Some(&old), Some(new)) { continue }
                    put("at", num(at as u64));
                    put("old", old);
                    put("new", new.clone());
                }
                b"start" => {
                    if i > 0 { return Err("start must come first".into()) }
                    cleared = true;
                }
                b"mark" => {
                    let mut seen: Map = self.seen.iter().map(|(k, v)| (k.clone(), num(*v))).collect();
                    if count > 0 { seen.insert(by.to_vec(), num(phi - 1)); }
                    put("new", Arc::new(Val::map(seen)));
                }
                _ => return Err(format!("unknown op: {}", String::from_utf8_lossy(&op))),
            }
            put("phi", num(phi));
            put("cmd", num(first));
            put("by", Arc::new(Val::Str(by.to_vec())));
            put("op", Arc::new(Val::Str(op)));
            if !path.is_empty() { put("path", Arc::new(Val::Str(path))) }
            if let Some(t) = t { put("t", num(t)) }
            Change::from_fields(f).ok_or("not a valid change")?.line(&mut out);
            out.push(b'\n');
            count += 1;
        }
        Ok(out)
    }

    fn groups(&self) -> Vec<Group<'_>> {
        let mut out: Vec<Group> = Vec::new();
        let mut at: BTreeMap<Vec<u8>, usize> = BTreeMap::new();
        for (i, (c, _)) in self.log.iter().enumerate() {
            let id = c.command();
            let g = *at.entry(id.clone()).or_insert_with(|| {
                let undoes = match c.field("undoes").map(|v| &**v) { Some(Val::Str(s)) => Some(s.clone()), _ => None };
                out.push(Group { id, first: i, last: i, undoes, changes: Vec::new() });
                out.len() - 1
            });
            out[g].last = i;
            out[g].changes.push(c);
        }
        out
    }

    /// The lines that undo a command ("<cmd>/<by>"), or the last command of `by` not undone yet.
    pub fn undo(&self, by: &[u8], id: Option<&[u8]>, labels: &Map, t: Option<u64>) -> Result<Vec<u8>> {
        let groups = self.groups();
        let mut undone: HashSet<&[u8]> = HashSet::new();
        for g in groups.iter().rev() { // a later undo decides about an earlier one
            if let (Some(u), false) = (&g.undoes, undone.contains(g.id.as_slice())) { undone.insert(u); }
        }
        let g = match id {
            Some(id) => groups.iter().find(|g| g.id == id)
                .ok_or_else(|| format!("no such step: {}", String::from_utf8_lossy(id)))?,
            None => groups.iter().rev()
                .find(|g| g.changes[0].by == by && g.undoes.is_none() && !undone.contains(g.id.as_slice()) && g.changes[0].op != Op::Mark)
                .ok_or("nothing to undo")?,
        };
        if undone.contains(g.id.as_slice()) { return Err("already undone".into()) }
        let (before, after) = (self.at(g.first), self.at(g.last + 1));
        let all = g.changes.iter().any(|c| c.op == Op::Start);
        let mut back = diff(&after, &before);
        // Only what this command touched: a change another device made in between stays.
        back.retain(|(p, _)| all || g.changes.iter().any(|c| c.path == *p));
        for (p, _) in &back {
            if !same(self.now.get(p), after.get(p)) {
                return Err(format!("{} was changed again after that step; undo the later step first", String::from_utf8_lossy(p)));
            }
        }
        if back.is_empty() { return Err("that step changed nothing".into()) }
        let mut labels = labels.clone();
        labels.entry(b"undoes".to_vec()).or_insert_with(|| Arc::new(Val::Str(g.id.clone())));
        self.commit(by, &sets(back), &labels, t)
    }

    /// The lines that go back to a snapshot: the newest with that name, this device's own first.
    pub fn restore(&self, by: &[u8], name: &[u8], labels: &Map, t: Option<u64>) -> Result<Vec<u8>> {
        let marks = || self.log.iter().map(|(c, _)| c).filter(|c| c.op == Op::Mark && c.path == name);
        let mark = marks().filter(|c| c.by == by).last().or_else(|| marks().last())
            .ok_or_else(|| format!("no snapshot {}", String::from_utf8_lossy(name)))?;
        let then = self.at_seen(&mark.fields[&b"new"[..]]);
        self.commit(by, &sets(diff(&self.now, &then)), labels, t)
    }
}

fn sets(changes: Vec<(Vec<u8>, Option<Arc<Val>>)>) -> Val {
    Val::List(changes.into_iter().map(|(p, v)| {
        let mut m = Map::new();
        m.insert(b"op".to_vec(), Arc::new(Val::str("set")));
        m.insert(b"path".to_vec(), Arc::new(Val::Str(p)));
        if let Some(v) = v { m.insert(b"new".to_vec(), v); }
        Arc::new(Val::Map(m))
    }).collect())
}
