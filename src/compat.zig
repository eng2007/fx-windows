const std = @import("std");
const compat = @import("./compat.zig");
const builtin = @import("builtin");

pub const is_windows = builtin.target.os.tag == .windows;

const win = if (is_windows) @import("win_api.zig") else struct {};

pub const FilePermissions = std.Io.File.Permissions;
pub const DirPermissions = std.Io.Dir.Permissions;

pub const ModeT = if (is_windows) u32 else std.posix.mode_t;

pub const Sig = struct {
    pub const KILL: u32 = 9;
    pub const TERM: u32 = 15;
    pub const INT: u32 = 2;
    pub const CONT: u32 = 18;
    pub const HUP: u32 = 1;
};

pub const AF_INET: u16 = 2;
pub const AF_INET6: u16 = 23;

pub const SocketPollError = error{ NetworkDown, SystemResources, Interrupted, Unexpected };

pub fn pipeFds() ![2]fd_t {
    if (comptime is_windows) {
        var read_handle: win.HANDLE = undefined;
        var write_handle: win.HANDLE = undefined;
        if (!win.CreatePipe(&read_handle, &write_handle, null, 0).toBool()) return error.Unexpected;
        return .{ read_handle, write_handle };
    } else {
        var fds: [2]std.posix.fd_t = undefined;
        if (std.c.pipe(&fds) != 0) return error.Unexpected;
        return fds;
    }
}

pub fn filePermissionsFromMode(mode: u32) FilePermissions {
    if (comptime is_windows) {
        if (mode == 0) return @fromBackingInt(@intCast(0));
        return @fromBackingInt(@intCast(0));
    } else {
        return FilePermissions.fromMode(mode);
    }
}

/// Applies directory permissions. Windows has no POSIX mode bits and `std`'s
/// `Dir.setPermissions` panics there, so the call is a no-op on Windows.
pub const setDirPermissions = if (is_windows) struct {
    pub fn apply(_: std.Io.Dir, _: std.Io, _: FilePermissions) !void {}
}.apply else struct {
    pub fn apply(dir: std.Io.Dir, io: std.Io, permissions: FilePermissions) !void {
        try dir.setPermissions(io, permissions);
    }
}.apply;

/// Applies file permissions. Windows has no POSIX mode bits and `std`'s
/// `File.setPermissions` panics there, so the call is a no-op on Windows.
pub const setFilePermissions = if (is_windows) struct {
    pub fn apply(_: std.Io.File, _: std.Io, _: FilePermissions) !void {}
}.apply else struct {
    pub fn apply(file: std.Io.File, io: std.Io, permissions: FilePermissions) !void {
        try file.setPermissions(io, permissions);
    }
}.apply;

/// Applies permissions to a directory entry. Windows has no POSIX mode bits
/// and `std`'s `Dir.setFilePermissions` panics there, so it is a no-op.
pub const setDirEntryPermissions = if (is_windows) struct {
    pub fn apply(_: std.Io.Dir, _: std.Io, _: []const u8, _: FilePermissions, _: std.Io.Dir.SetFilePermissionsOptions) !void {}
}.apply else struct {
    pub fn apply(
        dir: std.Io.Dir,
        io: std.Io,
        sub_path: []const u8,
        permissions: FilePermissions,
        options: std.Io.Dir.SetFilePermissionsOptions,
    ) !void {
        try compat.setDirEntryPermissions(dir, io, sub_path, permissions, options);
    }
}.apply;

pub fn filePermissionsToMode(p: FilePermissions) ModeT {
    if (comptime is_windows) {
        if (p == p) return 0o600;
        return 0o600;
    } else {
        return p.toMode();
    }
}

pub fn dirPermissionsFromMode(mode: u32) DirPermissions {
    if (comptime is_windows) {
        if (mode == 0) return @fromBackingInt(@intCast(0));
        return @fromBackingInt(@intCast(0));
    } else {
        return DirPermissions.fromMode(mode);
    }
}

pub fn dirPermissionsToMode(p: DirPermissions) ModeT {
    if (comptime is_windows) {
        if (p == p) return 0o700;
        return 0o700;
    } else {
        return p.toMode();
    }
}

pub const fd_t = if (is_windows) win.HANDLE else std.posix.fd_t;
pub const pid_t = std.posix.pid_t;

pub fn pidInt(pid: pid_t) u64 {
    if (comptime is_windows) {
        return @intFromPtr(pid);
    } else {
        return @intCast(pid);
    }
}

pub fn parsePid(text: []const u8) !pid_t {
    if (comptime is_windows) {
        const value = try std.fmt.parseInt(usize, text, 10);
        if (value == 0) return error.InvalidCharacter;
        return @ptrFromInt(value);
    } else {
        return std.fmt.parseInt(pid_t, text, 10);
    }
}

pub fn stdinFd() fd_t {
    if (comptime is_windows) {
        return win.GetStdHandle(win.STD_INPUT_HANDLE);
    } else {
        return std.posix.STDIN_FILENO;
    }
}

pub fn stdoutFd() fd_t {
    if (comptime is_windows) {
        return win.GetStdHandle(win.STD_OUTPUT_HANDLE);
    } else {
        return std.posix.STDOUT_FILENO;
    }
}

pub fn stderrFd() fd_t {
    if (comptime is_windows) {
        return win.GetStdHandle(win.STD_ERROR_HANDLE);
    } else {
        return std.posix.STDERR_FILENO;
    }
}

pub fn isatty(fd: fd_t) bool {
    if (comptime is_windows) {
        if (win.GetFileType(fd) != win.FILE_TYPE_CHAR) return false;
        var mode: win.DWORD = 0;
        return win.GetConsoleMode(fd, &mode).toBool();
    } else {
        return std.c.isatty(fd) != 0;
    }
}

/// Switches an attached Windows Console to UTF-8 so raw UTF-8 terminal output
/// (including box-drawing characters) is not decoded through an OEM code page.
/// Redirection is intentionally left untouched.
pub fn enableUtf8Console() void {
    if (comptime is_windows) {
        const stdout = stdoutFd();
        if (isatty(stdout)) _ = win.SetConsoleOutputCP(65001);
        const stdin = stdinFd();
        if (isatty(stdin)) _ = win.SetConsoleCP(65001);
    }
}

pub fn readFd(fd: fd_t, buf: []u8) !usize {
    if (comptime is_windows) {
        if (buf.len == 0) return 0;
        var n: win.DWORD = 0;
        const rc = win.ReadFile(fd, buf.ptr, @intCast(@min(buf.len, std.math.maxInt(win.DWORD))), &n, null);
        if (!rc.toBool()) {
            return switch (win.GetLastError()) {
                232, 109 => error.BrokenPipe,
                995 => error.OperationAborted,
                else => error.Unexpected,
            };
        }
        return n;
    } else {
        return std.posix.read(fd, buf);
    }
}

