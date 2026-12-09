const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    const logs = b.option(bool, "logs", "Enable cronz debug logs") orelse false;
    const cronz = b.dependency("cronz", .{ .logs = logs });

    inline for ([_]struct {
        name: []const u8,
        src: []const u8,
    }{
        .{ .name = "basic", .src = "basic/main.zig" },
        .{ .name = "thread", .src = "thread_mode/main.zig" },
        .{ .name = "schedules", .src = "schedules/main.zig" },
        .{ .name = "lifecycle", .src = "lifecycle/main.zig" },
    }) |example| {
        const exe = b.addExecutable(.{
            .name = example.name,
            .root_module = b.createModule(.{
                .root_source_file = b.path(example.src),
                .target = target,
                .optimize = optimize,
            }),
        });
        exe.root_module.addImport("cronz", cronz.module("cronz"));

        b.installArtifact(exe);

        const run_cmd = b.addRunArtifact(exe);
        run_cmd.step.dependOn(b.getInstallStep());
        run_cmd.addPassthruArgs();
        const run_step = b.step(example.name, "Run the " ++ example.name ++ " example");
        run_step.dependOn(&run_cmd.step);
    }

    const test_module = b.createModule(.{
        .root_source_file = b.path("tests.zig"),
        .target = target,
        .optimize = optimize,
    });
    test_module.addImport("cronz", cronz.module("cronz"));
    const unit_tests = b.addTest(.{ .root_module = test_module });
    const run_tests = b.addRunArtifact(unit_tests);
    const test_step = b.step("test", "Run example tests");
    test_step.dependOn(&run_tests.step);
}
