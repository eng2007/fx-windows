const std = @import("std");
const builtin = @import("builtin");

/// The Permissions value for a POSIX mode. Windows keeps file privacy in its
/// access control lists rather than a mode, and its Permissions enum has no
/// `fromMode`, so the value is unused there.
pub fn fromMode(mode: u32) std.Io.File.Permissions {
    if (comptime builtin.target.os.tag == .windows) {
        return @fromBackingInt(@intCast(0));
    } else {
        return std.Io.File.Permissions.fromMode(mode);
    }
}

/// The mode of a file's Permissions. Windows has no POSIX mode, so this is the
/// private-file value the POSIX path would check for; the privacy checks that
/// compare against it rely on the Windows ACL instead.
pub fn toMode(permissions: std.Io.File.Permissions) u32 {
    if (comptime builtin.target.os.tag == .windows) {
        return 0o600;
    } else {
        return @intCast(permissions.toMode());
    }
}

/// The mode of a directory's Permissions. See `toMode`.
pub fn dirToMode(permissions: std.Io.File.Permissions) u32 {
    if (comptime builtin.target.os.tag == .windows) {
        return 0o700;
    } else {
        return @intCast(permissions.toMode());
    }
}

/// Applies permissions to a directory entry. Windows has no POSIX mode bits
/// and std's Dir.setFilePermissions panics there, so it is a no-op.
pub const setDirEntryPermissions = if (builtin.target.os.tag == .windows) struct {
    pub fn apply(_: std.Io.Dir, _: std.Io, _: []const u8, _: std.Io.File.Permissions, _: std.Io.Dir.SetFilePermissionsOptions) !void {}
}.apply else struct {
    pub fn apply(
        dir: std.Io.Dir,
        io: std.Io,
        sub_path: []const u8,
        permissions: std.Io.File.Permissions,
        options: std.Io.Dir.SetFilePermissionsOptions,
    ) !void {
        try dir.setFilePermissions(io, sub_path, permissions, options);
    }
}.apply;
