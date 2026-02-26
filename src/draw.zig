const std = @import("std");
const rl = @import("raylib");
const c = @import("constants.zig");
const game = @import("game.zig");

// ── Utilities ──

pub fn drawTextCentered(text: [:0]const u8, y: i32, size: i32, color: rl.Color) void {
    const w = rl.measureText(text, size);
    rl.drawText(text, c.center_x - @divTrunc(w, 2), y, size, color);
}

// Ring of format buffers to avoid aliasing within a single frame
const FmtBufCount = 8;
const FmtBufEntry = struct {
    buf: [256:0]u8 = std.mem.zeroes([256:0]u8),
};
var fmt_bufs: [FmtBufCount]FmtBufEntry = [_]FmtBufEntry{.{}} ** FmtBufCount;
var fmt_buf_idx: usize = 0;

pub fn fmtBuf(comptime fmt: []const u8, args: anytype) [:0]const u8 {
    const idx = fmt_buf_idx;
    fmt_buf_idx = (fmt_buf_idx + 1) % FmtBufCount;
    @memset(&fmt_bufs[idx].buf, 0);
    _ = std.fmt.bufPrint(&fmt_bufs[idx].buf, fmt, args) catch {};
    return &fmt_bufs[idx].buf;
}

// ── Screens ──

pub fn drawConnecting() void {
    drawTextCentered("Click Arena", 200, 50, rl.Color.white);
    drawTextCentered("SpacetimeDB + Zig + raylib", 260, 20, c.text_dim);
    drawTextCentered("Connecting...", 320, 24, rl.Color.yellow);
}

pub fn drawJoinScreen() void {
    drawTextCentered("Click Arena", 120, 50, rl.Color.white);
    drawTextCentered("SpacetimeDB + Zig + raylib", 178, 20, c.text_dim);

    // Name input box
    const input_w = 300;
    const input_h = 44;
    const input_x = c.center_x - input_w / 2;
    const input_y = 260;

    // Handle text input
    var char = rl.getCharPressed();
    while (char != 0) {
        if (char >= 32 and char < 127 and game.name_len < 24) {
            game.name_buf[game.name_len] = @intCast(char);
            game.name_len += 1;
        }
        char = rl.getCharPressed();
    }
    if (rl.isKeyPressed(.backspace) and game.name_len > 0) {
        game.name_len -= 1;
        game.name_buf[game.name_len] = 0;
    }

    // Draw input
    const border = if (game.input_active_flag) c.input_active else c.input_border;
    rl.drawRectangle(input_x - 2, input_y - 2, input_w + 4, input_h + 4, border);
    rl.drawRectangle(input_x, input_y, input_w, input_h, c.input_bg);

    if (game.name_len > 0) {
        var display: [33:0]u8 = std.mem.zeroes([33:0]u8);
        @memcpy(display[0..game.name_len], game.name_buf[0..game.name_len]);
        rl.drawText(&display, input_x + 12, input_y + 12, 20, c.text_light);
    } else {
        rl.drawText("Your name", input_x + 12, input_y + 12, 20, c.text_dim);
    }

    // Blinking cursor
    const blink = @rem(@as(i32, @intFromFloat(rl.getTime() * 2)), 2) == 0;
    if (blink) {
        const cursor_x = input_x + 12 + @as(i32, @intCast(game.name_len)) * 10;
        rl.drawRectangle(cursor_x, input_y + 10, 2, 24, c.text_light);
    }

    // Join button
    const btn_w = 120;
    const btn_h = 44;
    const btn_x = c.center_x - btn_w / 2;
    const btn_y = input_y + input_h + 20;
    const btn_rect = rl.Rectangle{
        .x = @floatFromInt(btn_x),
        .y = @floatFromInt(btn_y),
        .width = @floatFromInt(btn_w),
        .height = @floatFromInt(btn_h),
    };
    const mouse = rl.getMousePosition();
    const hovering = rl.checkCollisionPointRec(mouse, btn_rect);
    const btn_color = if (hovering) c.accent_green else rl.Color.init(80, 130, 95, 255);

    rl.drawRectangleRounded(btn_rect, 0.3, 8, btn_color);
    const tw = rl.measureText("Enter", 22);
    rl.drawText("Enter", btn_x + @divTrunc(btn_w - tw, 2), btn_y + 11, 22, rl.Color.white);

    // Submit on Enter or button click
    if ((rl.isKeyPressed(.enter) or (hovering and rl.isMouseButtonPressed(.left))) and game.name_len > 0) {
        game.joinGame();
    }
}