pub fn readFileHandle(fd: fd_t, buf: []u8, offset: *u64) !usize {
    if (comptime is_windows) {
        if (buf.len == 0) return 0;
        if (!win.SetFilePointerEx(fd, @intCast(offset.*), null, win.FILE_BEGIN).toBool()) return error.Unexpected;
        var synchronous_n: win.DWORD = 0;
        if (win.ReadFile(fd, buf.ptr, @intCast(@min(buf.len, std.math.maxInt(win.DWORD))), &synchronous_n, null).toBool()) {
            offset.* += synchronous_n;
            return synchronous_n;
        }
        const synchronous_error = win.GetLastError();
        if (synchronous_error == 38) return 0;
        if (synchronous_error != 87) return error.Unexpected;

        const event = win.CreateEventW(null, win.BOOL.fromBool(false), win.BOOL.fromBool(false), null);
        if (event == null) return error.Unexpected;
        defer _ = win.CloseHandle(event.?);
        var overlapped: win.OVERLAPPED = .{
            .Offset = @truncate(offset.*),
            .OffsetHigh = @truncate(offset.* >> 32),
            .hEvent = event,
        };
        var n: win.DWORD = 0;
        const rc = win.ReadFile(fd, buf.ptr, @intCast(@min(buf.len, std.math.maxInt(win.DWORD))), &n, &overlapped);
        if (!rc.toBool()) {
            const read_error = win.GetLastError();
            if (read_error == 38) return 0;
            if (read_error != 997) return error.Unexpected;
            _ = win.WaitForSingleObject(event.?, win.INFINITE);
            var transferred: win.DWORD = 0;
            if (!win.GetOverlappedResult(fd, &overlapped, &transferred, win.BOOL.fromBool(true)).toBool()) {
                if (win.GetLastError() == 38) return 0;
                return error.Unexpected;
            }
            n = transferred;
        }
        offset.* += n;
        return n;
    } else {
        const n = try std.posix.read(fd, buf);
        offset.* += n;
        return n;
    }
}

pub fn writeFileHandle(fd: fd_t, bytes: []const u8, offset: *u64) !usize {
    if (comptime is_windows) {
        if (bytes.len == 0) return 0;
        const event = win.CreateEventW(null, win.BOOL.fromBool(false), win.BOOL.fromBool(false), null) orelse return error.Unexpected;
        defer _ = win.CloseHandle(event);
        var overlapped: win.OVERLAPPED = .{ .Offset = @truncate(offset.*), .OffsetHigh = @truncate(offset.* >> 32), .hEvent = event };
        var written: win.DWORD = 0;
        if (!win.WriteFile(fd, bytes.ptr, @intCast(@min(bytes.len, std.math.maxInt(win.DWORD))), &written, &overlapped).toBool()) {
            const write_error = win.GetLastError();
            if (write_error == 87) {
                if (!win.SetFilePointerEx(fd, @intCast(offset.*), null, win.FILE_BEGIN).toBool()) return error.Unexpected;
                if (!win.WriteFile(fd, bytes.ptr, @intCast(@min(bytes.len, std.math.maxInt(win.DWORD))), &written, null).toBool()) {
                    return error.Unexpected;
                }
                offset.* += written;
                return written;
            }
            if (write_error != 997) return error.Unexpected;
            _ = win.WaitForSingleObject(event, win.INFINITE);
            if (!win.GetOverlappedResult(fd, &overlapped, &written, win.BOOL.fromBool(true)).toBool()) return error.Unexpected;
        }
        offset.* += written;
        return written;
    }
    return error.Unexpected;
}

pub fn syncFileHandle(fd: fd_t) !void {
    if (comptime is_windows) {
        if (!win.FlushFileBuffers(fd).toBool()) return error.Unexpected;
        return;
    }
    return error.Unexpected;
}

/// Moves a file's position to its end so the next write appends. Windows
/// handles are not CRT descriptors, so std.c.lseek cannot serve them.
pub fn seekToEnd(fd: fd_t) void {
    if (comptime is_windows) {
        _ = win.SetFilePointerEx(fd, 0, null, win.FILE_END);
        return;
    }
    _ = std.c.lseek(fd, 0, std.posix.SEEK.END);
}

pub fn fileEndOffset(fd: fd_t) !u64 {
    if (comptime is_windows) {
        var end_offset: i64 = 0;
        if (!win.SetFilePointerEx(fd, 0, &end_offset, win.FILE_END).toBool()) return error.Unexpected;
        if (end_offset < 0) return error.Unexpected;
        return @intCast(end_offset);
    }
    return error.Unexpected;
}

/// `std.Io.File.tryLock` assumes synchronous Windows handles. Session files
/// may be opened asynchronous by Zig 0.16, so take the lock through Win32.
pub fn tryExclusiveFileLock(fd: fd_t) !bool {
    if (comptime is_windows) {
        var overlapped: win.OVERLAPPED = .{};
        const locked = win.LockFileEx(
            fd,
            win.LOCKFILE_EXCLUSIVE_LOCK | win.LOCKFILE_FAIL_IMMEDIATELY,
            0,
            std.math.maxInt(win.DWORD),
            std.math.maxInt(win.DWORD),
            &overlapped,
        );
        if (locked.toBool()) return true;
        return switch (win.GetLastError()) {
            32, 33 => false,
            else => error.FileLocksUnsupported,
        };
    }
    return error.FileLocksUnsupported;
}

pub fn unlockExclusiveFile(fd: fd_t) void {
    if (comptime is_windows) {
        var overlapped: win.OVERLAPPED = .{};
        _ = win.UnlockFileEx(
            fd,
            0,
            std.math.maxInt(win.DWORD),
            std.math.maxInt(win.DWORD),
            &overlapped,
        );
    }
}

pub fn readFdRaw(fd: fd_t, ptr: [*]u8, len: usize) !usize {
    if (comptime is_windows) {
        if (len == 0) return 0;
        var n: win.DWORD = 0;
        const rc = win.ReadFile(fd, ptr, @intCast(@min(len, std.math.maxInt(win.DWORD))), &n, null);
        if (!rc.toBool()) {
            return switch (win.GetLastError()) {
                232, 109 => error.BrokenPipe,
                995 => error.OperationAborted,
                else => error.Unexpected,
            };
        }
        return n;
    } else {
        const rc = std.c.read(fd, ptr, len);
        if (rc < 0) return error.Unexpected;
        return @intCast(rc);
    }
}

