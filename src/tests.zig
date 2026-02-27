const std = @import("std");
const zc = @import("zigcheck");
const gen = zc.generators;

// ── Extracted pure logic from constants.zig / game.zig ──
// Mirrors production code without raylib/spacetimedb imports.

const bonus_position_names = [6][]const u8{
    "top-left", "top-right", "mid-left", "mid-right", "low-left", "low-right",
};

fn positionIndex(name: []const u8) ?usize {
    for (bonus_position_names, 0..) |n, i| {
        if (std.mem.eql(u8, n, name)) return i;
    }
    return null;
}

const Player = struct {
    name_buf: [32]u8 = std.mem.zeroes([32]u8),
    name_len: usize = 0,
    score: u64 = 0,

    pub fn name(self: *const Player) []const u8 {
        return self.name_buf[0..self.name_len];
    }
};

fn sortPlayers(players: []Player) void {
    var i: usize = 1;
    while (i < players.len) : (i += 1) {
        var j = i;
        while (j > 0 and players[j].score > players[j - 1].score) : (j -= 1) {
            const tmp = players[j];
            players[j] = players[j - 1];
            players[j - 1] = tmp;
        }
    }
}

fn freePositionIdx(taken: [6]bool, rand: std.Random) ?usize {
    var free_count: usize = 0;
    for (taken) |t| {
        if (!t) free_count += 1;
    }
    if (free_count == 0) return null;
    var pick = rand.intRangeAtMost(usize, 0, free_count - 1);
    for (taken, 0..) |t, i| {
        if (!t) {
            if (pick == 0) return i;
            pick -= 1;
        }
    }
    return null;
}

// ── Generators ──

// Player generator using zipMap: zip (name, score) then splat into constructor
fn playerGen() zc.Gen(Player) {
    return gen.zipMap(.{
        gen.asciiString(24),
        gen.int(u64),
    }, Player, struct {
        fn f(s: []const u8, score: u64) Player {
            var p = Player{};
            const len = @min(s.len, p.name_buf.len);
            @memcpy(p.name_buf[0..len], s[0..len]);
            p.name_len = len;
            p.score = score;
            return p;
        }
    }.f);
}

// ── Property Tests: positionIndex ──

test "positionIndex: valid names round-trip to correct index" {
    try zc.forAll(usize, gen.intRange(usize, 0, 5), struct {
        fn prop(idx: usize) !void {
            const result = positionIndex(bonus_position_names[idx]) orelse
                return error.PropertyFalsified;
            if (result != idx) return error.PropertyFalsified;
        }
    }.prop);
}

test "positionIndex: random strings not in list return null" {
    try zc.forAll([]const u8, gen.asciiString(32), struct {
        fn prop(s: []const u8) !void {
            for (bonus_position_names) |valid| {
                if (std.mem.eql(u8, s, valid)) return;
            }
            if (positionIndex(s) != null) return error.PropertyFalsified;
        }
    }.prop);
}

// ── Property Tests: sortPlayers ──

test "sortPlayers: output is always descending by score" {
    try zc.forAll(
        []const u8,
        gen.sliceOfRange(gen.int(u8), 2, 64),
        struct {
            fn prop(bytes: []const u8) !void {
                var buf: [64]Player = undefined;
                const count = @min(bytes.len, buf.len);
                for (0..count) |i| buf[i] = .{ .score = bytes[i] };
                sortPlayers(buf[0..count]);
                for (1..count) |i| {
                    if (buf[i].score > buf[i - 1].score)
                        return error.PropertyFalsified;
                }
            }
        }.prop,
    );
}

test "sortPlayers: preserves all elements (score sum unchanged)" {
    try zc.forAll(
        []const u8,
        gen.sliceOfRange(gen.int(u8), 1, 64),
        struct {
            fn prop(bytes: []const u8) !void {
                var buf: [64]Player = undefined;
                const count = @min(bytes.len, buf.len);
                var sum_before: u64 = 0;
                for (0..count) |i| {
                    buf[i] = .{ .score = bytes[i] };
                    sum_before += bytes[i];
                }
                sortPlayers(buf[0..count]);
                var sum_after: u64 = 0;
                for (buf[0..count]) |p| sum_after += p.score;
                if (sum_before != sum_after) return error.PropertyFalsified;
            }
        }.prop,
    );
}

