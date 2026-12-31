// UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
//! qwork <LuaJIT library> <memory in MB>
//!
//! A worker of the cluster (functions/cluster.function in the Android repository). It runs a Lua function that another
//! device sent, on one input after another. Texts go through stdin and stdout, each with its length before it (4 bytes,
//! big endian): first the job, then the inputs; every text gets one answer, "+" and the result or "-" and why not.
//!
//! The process shuts itself in before it reads the job: on Linux and Android it can open no file and no connection any
//! more and start no process, and its memory is limited. prelude.lua gives the function no way to ask for them either.
//! It ends when whoever started it is gone, also in the middle of a calculation.

use std::ffi::{c_char, c_int, c_void, CString};
use std::io::{Read, Write};
use std::process::exit;

type State = *mut c_void;
type Function = unsafe extern "C" fn(State) -> c_int;
const GLOBALS: c_int = -10002;
const LARGEST: usize = 64 << 20;

struct Lua {
    push: unsafe extern "C" fn(State, *const u8, usize),
    text: unsafe extern "C" fn(State, c_int, *mut usize) -> *const u8,
}
static mut LUA: Option<Lua> = None;

/// recv() -> the next text, or nil when there is none any more
unsafe extern "C" fn recv(l: State) -> c_int {
    let mut size = [0u8; 4];
    let mut input = std::io::stdin().lock();
    if input.read_exact(&mut size).is_err() {
        return 0;
    }
    let size = u32::from_be_bytes(size) as usize;
    if size > LARGEST {
        exit(3)
    }
    let mut bytes = vec![0u8; size];
    if input.read_exact(&mut bytes).is_err() {
        return 0;
    }
    #[allow(static_mut_refs)]
    (LUA.as_ref().unwrap().push)(l, bytes.as_ptr(), size);
    1
}

/// send(text)
unsafe extern "C" fn send(l: State) -> c_int {
    let mut size = 0;
    #[allow(static_mut_refs)]
    let at = (LUA.as_ref().unwrap().text)(l, 1, &mut size);
    let bytes = if at.is_null() { &[] } else { std::slice::from_raw_parts(at, size) };
    let mut out = std::io::stdout().lock();
    if out.write_all(&(size as u32).to_be_bytes()).and_then(|_| out.write_all(bytes)).and_then(|_| out.flush()).is_err() {
        exit(0)
    }
    0
}

fn fail(why: &str) -> ! {
    eprintln!("qwork: {why}");
    exit(2)
}

#[cfg(unix)]
mod system {
    use super::*;

    extern "C" {
        fn dlopen(name: *const c_char, flags: c_int) -> *mut c_void;
        fn dlsym(library: *mut c_void, name: *const c_char) -> *mut c_void;
        fn setrlimit(what: c_int, limit: *const [usize; 2]) -> c_int;
        fn nice(more: c_int) -> c_int;
        fn poll(fds: *mut PollFd, count: usize, wait: c_int) -> c_int;
    }
    #[repr(C)]
    struct PollFd {
        fd: c_int,
        events: i16,
        found: i16,
    }

    pub unsafe fn open(name: &str) -> *mut c_void {
        dlopen(CString::new(name).unwrap().as_ptr(), 2)
    }
    pub unsafe fn find(library: *mut c_void, name: &str) -> *mut c_void {
        dlsym(library, CString::new(name).unwrap().as_ptr())
    }

    /// Linux numbers; other systems get no limits, only the closed prelude.
    pub unsafe fn shut_in(megabytes: usize) {
        nice(10); // what the person does on this device comes first
        std::thread::spawn(|| loop {
            let mut input = PollFd { fd: 0, events: 0, found: 0 };
            if unsafe { poll(&mut input, 1, -1) } > 0 && input.found & 0x18 != 0 {
                exit(0) // the other end is closed
            }
            std::thread::sleep(std::time::Duration::from_millis(500));
        });
        if cfg!(any(target_os = "linux", target_os = "android")) {
            let bytes = megabytes << 20;
            // data 2, core 4, processes 6, open files 7
            for (what, most) in [(2, bytes), (4, 0), (6, 0), (7, 0)] {
                if setrlimit(what, &[most, most]) != 0 {
                    fail("the system set no limit")
                }
            }
        }
    }
}

#[cfg(windows)]
mod system {
    use super::*;