pub fn writeFdRaw(fd: fd_t, ptr: [*]const u8, len: usize) !usize {
    if (comptime is_windows) {
        if (len == 0) return 0;
        var written: win.DWORD = 0;
        const rc = win.WriteFile(fd, ptr, @intCast(@min(len, std.math.maxInt(win.DWORD))), &written, null);
        if (!rc.toBool()) return error.Unexpected;
        return written;
    } else {
        const rc = std.c.write(fd, ptr, len);
        if (rc < 0) return error.Unexpected;
        return @intCast(rc);
    }
}

pub fn writeFdAll(fd: fd_t, bytes: []const u8) bool {
    if (comptime is_windows) {
        var written: win.DWORD = 0;
        var remaining = bytes;
        while (remaining.len > 0) {
            const chunk_len = @min(remaining.len, std.math.maxInt(win.DWORD));
            const rc = win.WriteFile(fd, remaining.ptr, @intCast(chunk_len), &written, null);
            if (!rc.toBool() or written == 0) return false;
            remaining = remaining[written..];
        }
        return true;
    } else {
        var remaining = bytes;
        while (remaining.len > 0) {
            const rc = std.c.write(fd, remaining.ptr, remaining.len);
            if (rc < 0 or rc == 0) return false;
            remaining = remaining[@intCast(rc)..];
        }
        return true;
    }
}

pub fn stdoutFile() std.Io.File {
    if (comptime is_windows) {
        return .{ .handle = win.GetStdHandle(win.STD_OUTPUT_HANDLE), .flags = .{ .nonblocking = false } };
    } else {
        return std.Io.File.stdout();
    }
}

pub fn stdinFile() std.Io.File {
    if (comptime is_windows) {
        return .{ .handle = win.GetStdHandle(win.STD_INPUT_HANDLE), .flags = .{ .nonblocking = false } };
    } else {
        return std.Io.File.stdin();
    }
}

pub fn stderrFile() std.Io.File {
    if (comptime is_windows) {
        return .{ .handle = win.GetStdHandle(win.STD_ERROR_HANDLE), .flags = .{ .nonblocking = false } };
    } else {
        return std.Io.File.stderr();
    }
}

pub const Termios = if (is_windows) WinTermios else std.posix.termios;

pub const WinTermios = struct {
    saved_mode: u32 = 0,
    is_tty: bool = false,
};

pub fn tcgetattr(fd: fd_t) !Termios {
    if (comptime is_windows) {
        var mode: win.DWORD = 0;
        if (!win.GetConsoleMode(fd, &mode).toBool()) return error.NotATerminal;
        return .{ .saved_mode = mode, .is_tty = true };
    } else {
        return std.posix.tcgetattr(fd);
    }
}

pub const TcAction = enum { NOW, FLUSH };

pub fn tcsetattr(fd: fd_t, action: TcAction, termios_state: Termios) !void {
    if (comptime is_windows) {
        if (action == .FLUSH or termios_state.is_tty) {
            if (!win.SetConsoleMode(fd, termios_state.saved_mode).toBool()) return error.Unexpected;
        }
        return;
    } else {
        const posix_action: std.posix.TCSA = switch (action) {
            .NOW => .NOW,
            .FLUSH => .FLUSH,
        };
        try std.posix.tcsetattr(fd, posix_action, termios_state);
    }
}

pub fn enableRaw(fd: fd_t) !void {
    if (comptime is_windows) {
        var mode: win.DWORD = 0;
        if (!win.GetConsoleMode(fd, &mode).toBool()) return error.NotATerminal;
        const cleared = mode & ~(win.ENABLE_ECHO_INPUT | win.ENABLE_LINE_INPUT | win.ENABLE_PROCESSED_INPUT | win.ENABLE_QUICK_EDIT_MODE | win.ENABLE_INSERT_MODE);
        if (!win.SetConsoleMode(fd, cleared | win.ENABLE_VIRTUAL_TERMINAL_INPUT).toBool()) return error.Unexpected;
        return;
    } else {
        var raw = try std.posix.tcgetattr(fd);
        raw.iflag.BRKINT = false;
        raw.iflag.ICRNL = false;
        raw.iflag.INPCK = false;
        raw.iflag.ISTRIP = false;
        raw.iflag.IXON = false;
        raw.iflag.IXOFF = false;
        raw.cflag.CSIZE = .CS8;
        raw.lflag.ECHO = false;
        raw.lflag.ICANON = false;
        raw.lflag.IEXTEN = false;
        raw.lflag.ISIG = false;
        const vmin_idx: usize = switch (builtin.target.os.tag) {
            .linux => 6,
            else => 16,
        };
        const vtime_idx: usize = switch (builtin.target.os.tag) {
            .linux => 5,
            else => 17,
        };
        if (vmin_idx < raw.cc.len and vtime_idx < raw.cc.len) {
            raw.cc[vmin_idx] = 1;
            raw.cc[vtime_idx] = 0;
        }
        try std.posix.tcsetattr(fd, .FLUSH, raw);
    }
}

pub const Layout = struct {
    rows: u16,
    cols: u16,
    xpixel: u16,
    ypixel: u16,
};

pub fn queryLayout(fd: fd_t, _: u32) !Layout {
    if (comptime is_windows) {
        var csbi: win.CONSOLE_SCREEN_BUFFER_INFO = undefined;
        if (!win.GetConsoleScreenBufferInfo(fd, &csbi).toBool()) return error.NotATerminal;
        const rows: i32 = @as(i32, csbi.srWindow.Bottom) - @as(i32, csbi.srWindow.Top) + 1;
        const cols: i32 = @as(i32, csbi.srWindow.Right) - @as(i32, csbi.srWindow.Left) + 1;
        return .{
            .rows = @intCast(@max(rows, 0)),
            .cols = @intCast(@max(cols, 0)),
            .xpixel = 0,
            .ypixel = 0,
        };
    } else {
        var ws: std.posix.winsize = std.mem.zeroes(std.posix.winsize);
        const rc = std.c.ioctl(fd, std.c.T.IOCGWINSZ, &ws);
        if (rc < 0) return error.NotATerminal;
        return .{
            .rows = ws.row,
            .cols = ws.col,
            .xpixel = ws.xpixel,
            .ypixel = ws.ypixel,
        };
    }
}