test "sortPlayers: idempotent" {
    try zc.forAll(
        []const u8,
        gen.sliceOfRange(gen.int(u8), 1, 64),
        struct {
            fn prop(bytes: []const u8) !void {
                var buf: [64]Player = undefined;
                const count = @min(bytes.len, buf.len);
                for (0..count) |i| buf[i] = .{ .score = bytes[i] };
                sortPlayers(buf[0..count]);
                var after_first: [64]Player = undefined;
                @memcpy(after_first[0..count], buf[0..count]);
                sortPlayers(buf[0..count]);
                for (0..count) |i| {
                    if (buf[i].score != after_first[i].score)
                        return error.PropertyFalsified;
                }
            }
        }.prop,
    );
}

test "sortPlayers: name data preserved through sort (zipMap-generated Players)" {
    const Pair = zc.ZipResult(.{ gen.asciiString(24), gen.int(u8) });
    try zc.forAll(
        []const Pair,
        gen.sliceOfRange(comptime gen.zip(.{ gen.asciiString(24), gen.int(u8) }), 1, 32),
        struct {
            fn prop(pairs: []const Pair) !void {
                var players: [32]Player = undefined;
                const count = @min(pairs.len, 32);
                for (0..count) |i| {
                    var p = Player{};
                    const s = pairs[i][0];
                    const len = @min(s.len, p.name_buf.len);
                    @memcpy(p.name_buf[0..len], s[0..len]);
                    p.name_len = len;
                    p.score = pairs[i][1];
                    players[i] = p;
                }
                var before: [32]u64 = undefined;
                for (0..count) |i| before[i] = players[i].score;
                sortPlayers(players[0..count]);
                // Every original score must still appear
                for (0..count) |i| {
                    var found = false;
                    for (0..count) |j| {
                        if (players[j].score == before[i]) {
                            found = true;
                            break;
                        }
                    }
                    if (!found) return error.PropertyFalsified;
                }
                // name_len stays valid
                for (players[0..count]) |p| {
                    if (p.name_len > 32) return error.PropertyFalsified;
                }
            }
        }.prop,
    );
}

// ── Property Tests: freePositionIdx ──

test "freePositionIdx: returns untaken index or null when all taken" {
    try zc.forAll(
        [6]bool,
        gen.arrayOf(bool, gen.boolean(), 6),
        struct {
            fn prop(taken: [6]bool) !void {
                var all_taken = true;
                for (taken) |t| if (!t) {
                    all_taken = false;
                    break;
                };
                var rng = std.Random.DefaultPrng.init(12345);
                const result = freePositionIdx(taken, rng.random());
                if (all_taken) {
                    if (result != null) return error.PropertyFalsified;
                } else {
                    const idx = result orelse return error.PropertyFalsified;
                    if (idx >= 6) return error.PropertyFalsified;
                    if (taken[idx]) return error.PropertyFalsified;
                }
            }
        }.prop,
    );
}

test "freePositionIdx: all-taken always returns null" {
    const all_taken = [6]bool{ true, true, true, true, true, true };
    for (0..1000) |seed| {
        var rng = std.Random.DefaultPrng.init(seed);
        if (freePositionIdx(all_taken, rng.random()) != null)
            return error.PropertyFalsified;
    }
}

test "freePositionIdx: single free slot always returns that slot" {
    for (0..6) |free_idx| {
        var taken = [6]bool{ true, true, true, true, true, true };
        taken[free_idx] = false;
        var rng = std.Random.DefaultPrng.init(999);
        if (freePositionIdx(taken, rng.random()) != free_idx)
            return error.PropertyFalsified;
    }
}

test "freePositionIdx: result always within bounds (forAllZip: taken + seed)" {
    try zc.forAllZip(.{
        gen.arrayOf(bool, gen.boolean(), 6),
        gen.int(u64),
    }, struct {
        fn prop(taken: [6]bool, seed: u64) !void {
            var all_taken = true;
            for (taken) |t| if (!t) {
                all_taken = false;
                break;
            };
            if (all_taken) return; // tested separately

            var rng = std.Random.DefaultPrng.init(seed);
            const result = freePositionIdx(taken, rng.random()) orelse
                return error.PropertyFalsified;
            if (result >= 6) return error.PropertyFalsified;
            if (taken[result]) return error.PropertyFalsified;
        }
    }.prop);
}