    #[link(name = "kernel32")]
    extern "system" {
        fn LoadLibraryA(name: *const c_char) -> *mut c_void;
        fn GetProcAddress(library: *mut c_void, name: *const c_char) -> *mut c_void;
        fn GetCurrentProcess() -> *mut c_void;
        fn SetPriorityClass(process: *mut c_void, class: u32) -> i32;
        fn CreateJobObjectA(security: *const c_void, name: *const c_char) -> *mut c_void;
        fn SetInformationJobObject(job: *mut c_void, class: c_int, info: *const c_void, size: u32) -> i32;
        fn AssignProcessToJobObject(job: *mut c_void, process: *mut c_void) -> i32;
    }

    pub unsafe fn open(name: &str) -> *mut c_void {
        LoadLibraryA(CString::new(name).unwrap().as_ptr())
    }
    pub unsafe fn find(library: *mut c_void, name: &str) -> *mut c_void {
        GetProcAddress(library, CString::new(name).unwrap().as_ptr())
    }

    /// Windows limits the memory and the number of processes; files are kept away by the closed prelude alone.
    pub unsafe fn shut_in(megabytes: usize) {
        SetPriorityClass(GetCurrentProcess(), 0x4000);
        // JOBOBJECT_EXTENDED_LIMIT_INFORMATION, 144 bytes: flags at 16, processes at 40, memory of a process at 112
        let mut info = [0u64; 18];
        info[2] = 0x108;
        info[5] = 1;
        info[14] = (megabytes as u64) << 20;
        let job = CreateJobObjectA(std::ptr::null(), std::ptr::null());
        if SetInformationJobObject(job, 9, info.as_ptr() as *const c_void, 144) == 0 || AssignProcessToJobObject(job, GetCurrentProcess()) == 0 {
            fail("the system set no limit")
        }
    }
}

fn main() {
    let args: Vec<String> = std::env::args().collect();
    let (Some(library), Some(megabytes)) = (args.get(1), args.get(2).and_then(|m| m.parse::<usize>().ok())) else { fail("qwork <LuaJIT library> <MB>") };
    unsafe {
        let lib = system::open(library);
        if lib.is_null() {
            fail(&format!("no LuaJIT in {library}"))
        }
        macro_rules! lua {
            ($name:literal, $kind:ty) => {{
                let at = system::find(lib, $name);
                if at.is_null() {
                    fail(concat!("LuaJIT has no ", $name))
                }
                std::mem::transmute::<*mut c_void, $kind>(at)
            }};
        }
        let new = lua!("luaL_newstate", unsafe extern "C" fn() -> State);
        let libs = lua!("luaL_openlibs", unsafe extern "C" fn(State));
        let load = lua!("luaL_loadbuffer", unsafe extern "C" fn(State, *const u8, usize, *const c_char) -> c_int);
        let call = lua!("lua_pcall", unsafe extern "C" fn(State, c_int, c_int, c_int) -> c_int);
        let closure = lua!("lua_pushcclosure", unsafe extern "C" fn(State, Function, c_int));
        let set = lua!("lua_setfield", unsafe extern "C" fn(State, c_int, *const c_char));
        let push = lua!("lua_pushlstring", unsafe extern "C" fn(State, *const u8, usize));
        let text = lua!("lua_tolstring", unsafe extern "C" fn(State, c_int, *mut usize) -> *const u8);
        LUA = Some(Lua { push, text });
        let l = new();
        if l.is_null() {
            fail("no memory")
        }
        libs(l);
        closure(l, recv, 0);
        set(l, GLOBALS, c"recv".as_ptr());
        closure(l, send, 0);
        set(l, GLOBALS, c"send".as_ptr());
        system::shut_in(megabytes);
        let run = |code: &[u8], results: c_int| load(l, code.as_ptr(), code.len(), c"=qwork".as_ptr()) != 0 || call(l, 0, results, 0) != 0;
        let mut failed = run(include_bytes!("tensor.lua"), 1);
        if !failed {
            set(l, GLOBALS, c"tensor".as_ptr());
            failed = run(include_bytes!("prelude.lua"), 0);
        }
        if failed {
            let mut size = 0;
            let why = text(l, -1, &mut size);
            fail(&String::from_utf8_lossy(if why.is_null() { b"error" } else { std::slice::from_raw_parts(why, size) }))
        }
    }
    exit(0)
}