pub fn pipe() !struct { read_end: fd_t, write_end: fd_t } {
    if (comptime is_windows) {
        var read_handle: win.HANDLE = undefined;
        var write_handle: win.HANDLE = undefined;
        if (!win.CreatePipe(&read_handle, &write_handle, null, 0).toBool()) return error.Unexpected;
        return .{ .read_end = read_handle, .write_end = write_handle };
    } else {
        var fds: [2]std.posix.fd_t = undefined;
        if (std.c.pipe(&fds) != 0) return error.Unexpected;
        return .{ .read_end = fds[0], .write_end = fds[1] };
    }
}

pub fn closeFd(fd: fd_t) void {
    if (comptime is_windows) {
        _ = win.CloseHandle(fd);
    } else {
        _ = std.c.close(fd);
    }
}

pub fn getuid() u32 {
    if (comptime is_windows) {
        return 0;
    } else {
        return std.c.getuid();
    }
}

pub fn getpid() u64 {
    if (comptime is_windows) {
        return win.GetCurrentProcessId();
    } else {
        return @intCast(std.c.getpid());
    }
}

pub fn exitProcess(code: u8) noreturn {
    if (comptime is_windows) {
        win.ExitProcess(code);
    } else {
        std.c._exit(code);
    }
}

const still_active: win.DWORD = 259;

pub fn processExists(pid: pid_t) bool {
    if (comptime is_windows) {
        if (@intFromPtr(pid) == 0) return false;
        var code: win.DWORD = 0;
        if (!win.GetExitCodeProcess(pid, &code).toBool()) return false;
        return code == still_active;
    } else {
        std.posix.kill(pid, 0) catch return false;
        return true;
    }
}

pub fn killProcess(pid: pid_t) !void {
    if (comptime is_windows) {
        if (@intFromPtr(pid) == 0) return error.ProcessNotFound;
        if (!win.TerminateProcess(pid, 1).toBool()) return error.PermissionDenied;
        return;
    } else {
        try std.posix.kill(pid, @fromBackingInt(@intCast(Sig.KILL)));
    }
}

pub fn waitpidBlock(pid: pid_t) !u8 {
    if (comptime is_windows) {
        if (@intFromPtr(pid) == 0) return error.ProcessNotFound;
        _ = win.WaitForSingleObject(pid, win.INFINITE);
        var code: win.DWORD = 0;
        if (!win.GetExitCodeProcess(pid, &code).toBool()) return error.Unexpected;
        return @truncate(code);
    } else {
        var status: c_int = 0;
        while (true) {
            const waited = std.c.waitpid(pid, &status, 0);
            switch (std.c.errno(waited)) {
                .SUCCESS => {
                    if (waited != pid or (status & 0x7f) != 0) return error.ProcessWaitFailed;
                    return @intCast((status >> 8) & 0xff);
                },
                .INTR => continue,
                else => return error.ProcessWaitFailed,
            }
        }
    }
}

pub fn waitpidNohang(pid: pid_t) ?u8 {
    if (comptime is_windows) {
        if (@intFromPtr(pid) == 0) return 0;
        if (win.WaitForSingleObject(pid, 0) != win.WAIT_OBJECT_0) return null;
        var code: win.DWORD = 0;
        if (!win.GetExitCodeProcess(pid, &code).toBool()) return null;
        return @truncate(code);
    } else {
        const waited = std.c.waitpid(pid, null, std.c.W.NOHANG);
        if (waited == pid) return 0;
        return null;
    }
}

pub fn killSig(pid: pid_t, sig: anytype) !void {
    if (comptime is_windows) {
        if (comptime @TypeOf(sig) == @TypeOf(0)) {
            if (sig == 0) {
                if (!processExists(pid)) return error.ProcessNotFound;
                return;
            }
        }
        return killProcess(pid);
    } else {
        try std.posix.kill(pid, sig);
    }
}

pub fn killSigZero(pid: pid_t) !void {
    if (comptime is_windows) {
        if (!processExists(pid)) return error.ProcessNotFound;
    } else {
        try std.posix.kill(pid, @fromBackingInt(@intCast(0)));
    }
}

pub fn killGroup(pid: pid_t, sig: anytype) !void {
    if (comptime is_windows) {
        if (comptime @TypeOf(sig) == @TypeOf(0)) {
            if (sig == 0) {
                if (!processExists(pid)) return error.ProcessNotFound;
                return;
            }
        }
        return killProcess(pid);
    } else {
        try std.posix.kill(-pid, sig);
    }
}

pub fn negPid(pid: pid_t) pid_t {
    if (comptime is_windows) {
        return pid;
    } else {
        return -pid;
    }
}

pub fn pollStdinReady(fd: fd_t) !bool {
    if (comptime is_windows) {
        if (isatty(fd)) {
            var events: win.DWORD = 0;
            if (!win.GetNumberOfConsoleInputEvents(fd, &events).toBool()) return error.Unexpected;
            return events > 0;
        }
        var avail: win.DWORD = 0;
        if (!win.PeekNamedPipe(fd, null, 0, null, &avail, null).toBool()) return error.Unexpected;
        return avail > 0;
    } else {
        var fds = [_]std.posix.pollfd{.{ .fd = fd, .events = std.posix.POLL.IN, .revents = 0 }};
        const rc = std.posix.poll(&fds, 0) catch return error.Unexpected;
        return rc > 0 and (fds[0].revents & std.posix.POLL.IN) != 0;
    }
}

pub const SocketPollFd = struct {
    fd: fd_t,
    events: i16,
    revents: i16,
};

pub const SockaddrBuffer = struct {
    bytes: [128]u8 align(8) = undefined,
};

var wsa_started: if (is_windows) bool else void = if (is_windows) false else {};

pub fn socketEnsureInit() void {
    if (comptime is_windows) {
        if (wsa_started) return;
        var data: win.WSADATA = undefined;
        _ = win.WSAStartup(0x0202, &data);
        wsa_started = true;
    }
}

pub fn socketCreate(family: u16) !fd_t {
    if (comptime is_windows) {
        socketEnsureInit();
        const s = win.WSASocketW(@intCast(family), win.SOCK_STREAM, win.IPPROTO_TCP, null, 0, 0);
        if (@intFromPtr(s) == 0) return error.SocketOpenFailed;
        return @ptrCast(s);
    } else {
        const rc = std.posix.system.socket(family, std.posix.SOCK.STREAM, 0);
        switch (std.posix.errno(rc)) {
            .SUCCESS => return @intCast(rc),
            .INTR => return error.SocketOpenFailed,
            .AFNOSUPPORT => return error.AddressFamilyUnsupported,
            .MFILE => return error.ProcessFdQuotaExceeded,
            .NFILE => return error.SystemFdQuotaExceeded,
            .NOBUFS, .NOMEM => return error.SystemResources,
            else => return error.SocketOpenFailed,
        }
    }
}