pub fn drawPlayScreen(dt: f32) void {
    // Title
    drawTextCentered("Click Arena", 20, 30, rl.Color.white);

    // Playing as
    var name_display: [48:0]u8 = std.mem.zeroes([48:0]u8);
    _ = std.fmt.bufPrint(&name_display, "Playing as {s}", .{game.player_name_buf[0..game.player_name_len]}) catch {};
    drawTextCentered(&name_display, 58, 18, c.text_dim);

    // ── Click button ──
    const mouse = rl.getMousePosition();
    const btn_center_x: f32 = @floatFromInt(c.center_x);
    const btn_center_y: f32 = @floatFromInt(c.click_btn_y);
    const dx = mouse.x - btn_center_x;
    const dy = mouse.y - btn_center_y;
    const in_circle = (dx * dx + dy * dy) <= (c.click_btn_radius * c.click_btn_radius);

    const outer_color = if (in_circle) rl.Color.init(130, 180, 145, 255) else c.accent_green;
    rl.drawCircle(c.center_x, c.click_btn_y, c.click_btn_radius + 3, rl.Color.init(80, 130, 95, 180));
    rl.drawCircle(c.center_x, c.click_btn_y, c.click_btn_radius, outer_color);
    drawTextCentered("Click", c.click_btn_y - 12, 28, rl.Color.white);

    if (in_circle and rl.isMouseButtonPressed(.left)) {
        game.handleClick();
    }

    // ── Bonus buttons ──
    for (game.cached_bonuses[0..game.cached_bonus_count]) |bonus| {
        const pos = c.bonus_positions[bonus.position_idx];
        const bx = c.center_x + pos.x;
        const by = c.click_btn_y + pos.y;

        const bdx = mouse.x - @as(f32, @floatFromInt(bx));
        const bdy = mouse.y - @as(f32, @floatFromInt(by));
        const in_bonus = (bdx * bdx + bdy * bdy) <= (c.bonus_btn_radius * c.bonus_btn_radius);

        const color = if (in_bonus) rl.Color.init(230, 120, 150, 255) else c.accent_pink;
        rl.drawCircle(bx, by, c.bonus_btn_radius + 2, rl.Color.init(143, 191, 154, 180));
        rl.drawCircle(bx, by, c.bonus_btn_radius, color);

        const label = fmtBuf("+{d}", .{bonus.points});
        const lw = rl.measureText(label, 16);
        rl.drawText(label, bx - @divTrunc(lw, 2), by - 8, 16, rl.Color.white);

        if (in_bonus and rl.isMouseButtonPressed(.left)) {
            game.callClaimBonus(bonus.id);
        }
    }

    // ── Popping animations ──
    drawPoppingAnimations(dt, btn_center_y);

    // ── Bonus spawn timer ──
    game.bonus_spawn_timer += dt;
    if (game.bonus_spawn_timer >= game.bonus_spawn_interval and game.cached_bonus_count < 6) {
        if (game.rng.random().float(f32) < 0.5) {
            game.callSpawnBonus();
        }
        game.resetBonusTimer();
    }

    // ── Leave button ──
    const leave_y = 420;
    const leave_w = rl.measureText("Leave game", 16);
    const leave_x = c.center_x - @divTrunc(leave_w, 2);
    const leave_rect = rl.Rectangle{
        .x = @as(f32, @floatFromInt(leave_x - 8)),
        .y = @as(f32, @floatFromInt(leave_y - 4)),
        .width = @as(f32, @floatFromInt(leave_w + 16)),
        .height = 28,
    };
    const leave_hover = rl.checkCollisionPointRec(mouse, leave_rect);
    const leave_color = if (leave_hover) c.accent_pink else c.text_dim;
    rl.drawText("Leave game", leave_x, leave_y, 16, leave_color);

    if (leave_hover and rl.isMouseButtonPressed(.left)) {
        game.leaveGame();
    }

    // ── Divider ──
    rl.drawLine(c.center_x - 150, 455, c.center_x + 150, 455, rl.Color.init(50, 50, 65, 255));

    // ── Leaderboard ──
    drawLeaderboard();

    // ── Footer ──
    const footer = fmtBuf("{d} player(s)", .{game.cached_player_count});
    drawTextCentered(footer, c.screen_height - 25, 14, c.text_dim);
}

