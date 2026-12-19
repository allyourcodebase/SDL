const std = @import("std");
const linux = @import("src/linux.zig");
const windows = @import("src/windows.zig");
const macos = @import("src/macos.zig");
const ios = @import("src/ios.zig");
const android = @import("src/android.zig");
const emscripten = @import("src/emscripten.zig");
const build_zon = @import("build.zig.zon");
const Translator = @import("translate_c").Translator;

const assert = std.debug.assert;

pub const sources = @import("src/sdl.zon");

pub const flags = &.{
    "-fno-strict-aliasing",
    "-fvisibility=hidden",
    "-DUSING_GENERATED_CONFIG_H",
    "-fno-exceptions",
    "-fno-rtti",
};

pub const SystemPaths = struct {
    include: ?std.Build.LazyPath,
    framework: ?std.Build.LazyPath,
    library: ?std.Build.LazyPath,

    pub fn printMissingSystemPathOption(path: ?std.Build.LazyPath, comptime flag: []const u8, comptime platform: []const u8) std.Build.LazyPath {
        return path orelse {
            std.log.err("'-D" ++ flag ++ "' is required when building SDL for " ++ platform, .{});
            std.process.exit(1);
        };
    }
};

pub fn build(b: *std.Build) !void {
    // Get the upstream source and build options
    const upstream = b.dependency("sdl", .{});
    const target = b.standardTargetOptions(.{});
    // https://github.com/allyourcodebase/SDL/issues/42
    const optimize = b.standardOptimizeOption(.{});

    const default_target_config = b.option(
        bool,
        "default_target_config",
        \\provides a default `SDL_build_config.h` and dependencies for the current target, defaults
        \\to true
        ,
    ) orelse true;

    const linkage = b.option(
        std.builtin.LinkMode,
        "linkage",
        \\whether to build a static or dynamic library, defaults to static
        ,
    ) orelse .static;

    const system_paths: SystemPaths = .{
        .include = b.option(
            std.Build.LazyPath,
            "include_path",
            "SDK include dir, e.g. $(xcrun --sdk iphoneos --show-sdk-path)/usr/include or <ndk sysroot>/usr/include",
        ),
        .framework = b.option(
            std.Build.LazyPath,
            "framework_path",
            "SDK framework dir, e.g. $(xcrun --sdk iphoneos --show-sdk-path)/System/Library/Frameworks",
        ),
        .library = b.option(
            std.Build.LazyPath,
            "library_path",
            "SDK library dir, e.g. $(xcrun --sdk iphoneos --show-sdk-path)/usr/lib",
        ),
    };

    const sdl_main_use_callbacks = b.option(
        bool,
        "SDL_MAIN_USE_CALLBACKS",
        "Use SDL's callack interface. Defaults to false.",
    ) orelse false;
    const sdl_main_handled = b.option(
        bool,
        "SDL_MAIN_HANDLED",
        "Use Zig's main function. Defaults to true.",
    ) orelse true;

    // Get the SO version. This is the same as the SDL version, but the major version is elided
    // since it's baked into the name. This mirrors the official build process.
    var sdl_so_version = comptime std.SemanticVersion.parse(build_zon.dependencies.sdl.version) catch unreachable;
    assert(sdl_so_version.major == 3);
    sdl_so_version.major = 0;

    const sdl_vendor_info = std.fmt.comptimePrint("\"{s} {s}\"", .{ "https://github.com/allyourcodebase/SDL", build_zon.version });

    // Create the library
    const lib = b.addLibrary(.{
        .name = "SDL3",
        .root_module = b.createModule(.{
            .target = target,
            .optimize = optimize,
            .link_libc = true,
        }),
        .linkage = linkage,
        .version = sdl_so_version,
    });
    switch (linkage) {
        .dynamic => {
            lib.root_module.addCMacro("DLL_EXPORT", "1");
            lib.setVersionScript(upstream.path("src/dynapi/SDL_dynapi.sym"));
        },
        .static => lib.root_module.addCMacro("SDL_STATIC_LIB", "1"),
    }
    lib.root_module.addCMacro("SDL_VENDOR_INFO", sdl_vendor_info);
    if (sdl_main_use_callbacks) lib.root_module.addCMacro("SDL_MAIN_USE_CALLBACKS", "1");
    if (sdl_main_handled) lib.root_module.addCMacro("SDL_MAIN_HANDLED", "1");
    lib.installHeadersDirectory(upstream.path("include/SDL3"), "SDL3", .{});
    b.installArtifact(lib);

    // Set the include path
    lib.root_module.addIncludePath(upstream.path("include"));
    lib.root_module.addIncludePath(upstream.path("src"));
    lib.root_module.addIncludePath(upstream.path("src/video/khronos"));

    // Compile the generic sources
    lib.root_module.addCSourceFiles(.{
        .files = &sources.generic,
        .root = upstream.path("src"),
        .flags = flags,
    });

    if (default_target_config) {
        const build_config_h = b.addConfigHeader(.{
            .style = .{ .cmake = upstream.path("include/build_config/SDL_build_config.h.cmake") },
            .include_path = "SDL_build_config.h",
        }, .{
            // Generic audio drivers
            .SDL_AUDIO_DRIVER_DUMMY = true,
            .SDL_AUDIO_DRIVER_DISK = true,

            // Generic video drivers
            .SDL_VIDEO_DRIVER_DUMMY = true,
            .SDL_VIDEO_DRIVER_OFFSCREEN = true,

            // Set the assert level, this logic mirrors the default SDL options with release
            // safe added.
            // https://wiki.libsdl.org/SDL3/SDL_ASSERT_LEVEL
            .SDL_DEFAULT_ASSERT_LEVEL_CONFIGURED = true,
            .SDL_DEFAULT_ASSERT_LEVEL = @as(u2, switch (optimize) {
                .Debug, .ReleaseSafe => 2,
                .ReleaseSmall, .ReleaseFast => 1,
            }),
        });
        lib.root_module.addConfigHeader(build_config_h);

        // Configure the build for the target platform
        switch (target.result.os.tag) {
            .linux => if (target.result.abi.isAndroid())
                android.build(b, target, optimize, lib, build_config_h, system_paths)
            else
                linux.build(b, target, optimize, lib, build_config_h, system_paths),
            .windows => windows.build(b, target, optimize, lib, build_config_h, system_paths),
            .macos => macos.build(b, target, optimize, lib, build_config_h, system_paths),
            .ios => ios.build(b, target, optimize, lib, build_config_h, system_paths),
            .emscripten => emscripten.build(b, target, optimize, lib, build_config_h, system_paths),
            else => @panic("target has no default config"),
        }
    }

    // Add the Wayland scanner step
    linux.addWaylandScannerStep(b);

    // Translate the SDL headers and export them as a Zig module.
    //
    // A typical build system port should let the user do this for themselves. This allows the user
    // to customize the translation options, and potentially translate multiple packages at once.
    //
    // We provide a translation here for convenience since the setup is a little more involved than
    // just passing the headers to translate C, and SDL is typically a shallow dependency. You are
    // free to ignore this module and translate it yourself if you'd like more control.
    const translate_c = b.dependency("translate_c", .{});
    const translator: Translator = .init(b, translate_c, .{
        .c_source_file = b.path("src/sdl.h"),
        .target = target,
        .optimize = optimize,
    });
    translator.defineCMacro("USING_GENERATED_CONFIG_H", "1");
    translator.defineCMacro("SDL_VENDOR_INFO", sdl_vendor_info);
    if (sdl_main_use_callbacks) {
        translator.defineCMacro("SDL_MAIN_USE_CALLBACKS", "1");
    } else {
        translator.defineCMacro("SDL_MAIN_NOIMPL", "1");
    }
    if (sdl_main_handled) translator.defineCMacro("SDL_MAIN_HANDLED", "1");
    translator.addIncludePath(upstream.path("include"));
    translator.addIncludePath(upstream.path("src/video/khronos"));
    if (system_paths.include) |p| translator.addSystemIncludePath(p);
    if (system_paths.framework) |p| translator.addSystemFrameworkPath(p);
    const module = translator.addModule(b, "sdl3");
    if (system_paths.include) |p| module.addSystemIncludePath(p);
    if (system_paths.framework) |p| module.addSystemFrameworkPath(p);
    if (system_paths.library) |p| module.addLibraryPath(p);
    module.linkLibrary(lib);

    const build_example_step = b.step("example", "Build the example app");
    const run_step = b.step("run-example", "Run the example app");
    if (target.result.os.tag == .emscripten) {
        // Check that we're configured correctly for the emscripten example
        if (!sdl_main_use_callbacks) {
            std.process.fatal("emscripten example requires -DSDL_MAIN_USE_CALLBACKS", .{});
        }
        if (!sdl_main_handled) {
            std.process.fatal("emscripten example requires -DSDL_MAIN_HANDLED", .{});
        }

        // Zig can't link Emscripten executables, so build the example as a static library and
        // link it with `emcc`, which also generates the JavaScript and HTML needed to run it.
        const example = b.addLibrary(.{
            .name = "example",
            .root_module = b.createModule(.{
                .root_source_file = b.path("src/example_main_callbacks.zig"),
                .target = target,
                .optimize = optimize,
                .link_libc = true,
            }),
        });
        example.root_module.addImport("sdl3", module);

        const emcc = b.addSystemCommand(&.{ "emcc", "-sALLOW_MEMORY_GROWTH" });
        switch (target.result.cpu.arch) {
            .wasm32 => emcc.addArg("--target=wasm32"),
            .wasm64 => emcc.addArg("--target=wasm64"),
            else => std.process.fatal(
                "unsupported emscripten arch: {t}",
                .{target.result.cpu.arch},
            ),
        }
        emcc.addArtifactArg(example);
        emcc.addArtifactArg(lib);
        const html = emcc.addPrefixedOutputFileArg("-o", "example.html");

        const install_example = b.addInstallDirectory(.{
            .source_dir = html.dirname(),
            .install_dir = .prefix,
            .install_subdir = "web",
        });
        build_example_step.dependOn(&install_example.step);

        const run_example = b.addSystemCommand(&.{"emrun"});
        run_example.addFileArg(html);
        run_step.dependOn(&run_example.step);
    } else {
        const example = b.addExecutable(.{
            .name = "example",
            .root_module = b.createModule(.{
                .root_source_file = if (sdl_main_use_callbacks)
                    b.path("src/example_main_callbacks.zig")
                else
                    b.path("src/example.zig"),
                .target = target,
                .optimize = optimize,
            }),
        });
        example.root_module.addImport("sdl3", module);
        build_example_step.dependOn(&example.step);

        const run_example = b.addRunArtifact(example);
        run_step.dependOn(&run_example.step);
    }
}