pub fn socketConnect(fd: fd_t, addr: *const SockaddrBuffer) !void {
    if (comptime is_windows) {
        const rc = win.connect(@ptrCast(fd), @ptrCast(@alignCast(&addr.bytes)), @sizeOf(win.sockaddr));
        if (rc != 0) {
            const err = win.WSAGetLastError();
            return switch (err) {
                win.WSAEINTR => error.ConnectInterrupted,
                // A non-blocking connect answers WSAEWOULDBLOCK, where POSIX
                // answers EINPROGRESS.
                win.WSAEINPROGRESS, win.WSAEALREADY, win.WSAEWOULDBLOCK => error.ConnectInProgress,
                win.WSAEAFNOSUPPORT => error.AddressFamilyUnsupported,
                win.WSAECONNREFUSED => error.ConnectionRefused,
                win.WSAENETUNREACH, win.WSAEHOSTUNREACH => error.NetworkUnreachable,
                win.WSAETIMEDOUT => error.ConnectionTimedOut,
                win.WSAEADDRNOTAVAIL => error.AddressNotAvailable,
                win.WSAEISCONN => return,
                else => error.ConnectionFailed,
            };
        }
        return;
    } else {
        const rc = std.posix.system.connect(fd, @ptrCast(@alignCast(&addr.bytes)), 128);
        switch (std.posix.errno(rc)) {
            .SUCCESS => return,
            .INTR => return error.ConnectInterrupted,
            .INPROGRESS, .ALREADY => return error.ConnectInProgress,
            .AFNOSUPPORT => return error.AddressFamilyUnsupported,
            .CONNREFUSED => return error.ConnectionRefused,
            .NETUNREACH, .HOSTUNREACH => return error.NetworkUnreachable,
            .TIMEDOUT => return error.ConnectionTimedOut,
            .ADDRNOTAVAIL => return error.AddressNotAvailable,
            .ISCONN => return,
            else => return error.ConnectionFailed,
        }
    }
}

pub fn socketRead(fd: fd_t, buf: []u8) !usize {
    if (comptime is_windows) {
        if (buf.len == 0) return 0;
        const rc = win.recv(@ptrCast(fd), buf.ptr, @intCast(@min(buf.len, std.math.maxInt(c_int))), 0);
        if (rc < 0) {
            const err = win.WSAGetLastError();
            return switch (err) {
                win.WSAEWOULDBLOCK => error.WouldBlock,
                win.WSAEINTR => error.Interrupted,
                win.WSAECONNRESET => error.ConnectionResetByPeer,
                else => error.InputOutput,
            };
        }
        return @intCast(rc);
    } else {
        const rc = std.posix.system.read(fd, buf.ptr, buf.len);
        switch (std.posix.errno(rc)) {
            .SUCCESS => return @intCast(rc),
            .AGAIN => return error.WouldBlock,
            .INTR => return error.Interrupted,
            .CONNRESET => return error.ConnectionResetByPeer,
            else => return error.InputOutput,
        }
    }
}

pub fn socketWrite(fd: fd_t, buf: []const u8) !usize {
    if (comptime is_windows) {
        if (buf.len == 0) return 0;
        const rc = win.send(@ptrCast(fd), buf.ptr, @intCast(@min(buf.len, std.math.maxInt(c_int))), 0);
        if (rc < 0) {
            const err = win.WSAGetLastError();
            return switch (err) {
                win.WSAEWOULDBLOCK => error.WouldBlock,
                win.WSAEINTR => error.Interrupted,
                win.WSAECONNRESET => error.ConnectionResetByPeer,
                else => error.InputOutput,
            };
        }
        return @intCast(rc);
    } else {
        const rc = std.posix.system.write(fd, buf.ptr, buf.len);
        switch (std.posix.errno(rc)) {
            .SUCCESS => return @intCast(rc),
            .AGAIN => return error.WouldBlock,
            .INTR => return error.Interrupted,
            .PIPE => return error.BrokenPipe,
            else => return error.InputOutput,
        }
    }
}

pub const SocketTimeoutDirection = enum {
    receive,
    send,
};

/// Sets a Winsock socket timeout in milliseconds, as required by SO_RCVTIMEO
/// and SO_SNDTIMEO on Windows. Returns the WSA error code on failure.
pub fn setWindowsSocketTimeout(
    socket: std.posix.socket_t,
    direction: SocketTimeoutDirection,
    seconds: i64,
) ?i32 {
    if (comptime is_windows) {
        const non_negative_seconds: u64 = @intCast(@max(seconds, 0));
        const timeout_ms: win.DWORD = @intCast(@min(
            non_negative_seconds *| 1000,
            std.math.maxInt(win.DWORD),
        ));
        const option = switch (direction) {
            .receive => win.SO_RCVTIMEO,
            .send => win.SO_SNDTIMEO,
        };
        const rc = win.setsockopt(
            @ptrCast(socket),
            win.SOL_SOCKET,
            option,
            std.mem.asBytes(&timeout_ms).ptr,
            @sizeOf(win.DWORD),
        );
        return if (rc == 0) null else win.WSAGetLastError();
    }
    unreachable;
}

pub fn socketClose(fd: fd_t) void {
    if (comptime is_windows) {
        _ = win.closesocket(@ptrCast(fd));
    } else {
        _ = std.posix.system.close(fd);
    }
}

/// The failure a socket reports, independent of whether the platform answers
/// with a POSIX errno or a WSA code.
pub const SocketErrorKind = enum {
    connection_refused,
    connection_reset,
    timed_out,
    network_down,
    network_unreachable,
    host_unreachable,
    broken_pipe,
    not_connected,
    system_resources,
    input_output,
    invalid_descriptor,
    canceled,
    unknown,
};

