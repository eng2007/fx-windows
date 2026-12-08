const std = @import("std");
const builtin = @import("builtin");

/// Windows socket polling. The MCP module imports only the standard library,
/// so the one declaration `std` lacks is repeated here.
const win = if (builtin.target.os.tag == .windows) struct {
    const WSAPOLLFD = extern struct {
        fd: usize,
        events: i16,
        revents: i16,
    };
    const POLLIN: i16 = 0x0300;
    const POLLERR: i16 = 0x0001;
    const POLLHUP: i16 = 0x0002;
    extern "ws2_32" fn WSAPoll(fdarray: [*]WSAPOLLFD, nfds: u32, timeout: c_int) callconv(.winapi) c_int;
} else struct {};

/// Whether the socket has bytes to read, waiting at most `timeout_ms`.
/// Windows answers through `WSAPoll`, which `std.posix.poll` cannot reach.
pub fn socketReadable(fd: std.posix.socket_t, timeout_ms: i32) !bool {
    if (comptime builtin.target.os.tag == .windows) {
        var fds = [_]win.WSAPOLLFD{.{
            .fd = @intFromPtr(fd),
            .events = win.POLLIN,
            .revents = 0,
        }};
        const rc = win.WSAPoll(&fds, 1, timeout_ms);
        if (rc < 0) return error.Unexpected;
        return rc > 0 and (fds[0].revents & (win.POLLIN | win.POLLHUP | win.POLLERR)) != 0;
    } else {
        var fds = [_]std.posix.pollfd{.{ .fd = fd, .events = std.posix.POLL.IN, .revents = 0 }};
        const rc = try std.posix.poll(&fds, timeout_ms);
        return rc > 0;
    }
}
