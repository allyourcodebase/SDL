const std = @import("std");
const sdl = @import("sdl3");

const Io = std.Io;

pub fn main() u8 {
    return @intCast(sdl.SDL_EnterAppMainCallbacks(0, null, init, appIterate, appEvent, appQuit));
}

var window: ?*sdl.SDL_Window = null;
var renderer: ?*sdl.SDL_Renderer = null;

export fn init(appstate: ?*?*anyopaque, argc: c_int, argv: [*c][*c]u8) sdl.SDL_AppResult {
    _ = appstate;
    _ = argc;
    _ = argv;

    std.log.info("SDL_MAIN_USE_CALLBACKS = true", .{});
    comptime std.debug.assert(@hasDecl(sdl, "SDL_MAIN_USE_CALLBACKS"));
    comptime std.debug.assert(@hasDecl(sdl, "SDL_MAIN_HANDLED"));

    sdl.SDL_SetLogPriorities(sdl.SDL_LOG_PRIORITY_TRACE);
    sdl.SDL_SetLogOutputFunction(&FormatSdlLog.callback, null);

    // Initialize SDL
    if (!sdl.SDL_Init(sdl.SDL_INIT_VIDEO)) {
        std.debug.panic("{s}", .{sdl.SDL_GetError()});
    }

    // Create a window and renderer
    if (!sdl.SDL_CreateWindowAndRenderer(
        "example",
        960,
        540,
        sdl.SDL_WINDOW_RESIZABLE | sdl.SDL_WINDOW_HIGH_PIXEL_DENSITY,
        &window,
        &renderer,
    )) {
        std.debug.panic("{s}", .{sdl.SDL_GetError()});
    }
    if (!sdl.SDL_SetRenderVSync(renderer, 1)) {
        std.debug.panic("{s}", .{sdl.SDL_GetError()});
    }

    return sdl.SDL_APP_CONTINUE;
}

export fn appEvent(appstate: ?*anyopaque, event: ?*sdl.SDL_Event) sdl.SDL_AppResult {
    _ = appstate;

    if (event.?.type == sdl.SDL_EVENT_QUIT) {
        return sdl.SDL_APP_SUCCESS;
    }
    return sdl.SDL_APP_CONTINUE;
}

export fn appIterate(appstate: ?*anyopaque) sdl.SDL_AppResult {
    _ = appstate;

    // Update the background color
    const now = @as(f64, @floatFromInt(sdl.SDL_GetTicks())) / 1000.0;
    const r: f32 = @floatCast(0.5 + 0.5 * @sin(now));
    const g: f32 = @floatCast(0.5 + 0.5 * @sin(now + std.math.pi * 2 / 3.0));
    const b: f32 = @floatCast(0.5 + 0.5 * @sin(now + std.math.pi * 4 / 3.0));

    if (!sdl.SDL_SetRenderDrawColorFloat(renderer, r, g, b, sdl.SDL_ALPHA_OPAQUE_FLOAT)) {
        std.debug.panic("{s}", .{sdl.SDL_GetError()});
    }
    if (!sdl.SDL_RenderClear(renderer)) {
        std.debug.panic("{s}", .{sdl.SDL_GetError()});
    }
    if (!sdl.SDL_RenderPresent(renderer)) {
        std.debug.panic("{s}", .{sdl.SDL_GetError()});
    }

    return sdl.SDL_APP_CONTINUE;
}

export fn appQuit(appstate: ?*anyopaque, result: sdl.SDL_AppResult) void {
    _ = appstate;
    _ = result;
}

const FormatSdlLog = struct {
    category: c_int,
    message: [*:0]const u8,

    pub fn format(self: @This(), writer: *Io.Writer) Io.Writer.Error!void {
        switch (self.category) {
            sdl.SDL_LOG_CATEGORY_APPLICATION => try writer.writeAll("application: "),
            sdl.SDL_LOG_CATEGORY_ERROR => try writer.writeAll("error: "),
            sdl.SDL_LOG_CATEGORY_ASSERT => try writer.writeAll("assert: "),
            sdl.SDL_LOG_CATEGORY_SYSTEM => try writer.writeAll("system: "),
            sdl.SDL_LOG_CATEGORY_AUDIO => try writer.writeAll("audio: "),
            sdl.SDL_LOG_CATEGORY_VIDEO => try writer.writeAll("video: "),
            sdl.SDL_LOG_CATEGORY_RENDER => try writer.writeAll("render: "),
            sdl.SDL_LOG_CATEGORY_INPUT => try writer.writeAll("input: "),
            sdl.SDL_LOG_CATEGORY_TEST => try writer.writeAll("test: "),
            sdl.SDL_LOG_CATEGORY_GPU => try writer.writeAll("gpu: "),
            sdl.SDL_LOG_CATEGORY_RESERVED2 => try writer.writeAll("reserved2: "),
            sdl.SDL_LOG_CATEGORY_RESERVED3 => try writer.writeAll("reserved3: "),
            sdl.SDL_LOG_CATEGORY_RESERVED4 => try writer.writeAll("reserved4: "),
            sdl.SDL_LOG_CATEGORY_RESERVED5 => try writer.writeAll("reserved5: "),
            sdl.SDL_LOG_CATEGORY_RESERVED6 => try writer.writeAll("reserved6: "),
            sdl.SDL_LOG_CATEGORY_RESERVED7 => try writer.writeAll("reserved7: "),
            sdl.SDL_LOG_CATEGORY_RESERVED8 => try writer.writeAll("reserved8: "),
            sdl.SDL_LOG_CATEGORY_RESERVED9 => try writer.writeAll("reserved9: "),
            sdl.SDL_LOG_CATEGORY_RESERVED10 => try writer.writeAll("reserved10: "),
            else => try writer.print("custom[{}]: ", .{self.category}),
        }

        try writer.print("{s}", .{self.message});
    }

    fn callback(
        userdata: ?*anyopaque,
        category: c_int,
        priority: sdl.SDL_LogPriority,
        message: [*c]const u8,
    ) callconv(.c) void {
        _ = userdata;
        const log = std.log.scoped(.sdl);

        const level: std.log.Level = switch (priority) {
            sdl.SDL_LOG_PRIORITY_INVALID => .err,
            sdl.SDL_LOG_PRIORITY_TRACE => .debug,
            sdl.SDL_LOG_PRIORITY_VERBOSE => .debug,
            sdl.SDL_LOG_PRIORITY_DEBUG => .debug,
            sdl.SDL_LOG_PRIORITY_INFO => .info,
            sdl.SDL_LOG_PRIORITY_WARN => .warn,
            sdl.SDL_LOG_PRIORITY_ERROR => .err,
            sdl.SDL_LOG_PRIORITY_CRITICAL => .err,
            else => b: {
                log.err("unknown priority {}", .{priority});
                break :b .err;
            },
        };

        const msg: FormatSdlLog = .{
            .message = message,
            .category = category,
        };
        switch (level) {
            .err => log.err("{f}", .{msg}),
            .warn => log.warn("{f}", .{msg}),
            .info => log.info("{f}", .{msg}),
            .debug => log.debug("{f}", .{msg}),
        }
    }
};
