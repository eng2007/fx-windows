const std = @import("std");
const builtin = @import("builtin");

/// A process id from its decimal text. Windows keeps a pid as an opaque
/// process handle, so the text becomes the handle value the token reader
/// produced.
pub fn parse(text: []const u8) !std.posix.pid_t {
    if (comptime builtin.target.os.tag == .windows) {
        const value = try std.fmt.parseInt(usize, text, 10);
        if (value == 0) return error.InvalidCharacter;
        return @ptrFromInt(value);
    } else {
        return std.fmt.parseInt(std.posix.pid_t, text, 10);
    }
}
