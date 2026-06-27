// using screen elements to create a simple character based version of a slay the spire 2 game screen.
// Left hand side is a box represenint the player, it needs health/max health and the current block value.  Under
// this are the status effects for the current player.
// Across from the player are 1 or more enemies each with a health/max health and block value.
// Under each enemy are their status effects.
// The data comes from a game state object.
// Not implemented yet are the hand cards, the piles, and the energy value.  These will be added later.
// Also not implemented are the relics at the top of screen.

const std = @import("std");
const screen = @import("screen.zig");
const game = @import("game.zig");
const enemies = @import("enemies.zig");

const ENEMY_START_ROW = 4;
const ENEMY_START_COL = 22;
const ENEMY_SPACING = 15;
const ENEMY_BOX_WIDTH = 12;
const ENEMY_BOX_HEIGHT = 6;

const PLAYER_START_ROW = 4;
const PLAYER_START_COL = 5;
const PLAYER_WIDTH = 10;
const PLAYER_HEIGHT = 10;
const PLAYER_HEALTH_ROW = PLAYER_START_ROW + PLAYER_HEIGHT + 1;
const PLAYER_HEALTH_COL = PLAYER_START_COL - 2;
const PLAYER_HEALTH_WIDTH = PLAYER_WIDTH + 4;

pub const GameUI = struct {
    string_buffer: [2048]u8 = undefined,
    fba: ?std.heap.FixedBufferAllocator = null,
    screen_elements: *screen.ScreenElements,
    game_state: *game.GameState,

    pub fn create(screen_elements: *screen.ScreenElements, game_state: *game.GameState) GameUI {
        return GameUI{
            .screen_elements = screen_elements,
            .game_state = game_state,
        };
    }

    fn init_fba(self: *GameUI) *std.heap.FixedBufferAllocator {
        if (self.fba == null) {
            self.fba = std.heap.FixedBufferAllocator.init(self.string_buffer[0..]);
        }
        return &self.fba.?;
    }

    pub fn resetTempStrings(self: *GameUI) void {
        self.init_fba().reset();
    }

    pub fn tempAllocator(self: *GameUI) std.mem.Allocator {
        return self.init_fba().allocator();
    }

    pub fn allocPrint(self: *GameUI, comptime fmt: []const u8, args: anytype) []const u8 {
        return std.fmt.allocPrint(self.tempAllocator(), fmt, args) catch unreachable;
    }

    fn healthBar(self: *GameUI, row: usize, col: usize, width: usize, health: usize, max_health: usize, left_color: screen.Color, right_color: screen.Color) void {
        const left_size: usize = @divTrunc(health * width, max_health);
        const padding = "                    "; // 20

        const health_text = self.allocPrint("{d}/{d}", .{ health, max_health });
        const front_padding = (width - health_text.len) / 2;
        const back_padding = width - health_text.len - front_padding;
        const padded_str = self.allocPrint("{s}{s}{s}", .{
            padding[0..front_padding],
            health_text,
            padding[0..back_padding],
        });

        if (padded_str.len != width ) {
            std.debug.panic("Error: padded_str length {d} does not match expected width {d}\n", .{ padded_str.len, width + 2 });
        }
        _ = self.screen_elements.add(.{
            .etype = .TEXT,
            .row = row,
            .col = col,
            .text = padded_str[0 .. left_size],
            .fg = .yellow,
            .bg = left_color,
        });
        
        if (left_size < width) {
        _ = self.screen_elements.add(.{
            .etype = .TEXT,
            .row = row,
            .col = col + left_size + 1,
            .text = padded_str[left_size + 1 ..],
            .fg = .yellow,
            .bg = right_color,
        });
    }
    }

    pub fn build_ui(self: *GameUI) void {
        self.resetTempStrings();

        const se = self.screen_elements;
        const gs = self.game_state;

        se.clear();
        _ = se.add(screen.ScreenElement{ .text = "STS2S", .row = 2, .col = 18 });
        _ = se.add_box(1, 1, 80, 22, .bright_blue);
        _ = se.add_box(PLAYER_START_ROW, PLAYER_START_COL, PLAYER_WIDTH, PLAYER_HEIGHT, .bright_cyan); // Player box
        self.healthBar(PLAYER_HEALTH_ROW, PLAYER_HEALTH_COL, PLAYER_HEALTH_WIDTH, gs.player.health, gs.player.max_health, .green, .bright_black);

        for (gs.enemies[0..gs.enemy_count], 0..) |enemy, idx| {
            self.add_enemy_to_ui(enemy, idx);
        }
    }

    fn add_enemy_to_ui(self: *GameUI, enemy: anytype, idx: usize) void {
        const row = ENEMY_START_ROW;
        const col = ENEMY_START_COL + (idx * ENEMY_SPACING);

        _ = self.screen_elements.add_box(row, col, ENEMY_BOX_WIDTH, ENEMY_BOX_HEIGHT, .bright_red);

        self.healthBar(row + ENEMY_BOX_HEIGHT + 1, col - 1, ENEMY_BOX_WIDTH + 2, enemy.health, enemy.max_health, .red, .bright_black);

        const name = enemies.enemy_defs[enemy.edef].name;

        _ = self.screen_elements.add(.{
            .etype = .TEXT,
            .row = row + ENEMY_BOX_HEIGHT + 2,
            .col = col,
            .text = name,
            .fg = .white,
        });
    }
};