/// The pending error on a socket, as `getsockopt(SO_ERROR)` reports it, or null
/// when the socket has none.
pub fn socketPendingErrorKind(fd: fd_t) !?SocketErrorKind {
    if (comptime is_windows) {
        var value: c_int = 0;
        var len: c_int = @sizeOf(c_int);
        if (win.getsockopt(@ptrCast(fd), win.SOL_SOCKET, win.SO_ERROR, std.mem.asBytes(&value).ptr, &len) != 0) {
            return error.SocketOptionFailed;
        }
        if (value == 0) return null;
        return switch (value) {
            win.WSAECONNREFUSED => .connection_refused,
            win.WSAECONNRESET, win.WSAECONNABORTED => .connection_reset,
            win.WSAETIMEDOUT => .timed_out,
            win.WSAENETDOWN => .network_down,
            win.WSAENETUNREACH => .network_unreachable,
            win.WSAEHOSTUNREACH, win.WSAEHOSTDOWN => .host_unreachable,
            win.WSAENOTCONN => .not_connected,
            win.WSAENOBUFS, win.WSAENOMEM => .system_resources,
            win.WSAEBADF, win.WSAENOTSOCK => .invalid_descriptor,
            win.WSAEINTR => .canceled,
            else => .unknown,
        };
    } else {
        var value: c_int = 0;
        var len: std.c.socklen_t = @sizeOf(c_int);
        if (std.c.getsockopt(fd, std.posix.SOL.SOCKET, std.posix.SO.ERROR, &value, &len) != 0) {
            return error.SocketOptionFailed;
        }
        if (value == 0) return null;
        return switch (@as(std.posix.E, @fromBackingInt(@intCast(value)))) {
            .CONNREFUSED => .connection_refused,
            .CONNRESET => .connection_reset,
            .TIMEDOUT => .timed_out,
            .NETDOWN => .network_down,
            .NETUNREACH => .network_unreachable,
            .HOSTUNREACH => .host_unreachable,
            .PIPE => .broken_pipe,
            .NOTCONN => .not_connected,
            .NOBUFS, .NOMEM => .system_resources,
            .IO => .input_output,
            .BADF => .invalid_descriptor,
            .CANCELED => .canceled,
            else => .unknown,
        };
    }
}

pub fn socketSetNonblocking(fd: fd_t) !void {
    if (comptime is_windows) {
        var one: win.ULONG = 1;
        if (win.ioctlsocket(@ptrCast(fd), @bitCast(win.FIONBIO), &one) != 0) return error.Unexpected;
        return;
    } else {
        while (true) {
            const flags = std.posix.system.fcntl(fd, std.posix.F.GETFL, @as(usize, 0));
            switch (std.posix.errno(flags)) {
                .SUCCESS => {
                    const next = flags | std.posix.O.NONBLOCK;
                    _ = std.posix.system.fcntl(fd, std.posix.F.SETFL, next);
                    return;
                },
                .INTR => continue,
                else => return error.Unexpected,
            }
        }
    }
}

pub fn socketSetCloexec(fd: fd_t) !void {
    if (comptime is_windows) {
        if (@intFromPtr(fd) == 0) return error.Unexpected;
        return;
    } else {
        while (true) {
            const rc = std.posix.system.fcntl(fd, std.posix.F.SETFD, @as(usize, std.posix.FD_CLOEXEC));
            switch (std.posix.errno(rc)) {
                .SUCCESS => return,
                .INTR => continue,
                else => return error.Unexpected,
            }
        }
    }
}

pub const POLL_IN: i16 = 1;
pub const POLL_OUT: i16 = 4;
pub const POLL_ERR: i16 = 8;
pub const POLL_HUP: i16 = 16;
pub const POLL_NVAL: i16 = 32;

pub fn pollFds(fds: []SocketPollFd, timeout_ms: i32) !usize {
    if (comptime is_windows) {
        const start: u64 = win.GetTickCount64();
        while (true) {
            var ready: usize = 0;
            for (fds) |*f| {
                const readable = pollStdinReady(f.fd) catch false;
                if (readable) {
                    f.revents = POLL_IN;
                    ready += 1;
                }
            }
            if (ready > 0) return ready;
            if (timeout_ms >= 0 and win.GetTickCount64() - start >= @as(u64, @intCast(timeout_ms))) return 0;
            if (comptime is_windows) {
                win.Sleep(5);
            } else {
                std.Thread.sleep(5 * std.time.ns_per_ms);
            }
        }
    } else {
        var pfds: [64]std.posix.pollfd = undefined;
        if (fds.len > pfds.len) return error.SystemResources;
        for (fds, 0..) |f, i| {
            pfds[i] = .{ .fd = f.fd, .events = f.events, .revents = 0 };
        }
        const rc = std.posix.poll(pfds[0..fds.len], timeout_ms) catch |err| switch (err) {
            error.NetworkDown => return error.NetworkDown,
            error.SystemResources => return error.SystemResources,
            error.Unexpected => return error.Unexpected,
        };
        var ready: usize = 0;
        for (fds, 0..) |*f, i| {
            f.revents = pfds[i].revents;
            if (pfds[i].revents != 0) ready += 1;
        }
        _ = rc;
        return ready;
    }
}

/// Translates the POSIX event bits callers use into WSAPoll's own bits.
fn winsockEvents(events: i16) i16 {
    var translated: i16 = 0;
    if ((events & POLL_IN) != 0) translated |= win.POLLIN;
    if ((events & POLL_OUT) != 0) translated |= win.POLLOUT;
    return translated;
}

/// Translates WSAPoll's reported bits back into the POSIX ones callers read.
fn posixRevents(revents: i16) i16 {
    var translated: i16 = 0;
    if ((revents & (win.POLLIN | win.POLLPRI)) != 0) translated |= POLL_IN;
    if ((revents & win.POLLOUT) != 0) translated |= POLL_OUT;
    if ((revents & win.POLLERR) != 0) translated |= POLL_ERR;
    if ((revents & win.POLLHUP) != 0) translated |= POLL_HUP;
    if ((revents & win.POLLNVAL) != 0) translated |= POLL_NVAL;
    return translated;
}

pub fn socketPoll(fds: []SocketPollFd, timeout_ms: i32) !usize {
    if (comptime is_windows) {
        if (fds.len == 0) return 0;
        var wfds: [64]win.WSAPOLLFD = undefined;
        for (fds, 0..) |f, i| {
            wfds[i] = .{ .fd = @ptrCast(f.fd), .events = winsockEvents(f.events), .revents = 0 };
        }
        const rc = win.WSAPoll(&wfds, @intCast(fds.len), timeout_ms);
        if (rc < 0) return error.Unexpected;
        var ready: usize = 0;
        for (fds, 0..) |*f, i| {
            f.revents = posixRevents(wfds[i].revents);
            if (f.revents != 0) ready += 1;
        }
        return ready;
    } else {
        var pfds: [64]std.posix.pollfd = undefined;
        for (fds, 0..) |f, i| {
            pfds[i] = .{ .fd = f.fd, .events = f.events, .revents = 0 };
        }
        const rc = std.posix.system.poll(&pfds, @intCast(fds.len), timeout_ms);
        switch (std.posix.errno(rc)) {
            .SUCCESS => {
                var ready: usize = 0;
                for (fds, 0..) |*f, i| {
                    f.revents = pfds[i].revents;
                    if (pfds[i].revents != 0) ready += 1;
                }
                return ready;
            },
            .INTR => return 0,
            else => return error.Unexpected,
        }
    }
}

