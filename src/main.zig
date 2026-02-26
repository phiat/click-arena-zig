const std = @import("std");
const rl = @import("raylib");
const stdb = @import("spacetimedb");

const c = @import("constants.zig");
const game = @import("game.zig");
const draw = @import("draw.zig");

pub fn main() !void {
    var gpa = std.heap.GeneralPurposeAllocator(.{}){};
    defer _ = gpa.deinit();
    const allocator = gpa.allocator();
    game.g_allocator = allocator;
    game.initRng();

    // SpacetimeDB setup
    var dummy: u8 = 0;
    const handler = stdb.client.EventHandler{
        .ptr = @ptrCast(&dummy),
        .vtable = &game.handler_vtable,
    };

    var client = stdb.client.SpacetimeClient.init(allocator, .{
        .host = "localhost:3000",
        .database = "clickarena5",
        .subscriptions = &.{ "SELECT * FROM player", "SELECT * FROM bonus" },
    }, handler);
    defer client.deinit();
    game.g_client = &client;

    // Fetch schema
    var http_transport = stdb.http_client.StdHttpTransport{};
    var http = stdb.http_client.Client.init(allocator, .{
        .host = "localhost:3000",
        .database = "clickarena5",
    }, http_transport.transport());

    const schema = http.fetchSchema() catch |err| {
        std.debug.print("Failed to fetch schema: {}\n", .{err});
        return;
    };
    client.setSchema(schema);

    // Connect
    client.connectReal() catch |err| {
        std.debug.print("Failed to connect: {}\n", .{err});
        return;
    };
    client.setReadTimeout(1) catch {};
    _ = client.subscribeDefault() catch |err| {
        std.debug.print("Failed to subscribe: {}\n", .{err});
        return;
    };

    // Init raylib
    rl.initWindow(c.screen_width, c.screen_height, "Click Arena");
    defer rl.closeWindow();
    rl.setTargetFPS(60);

    game.resetBonusTimer();

    while (!rl.windowShouldClose()) {
        const dt = rl.getFrameTime();

        // Process SpacetimeDB messages
        _ = client.frameTick() catch {};

        // Refresh cache from SpacetimeDB tables
        if (game.connected) game.refreshCache();

        rl.beginDrawing();
        defer rl.endDrawing();
        rl.clearBackground(c.bg_color);

        switch (game.screen) {
            .connecting => draw.drawConnecting(),
            .join => draw.drawJoinScreen(),
            .play => draw.drawPlayScreen(dt),
        }
    }

    // Clean up: leave game if still in play
    if (game.screen == .play) game.leaveGame();
}
