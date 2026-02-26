const std = @import("std");
const rl = @import("raylib");

// ── Layout ──

pub const screen_width = 800;
pub const screen_height = 600;
pub const center_x = screen_width / 2;

// ── Colors (dark theme) ──

pub const bg_color = rl.Color.init(24, 24, 32, 255);
pub const accent_green = rl.Color.init(107, 158, 122, 255);
pub const accent_pink = rl.Color.init(218, 98, 125, 255);
pub const text_dim = rl.Color.init(140, 140, 155, 255);
pub const text_light = rl.Color.init(210, 210, 220, 255);
pub const panel_color = rl.Color.init(32, 32, 44, 255);
pub const input_bg = rl.Color.init(40, 40, 56, 255);
pub const input_border = rl.Color.init(70, 70, 90, 255);
pub const input_active = accent_green;

// ── Click button ──

pub const click_btn_radius = 64;
pub const click_btn_y = 280;

// ── Bonus ──

pub const BonusPos = struct { x: i32, y: i32 };
pub const bonus_positions = [6]BonusPos{
    .{ .x = -90, .y = -70 }, // top-left
    .{ .x = 90, .y = -70 }, // top-right
    .{ .x = -110, .y = 0 }, // mid-left
    .{ .x = 110, .y = 0 }, // mid-right
    .{ .x = -90, .y = 70 }, // low-left
    .{ .x = 90, .y = 70 }, // low-right
};
pub const bonus_position_names = [6][]const u8{
    "top-left", "top-right", "mid-left", "mid-right", "low-left", "low-right",
};
pub const bonus_btn_radius = 26;
pub const bonus_points_value = 10;

// ── Types ──

pub const Screen = enum { connecting, join, play };

pub const Player = struct {
    name_buf: [32]u8 = std.mem.zeroes([32]u8),
    name_len: usize = 0,
    score: u64 = 0,

    pub fn name(self: *const Player) []const u8 {
        return self.name_buf[0..self.name_len];
    }
};

pub const Bonus = struct {
    id: u64 = 0,
    position_idx: usize = 0, // index into bonus_positions/bonus_position_names
    points: u64 = 0,
};

pub const PoppingBonus = struct {
    position_idx: usize,
    timer: f32, // counts down from 0.8
    points: u64,
};
