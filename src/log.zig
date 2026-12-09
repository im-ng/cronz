const std = @import("std");

const enabled = @import("build_options").debug_logs;
const scoped = std.log.scoped(.cronz);

/// Debug messages are compiled in only when cronz is built with -Dlogs=true.
/// External consumers get a quiet library by default.
pub fn debug(comptime format: []const u8, args: anytype) void {
    if (!enabled) {
        return;
    }
    scoped.debug(format, args);
}

/// Errors always reach the host application's logger.
pub fn err(comptime format: []const u8, args: anytype) void {
    scoped.err(format, args);
}
