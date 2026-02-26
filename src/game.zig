const std = @import("std");
const stdb = @import("spacetimedb");
const c = @import("constants.zig");

// ── Global State ──

pub var screen: c.Screen = .connecting;
pub var connected: bool = false;

// Name input
pub var name_buf: [32]u8 = std.mem.zeroes([32]u8);
pub var name_len: usize = 0;
pub var input_active_flag: bool = true;

// Play state
pub var session_id_buf: [32:0]u8 = undefined;
pub var player_name_buf: [32]u8 = std.mem.zeroes([32]u8);
pub var player_name_len: usize = 0;
pub var click_count: u32 = 0;
pub var bonus_spawn_timer: f32 = 0;
pub var bonus_spawn_interval: f32 = 0;
pub var popping: [8]c.PoppingBonus = undefined;
pub var popping_count: usize = 0;

// Cached data (refreshed each frame from SpacetimeDB)
pub var cached_players: [64]c.Player = undefined;
pub var cached_player_count: usize = 0;
pub var cached_bonuses: [6]c.Bonus = undefined;
pub var cached_bonus_count: usize = 0;

pub var g_allocator: std.mem.Allocator = undefined;
pub var g_client: *stdb.client.SpacetimeClient = undefined;

// Persistent RNG (seeded once at init)
pub var rng: std.Random.DefaultPrng = undefined;

pub fn initRng() void {
    var seed_bytes: [8]u8 = undefined;
    std.crypto.random.bytes(&seed_bytes);
    rng = std.Random.DefaultPrng.init(@bitCast(seed_bytes));
}

// ── SpacetimeDB Callbacks ──

pub const handler_vtable = stdb.client.EventHandler.VTable{
    .onConnect = onConnect,
    .onError = onError,
    .onSubscribeApplied = onSubscribeApplied,
};

fn onConnect(_: *anyopaque, _: stdb.types.Identity, _: stdb.types.ConnectionId, _: []const u8) void {
    connected = true;
    screen = .join;
    std.debug.print("Connected to SpacetimeDB!\n", .{});
}

fn onError(_: *anyopaque, message: []const u8) void {
    std.debug.print("SpacetimeDB error: {s}\n", .{message});
}

fn onSubscribeApplied(_: *anyopaque, table_name: []const u8, row_count: usize) void {
    std.debug.print("Subscribed to {s}: {d} rows\n", .{ table_name, row_count });
}

// ── Helpers ──

pub fn generateSessionId() void {
    var random_bytes: [16]u8 = undefined;
    std.crypto.random.bytes(&random_bytes);
    const hex = std.fmt.bytesToHex(random_bytes, .lower);
    @memcpy(session_id_buf[0..32], &hex);
    session_id_buf[32] = 0;
}

pub fn resetBonusTimer() void {
    bonus_spawn_interval = 30.0 + @as(f32, @floatFromInt(rng.random().intRangeAtMost(u32, 0, 60)));
    bonus_spawn_timer = 0;
}

pub fn positionIndex(name: []const u8) ?usize {
    for (c.bonus_position_names, 0..) |n, i| {
        if (std.mem.eql(u8, n, name)) return i;
    }
    return null;
}

fn freePositionIdx() ?usize {
    var taken = [_]bool{false} ** 6;
    for (cached_bonuses[0..cached_bonus_count]) |b| {
        taken[b.position_idx] = true;
    }
    var free_count: usize = 0;
    for (taken) |t| {
        if (!t) free_count += 1;
    }
    if (free_count == 0) return null;
    var pick = rng.random().intRangeAtMost(usize, 0, free_count - 1);
    for (taken, 0..) |t, i| {
        if (!t) {
            if (pick == 0) return i;
            pick -= 1;
        }
    }
    return null;
}

pub fn callSpawnBonus() void {
    const idx = freePositionIdx() orelse return;
    const pos_name = c.bonus_position_names[idx];

    _ = g_client.callReducer("spawn_bonus", &.{
        .{ .name = "position", .value = .{ .string = pos_name } },
        .{ .name = "points", .value = .{ .u64 = c.bonus_points_value } },
    }) catch |err| {
        std.debug.print("spawn_bonus error: {}\n", .{err});
        return;
    };
}

pub fn callClaimBonus(bonus_id: u64) void {
    _ = g_client.callReducer("claim_bonus", &.{
        .{ .name = "session_id", .value = .{ .string = &session_id_buf } },
        .{ .name = "bonus_id", .value = .{ .u64 = bonus_id } },
    }) catch |err| {
        std.debug.print("claim_bonus error: {}\n", .{err});
        return;
    };
}

