const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    // Dependencies
    const raylib_dep = b.dependency("raylib_zig", .{
        .target = target,
        .optimize = optimize,
    });
    const raylib = raylib_dep.module("raylib");
    const raylib_artifact = raylib_dep.artifact("raylib");

    const stdb_dep = b.dependency("spacetimedb_zig", .{
        .target = target,
        .optimize = optimize,
    });
    const stdb_artifact = stdb_dep.artifact("spacetimedb");

    // Main executable
    const exe = b.addExecutable(.{
        .name = "click-arena",
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/main.zig"),
            .target = target,
            .optimize = optimize,
            .imports = &.{
                .{ .name = "raylib", .module = raylib },
                .{ .name = "spacetimedb", .module = stdb_artifact.root_module },
            },
        }),
    });
    exe.root_module.linkLibrary(raylib_artifact);
    exe.root_module.linkLibrary(stdb_artifact);

    b.installArtifact(exe);

    // Run step
    const run_cmd = b.addRunArtifact(exe);
    run_cmd.step.dependOn(b.getInstallStep());
    if (b.args) |args| {
        run_cmd.addArgs(args);
    }
    const run_step = b.step("run", "Run Click Arena");
    run_step.dependOn(&run_cmd.step);

    // Zigcheck dependency
    const zigcheck_dep = b.dependency("zigcheck", .{
        .target = target,
        .optimize = optimize,
    });
    const zigcheck = zigcheck_dep.module("zigcheck");

    // Tests
    const tests = b.addTest(.{
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/tests.zig"),
            .target = target,
            .optimize = optimize,
            .imports = &.{
                .{ .name = "zigcheck", .module = zigcheck },
            },
        }),
    });
    const run_tests = b.addRunArtifact(tests);
    const test_step = b.step("test", "Run property tests");
    test_step.dependOn(&run_tests.step);

    // Check step
    const check = b.addExecutable(.{
        .name = "click-arena",
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/main.zig"),
            .target = target,
            .optimize = optimize,
            .imports = &.{
                .{ .name = "raylib", .module = raylib },
                .{ .name = "spacetimedb", .module = stdb_artifact.root_module },
            },
        }),
    });
    check.root_module.linkLibrary(raylib_artifact);
    check.root_module.linkLibrary(stdb_artifact);
    const check_step = b.step("check", "Check for compilation errors");
    check_step.dependOn(&check.step);
}