/// One handle of an `IOCTL_AFD_POLL` request, and what it reported.
const AfdPollHandleInfo = extern struct {
    Handle: std.os.windows.HANDLE,
    PollEvents: u32,
    Status: std.os.windows.NTSTATUS,
};

/// What `IOCTL_AFD_POLL` takes and reports. `Timeout` counts 100 ns units;
/// zero asks for what is ready now.
const AfdPollInfo = extern struct {
    Timeout: std.os.windows.LARGE_INTEGER,
    NumberOfHandles: u32,
    Exclusive: u32,
    Handles: [1]AfdPollHandleInfo,
};

/// `AFD_POLL_ACCEPT`: a connection is waiting on a listening socket.
const afd_poll_accept: u32 = 0x0080;

/// How long an AFD poll that is still in flight is waited for. A poll with no
/// timeout answers at once, so this only bounds a request that never lands.
const afd_poll_wait_ms: win.DWORD = 1_000;

/// `AFD_POLL_RECEIVE`: bytes are waiting on a connected socket.
const afd_poll_receive: u32 = 0x0001;
/// `AFD_POLL_DISCONNECT` and `AFD_POLL_ABORT`: the peer is gone, so a read
/// returns end of stream instead of blocking.
const afd_poll_disconnect: u32 = 0x0008;
const afd_poll_abort: u32 = 0x0010;

/// Whether a connected socket that `std` created has bytes waiting, or its
/// peer went away. Same reason as `socketAcceptPending`: the handle is an AFD
/// endpoint, so `socketPoll` cannot serve it.
pub fn socketReceivePending(fd: fd_t) !bool {
    if (comptime is_windows) {
        const windows = std.os.windows;
        const event = win.CreateEventW(null, .FALSE, .FALSE, null) orelse return error.Unexpected;
        defer _ = win.CloseHandle(event);
        var info: AfdPollInfo = .{
            .Timeout = 0,
            .NumberOfHandles = 1,
            .Exclusive = 0,
            .Handles = .{.{
                .Handle = fd,
                .PollEvents = afd_poll_receive | afd_poll_disconnect | afd_poll_abort,
                .Status = .SUCCESS,
            }},
        };
        var iosb: windows.IO_STATUS_BLOCK = undefined;
        switch (windows.ntdll.NtDeviceIoControlFile(
            fd,
            event,
            null,
            null,
            &iosb,
            windows.IOCTL.AFD.POLL,
            &info,
            @sizeOf(AfdPollInfo),
            &info,
            @sizeOf(AfdPollInfo),
        )) {
            .SUCCESS => {},
            .PENDING => if (win.WaitForSingleObject(event, afd_poll_wait_ms) != win.WAIT_OBJECT_0) return error.Unexpected,
            else => return error.Unexpected,
        }
        return info.NumberOfHandles != 0 and
            (info.Handles[0].PollEvents &
                (afd_poll_receive | afd_poll_disconnect | afd_poll_abort)) != 0;
    } else {
        var fds = [_]SocketPollFd{.{ .fd = fd, .events = POLL_IN, .revents = 0 }};
        return try socketPoll(&fds, 0) != 0;
    }
}

/// Whether a connection is waiting on a listening socket that `std` created.
/// `std` opens Windows sockets as AFD endpoints, which are not Winsock
/// SOCKETs: `socketPoll` answers `WSAENOTSOCK` for them and Winsock's `accept`
/// cannot take a connection from them either. This asks AFD itself, which
/// reports without taking the connection, so the standard `accept` can then
/// take it without waiting.
pub fn socketAcceptPending(fd: fd_t) !bool {
    if (comptime is_windows) {
        const windows = std.os.windows;
        const event = win.CreateEventW(null, .FALSE, .FALSE, null) orelse return error.Unexpected;
        defer _ = win.CloseHandle(event);
        var info: AfdPollInfo = .{
            .Timeout = 0,
            .NumberOfHandles = 1,
            .Exclusive = 0,
            .Handles = .{.{ .Handle = fd, .PollEvents = afd_poll_accept, .Status = .SUCCESS }},
        };
        var iosb: windows.IO_STATUS_BLOCK = undefined;
        switch (windows.ntdll.NtDeviceIoControlFile(
            fd,
            event,
            null,
            null,
            &iosb,
            windows.IOCTL.AFD.POLL,
            &info,
            @sizeOf(AfdPollInfo),
            &info,
            @sizeOf(AfdPollInfo),
        )) {
            .SUCCESS => {},
            // The endpoint is asynchronous, so the request can still be in
            // flight.
            .PENDING => if (win.WaitForSingleObject(event, afd_poll_wait_ms) != win.WAIT_OBJECT_0) return error.Unexpected,
            else => return error.Unexpected,
        }
        // AFD answers into the same buffer, and only writes the handles that
        // reported something: `NumberOfHandles` counts those, and the request's
        // own values stay in place for a handle that reported nothing.
        return info.NumberOfHandles != 0 and (info.Handles[0].PollEvents & afd_poll_accept) != 0;
    } else {
        var fds = [_]SocketPollFd{.{ .fd = fd, .events = POLL_IN, .revents = 0 }};
        return try socketPoll(&fds, 0) != 0;
    }
}

pub fn addrBuildV4(storage: *SockaddrBuffer, port: u16, addr: [4]u8) usize {
    if (comptime is_windows) {
        const sa: *win.sockaddr_in = @ptrCast(@alignCast(&storage.bytes));
        sa.* = .{
            .sin_family = win.AF_INET,
            .sin_port = std.mem.nativeToBig(u16, port),
            .sin_addr = .{ .S_un = .{ .S_addr = std.mem.readInt(u32, &addr, .little) } },
            .sin_zero = @splat(0),
        };
        return @sizeOf(win.sockaddr_in);
    } else {
        const sa: *std.posix.sockaddr.in = @ptrCast(@alignCast(&storage.bytes));
        sa.* = .{
            .port = std.mem.nativeToBig(u16, port),
            .addr = @bitCast(addr),
        };
        return @sizeOf(std.posix.sockaddr.in);
    }
}

