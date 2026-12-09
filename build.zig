const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    // Debug logs are off by default so a consuming application does not get
    // cronz messages mixed into its own log stream. Pass .{ .logs = true }
    // when depending on cronz to opt in.
    const enable_logs = b.option(bool, "logs", "Enable cronz debug logs") orelse false;
    const build_options = b.addOptions();
    build_options.addOption(bool, "debug_logs", enable_logs);
    const options_module = build_options.createModule();

    const module = b.addModule("cronz", .{
        .root_source_file = b.path("src/cronz.zig"),
        .target = target,
        .optimize = optimize,
    });
    module.addImport("build_options", options_module);

    const test_module = b.createModule(.{
        .root_source_file = b.path("src/cronz.zig"),
        .target = target,
        .optimize = optimize,
    });
    test_module.addImport("cronz", module);
    test_module.addImport("build_options", options_module);

    const unit_tests = b.addTest(.{
        .root_module = test_module,
    });
    const run_exe_tests = b.addRunArtifact(unit_tests);
    const test_step = b.step("test", "Run tests");
    test_step.dependOn(&run_exe_tests.step);
}