pub fn refreshCache() void {
    // Players — getAll allocates a slice we must free
    const rows = g_client.getAll("player") catch &.{};
    defer if (rows.len > 0) g_allocator.free(rows);

    cached_player_count = 0;
    for (rows) |row| {
        if (cached_player_count >= cached_players.len) break;
        const name_val = row.get("name") orelse continue;
        const score_val = row.get("score") orelse continue;

        // Copy name into owned buffer
        const name_slice = switch (name_val) {
            .string => |s| s,
            else => "?",
        };
        var player: c.Player = .{};
        const len = @min(name_slice.len, player.name_buf.len);
        @memcpy(player.name_buf[0..len], name_slice[0..len]);
        player.name_len = len;
        player.score = switch (score_val) {
            .u64 => |v| v,
            else => 0,
        };
        cached_players[cached_player_count] = player;
        cached_player_count += 1;
    }
    sortPlayers();

    // Bonuses — detect vanished ones for animation
    const bonus_rows = g_client.getAll("bonus") catch &.{};
    defer if (bonus_rows.len > 0) g_allocator.free(bonus_rows);

    var new_bonuses: [6]c.Bonus = undefined;
    var new_count: usize = 0;
    for (bonus_rows) |row| {
        if (new_count >= 6) break;
        const id_val = row.get("id") orelse continue;
        const pos_val = row.get("position") orelse continue;
        const pts_val = row.get("points") orelse continue;

        // Resolve position string to index (owned, no borrowed slice)
        const pos_str = switch (pos_val) {
            .string => |s| s,
            else => "top-left",
        };
        new_bonuses[new_count] = .{
            .id = switch (id_val) {
                .u64 => |v| v,
                else => 0,
            },
            .position_idx = positionIndex(pos_str) orelse 0,
            .points = switch (pts_val) {
                .u64 => |v| v,
                else => 10,
            },
        };
        new_count += 1;
    }

    // Vanished bonuses → start genie animation
    for (cached_bonuses[0..cached_bonus_count]) |old_b| {
        var found = false;
        for (new_bonuses[0..new_count]) |new_b| {
            if (old_b.id == new_b.id) {
                found = true;
                break;
            }
        }
        if (!found) {
            if (popping_count < popping.len) {
                popping[popping_count] = .{
                    .position_idx = old_b.position_idx,
                    .timer = 0.8,
                    .points = old_b.points,
                };
                popping_count += 1;
            }
        }
    }

    @memcpy(cached_bonuses[0..new_count], new_bonuses[0..new_count]);
    cached_bonus_count = new_count;
}

fn sortPlayers() void {
    var i: usize = 1;
    while (i < cached_player_count) : (i += 1) {
        var j = i;
        while (j > 0 and cached_players[j].score > cached_players[j - 1].score) : (j -= 1) {
            const tmp = cached_players[j];
            cached_players[j] = cached_players[j - 1];
            cached_players[j - 1] = tmp;
        }
    }
}

pub fn joinGame() void {
    generateSessionId();
    @memcpy(player_name_buf[0..name_len], name_buf[0..name_len]);
    player_name_len = name_len;

    _ = g_client.callReducer("join_game", &.{
        .{ .name = "session_id", .value = .{ .string = session_id_buf[0..32] } },
        .{ .name = "name", .value = .{ .string = name_buf[0..name_len] } },
    }) catch |err| {
        std.debug.print("join_game error: {}\n", .{err});
        return;
    };

    click_count = 0;
    resetBonusTimer();
    screen = .play;
}

pub fn handleClick() void {
    _ = g_client.callReducer("click", &.{
        .{ .name = "session_id", .value = .{ .string = &session_id_buf } },
    }) catch |err| {
        std.debug.print("click error: {}\n", .{err});
        return;
    };

    click_count +%= 1;

    // 10% chance every 20 clicks to spawn a bonus
    if (click_count % 20 == 0 and cached_bonus_count < 6) {
        if (rng.random().float(f32) < 0.1) {
            callSpawnBonus();
        }
    }
}

pub fn leaveGame() void {
    _ = g_client.callReducer("leave_game", &.{
        .{ .name = "session_id", .value = .{ .string = &session_id_buf } },
    }) catch {};
    click_count = 0;
    screen = .join;
}