fn drawPoppingAnimations(dt: f32, btn_center_y: f32) void {
    var i: usize = 0;
    while (i < game.popping_count) {
        game.popping[i].timer -= dt;
        if (game.popping[i].timer <= 0) {
            game.popping[i] = game.popping[game.popping_count - 1];
            game.popping_count -= 1;
            continue;
        }

        const p = game.popping[i];
        const pos = c.bonus_positions[p.position_idx];
        const bx = c.center_x + pos.x;
        const by = c.click_btn_y + pos.y;
        const t = 1.0 - (p.timer / 0.8);

        if (t < 0.375) {
            // Phase 1: fizzle/jiggle
            const jitter: f32 = @as(f32, @floatFromInt(3 - @as(i32, @intCast(@as(u32, @intFromFloat(t * 40)) % 7))));
            const scale = 1.0 - t * 0.3;
            const r: f32 = c.bonus_btn_radius * scale;
            rl.drawCircle(@as(i32, @intFromFloat(@as(f32, @floatFromInt(bx)) + jitter)), @as(i32, @intFromFloat(@as(f32, @floatFromInt(by)) + jitter)), r, rl.Color.init(218, 98, 125, @intFromFloat(220 * (1.0 - t))));
        } else {
            // Phase 2: genie — shrink and fly toward center
            const phase2_t = (t - 0.375) / 0.625;
            const start_x: f32 = @floatFromInt(bx);
            const start_y: f32 = @floatFromInt(by);
            const cx: f32 = start_x + (@as(f32, @floatFromInt(c.center_x)) - start_x) * phase2_t;
            const cy: f32 = start_y + (btn_center_y - start_y) * phase2_t;
            const scale = 1.0 - phase2_t;
            const r: f32 = c.bonus_btn_radius * scale * 0.7;
            const alpha: u8 = @intFromFloat(200 * (1.0 - phase2_t));
            rl.drawCircle(@intFromFloat(cx), @intFromFloat(cy), r, rl.Color.init(143, 191, 154, alpha));
        }
        i += 1;
    }
}

fn drawLeaderboard() void {
    drawTextCentered("Leaderboard", 465, 20, c.text_light);

    if (game.cached_player_count == 0) {
        drawTextCentered("No players yet", 495, 16, c.text_dim);
    } else {
        const board_x = c.center_x - 140;
        var y: i32 = 495;
        for (game.cached_players[0..game.cached_player_count], 0..) |player, rank| {
            if (y > c.screen_height - 30) break;

            const rank_str = fmtBuf("{d}.", .{rank + 1});
            rl.drawText(rank_str, board_x, y, 16, c.text_dim);

            // Player name — owned buffer, safe to use directly
            var pname: [20:0]u8 = std.mem.zeroes([20:0]u8);
            const plen = @min(player.name_len, 19);
            @memcpy(pname[0..plen], player.name_buf[0..plen]);
            rl.drawText(&pname, board_x + 30, y, 16, c.text_light);

            const score_str = fmtBuf("{d}", .{player.score});
            const sw = rl.measureText(score_str, 16);
            rl.drawText(score_str, board_x + 260 - sw, y, 16, c.accent_green);

            y += 22;
        }
    }
}
