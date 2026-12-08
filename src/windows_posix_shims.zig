//! Windows C-runtime gaps for the native test build.
//!
//! fx's test suite is written against POSIX: fixtures create FIFOs, pipes,
//! process-group kills, hard links, and environment entries. The Windows C
//! runtime has none of those. Linking the suite needs the symbols, so the
//! calls that reach a test get an honest "unsupported" answer and the test
//! fails or skips where the fixture needs the POSIX behavior; production code
//! never calls these because its POSIX branches are comptime-pruned.
const std = @import("std");
const builtin = @import("builtin");

extern "kernel32" fn SetEnvironmentVariableA(
    name: [*:0]const u8,
    value: ?[*:0]const u8,
) callconv(.winapi) i32;

fn kill(_: c_int, _: c_int) callconv(.c) c_int {
    return -1;
}

fn pipe(_: *[2]c_int) callconv(.c) c_int {
    return -1;
}

fn mkfifo(_: [*:0]const u8, _: u32) callconv(.c) c_int {
    return -1;
}

fn getuid() callconv(.c) c_uint {
    return 0;
}

fn linkat(_: c_int, _: [*:0]const u8, _: c_int, _: [*:0]const u8, _: c_int) callconv(.c) c_int {
    return -1;
}

fn setenv(name: [*:0]const u8, value: [*:0]const u8, overwrite: c_int) callconv(.c) c_int {
    if (overwrite == 0 and std.c.getenv(name) != null) return 0;
    return if (SetEnvironmentVariableA(name, value) != 0) 0 else -1;
}

fn unsetenv(name: [*:0]const u8) callconv(.c) c_int {
    return if (SetEnvironmentVariableA(name, null) != 0) 0 else -1;
}

fn tcgetattr(_: c_int, _: ?*anyopaque) callconv(.c) c_int {
    return -1;
}

fn tcsetattr(_: c_int, _: c_int, _: ?*const anyopaque) callconv(.c) c_int {
    return -1;
}

/// Referenced from `main.zig` so the file, and its exports, are analyzed.
pub fn install() void {}

comptime {
    if (builtin.target.os.tag == .windows) {
        @export(&kill, .{ .name = "kill" });
        @export(&pipe, .{ .name = "pipe" });
        @export(&mkfifo, .{ .name = "mkfifo" });
        @export(&getuid, .{ .name = "getuid" });
        @export(&linkat, .{ .name = "linkat" });
        @export(&setenv, .{ .name = "setenv" });
        @export(&unsetenv, .{ .name = "unsetenv" });
        @export(&tcgetattr, .{ .name = "tcgetattr" });
        @export(&tcsetattr, .{ .name = "tcsetattr" });
    }
}