pub fn addrBuildV6(storage: *SockaddrBuffer, port: u16, addr: [16]u8, scope_id: u32) usize {
    if (comptime is_windows) {
        const sa: *win.sockaddr_in6 = @ptrCast(@alignCast(&storage.bytes));
        sa.* = .{
            .sin6_family = win.AF_INET6,
            .sin6_port = std.mem.nativeToBig(u16, port),
            .sin6_flowinfo = 0,
            .sin6_addr = .{ .u = addr },
            .sin6_scope_id = scope_id,
        };
        return @sizeOf(win.sockaddr_in6);
    } else {
        const sa: *std.posix.sockaddr.in6 = @ptrCast(@alignCast(&storage.bytes));
        sa.* = .{
            .port = std.mem.nativeToBig(u16, port),
            .flowinfo = 0,
            .addr = addr,
            .scope_id = scope_id,
        };
        return @sizeOf(std.posix.sockaddr.in6);
    }
}

/// Resolves the path an open directory handle names. The caller owns the
/// returned path and frees it with `alloc`.
pub fn dirPathFromHandle(alloc: std.mem.Allocator, handle: fd_t) ![]u8 {
    if (comptime is_windows) {
        var buf: [4096]u16 = undefined;
        const n = win.GetFinalPathNameByHandleW(handle, @ptrCast(&buf), buf.len, 0);
        if (n == 0 or n > buf.len) return error.FileNotFound;
        var out: [4096 * 2]u8 = undefined;
        const written = win.WideCharToMultiByte(
            65001,
            0,
            buf[0..n].ptr,
            @intCast(n),
            @ptrCast(&out),
            @intCast(out.len),
            null,
            null,
        );
        if (written == 0) return error.Unexpected;
        const decoded = out[0..@intCast(written)];
        if (std.mem.startsWith(u8, decoded, "\\\\?\\UNC\\")) {
            return alloc.print(
                "\\\\{s}",
                .{decoded["\\\\?\\UNC\\".len..]},
            );
        }
        if (std.mem.startsWith(u8, decoded, "\\\\?\\")) {
            return alloc.dupe(u8, decoded["\\\\?\\".len..]);
        }
        return alloc.dupe(u8, decoded);
    } else {
        var fd_path_buf: [64:0]u8 = undefined;
        _ = std.fmt.bufPrintZ(&fd_path_buf, "/proc/self/fd/{d}", .{handle}) catch return error.FileNotFound;
        var link_buf: [std.Io.Dir.max_path_bytes]u8 = undefined;
        const rc = std.c.readlink(&fd_path_buf, &link_buf, link_buf.len);
        if (rc < 0) return error.FileNotFound;
        return alloc.dupe(u8, link_buf[0..@intCast(rc)]);
    }
}

/// The path a reparse point resolves to, which `GetFullPathNameW` does not do.
/// Null for every other path, so callers keep the string-normalised form they
/// already compare against. A reparse point whose target is gone fails with
/// `error.FileNotFound`, which is what POSIX `realpath` reports for a dangling
/// link.
pub fn windowsFinalPath(alloc: std.mem.Allocator, path: []const u8) !?[]u8 {
    if (comptime !is_windows) return null;
    const path_w = try std.unicode.utf8ToUtf16LeAllocZ(std.heap.page_allocator, path);
    defer std.heap.page_allocator.free(path_w);

    const attributes = win.GetFileAttributesW(path_w.ptr);
    if (attributes == win.INVALID_FILE_ATTRIBUTES) return null;
    if ((attributes & win.FILE_ATTRIBUTE_REPARSE_POINT) == 0) return null;

    const handle = win.CreateFileW(
        path_w.ptr,
        win.FILE_READ_ATTRIBUTES,
        win.FILE_SHARE_READ | win.FILE_SHARE_WRITE | win.FILE_SHARE_DELETE,
        null,
        win.OPEN_EXISTING,
        win.FILE_FLAG_BACKUP_SEMANTICS,
        null,
    );
    if (handle == win.INVALID_HANDLE_VALUE) return error.FileNotFound;
    defer _ = win.CloseHandle(handle);
    return dirPathFromHandle(alloc, handle) catch null;
}

pub fn windowsFullPath(alloc: std.mem.Allocator, path: []const u8) ![]u8 {
    if (comptime is_windows) {
        const path_w = try std.unicode.utf8ToUtf16LeAllocZ(std.heap.page_allocator, path);
        defer std.heap.page_allocator.free(path_w);
        var buf: [4096:0]u16 = undefined;
        const n = win.GetFullPathNameW(path_w.ptr, buf.len, @ptrCast(&buf), null);
        if (n == 0) return error.FileNotFound;
        if (n > buf.len) return error.NameTooLong;
        const resolved_w = buf[0..n];
        return std.unicode.utf16LeToUtf8Alloc(alloc, resolved_w);
    } else {
        var buf: [std.Io.Dir.max_path_bytes]u8 = undefined;
        const path_z = try std.fmt.bufPrintZ(&buf, "{s}", .{path});
        var result_buf: [std.Io.Dir.max_path_bytes]u8 = undefined;
        const ptr = std.c.realpath(path_z, &result_buf) orelse return error.FileNotFound;
        return alloc.dupe(u8, std.mem.sliceTo(ptr, 0));
    }
}

// Windows C runtime has no POSIX signal-set API, yet std.posix exposes
// sigemptyset/sigaddset/sigdelset/sigismember/sigprocmask on every target and
// forwards them to libc. Any compiled POSIX signal path (even one that is never
// reached at runtime) therefore leaves undefined symbols at link time. Windows
// has no POSIX signal mask either, so these shims keep the link intact and
// report an empty set. Signal delivery itself goes through win_api helpers.
fn winSigSetEmpty(_: ?*anyopaque) callconv(.c) c_int {
    return 0;
}

fn winSigSetAdd(_: ?*anyopaque, _: c_int) callconv(.c) c_int {
    return 0;
}

fn winSigSetDel(_: ?*anyopaque, _: c_int) callconv(.c) c_int {
    return 0;
}

fn winSigSetMember(_: ?*const anyopaque, _: c_int) callconv(.c) c_int {
    return 0;
}

fn winSigProcMask(_: c_int, _: ?*const anyopaque, _: ?*anyopaque) callconv(.c) c_int {
    return 0;
}

comptime {
    if (is_windows) {
        @export(&winSigSetEmpty, .{ .name = "sigemptyset" });
        @export(&winSigSetAdd, .{ .name = "sigaddset" });
        @export(&winSigSetDel, .{ .name = "sigdelset" });
        @export(&winSigSetMember, .{ .name = "sigismember" });
        @export(&winSigProcMask, .{ .name = "sigprocmask" });
    }
}
