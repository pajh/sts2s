const std = @import("std");
const mechanics = @import("mechanics.zig");
pub const cards = @import("cards.zig");
const game = @import("game.zig");
const STATUSTYPE = mechanics.STATUSTYPE;
pub const CARDPILE = game.CARDPILE;


pub const Player = struct {
    health: usize,
    max_health: usize,
    energy: usize,
    energy_regen: usize,
    block: usize,
    base_draw: usize = 5,
    temp_draw: usize = 0,
    status: [@intFromEnum(STATUSTYPE.STATUS_FINAL)]usize,
    dead: bool = false,
    game_state: *game.GameState,

    pub fn create(game_state: *game.GameState) Player {
        return Player{
            .health = 0,
            .max_health = 0,
            .energy = 0,
            .energy_regen = 3,
            .block = 0,
            .base_draw = 5,
            .temp_draw = 0,
            .status = std.mem.zeroes([@intFromEnum(STATUSTYPE.STATUS_FINAL)]usize),
            .game_state = game_state,
        };
    }

    pub fn direct_damage(self: *Player, dmg_val: usize) void {
        if (dmg_val >= self.health) {
            self.health = 0;
            self.dead = true;
        } else {
            self.health -= dmg_val;
        }
    }

    pub fn take_damage(self: *Player, dmg_val: usize) void {
        var dmg_remaining = dmg_val;
        const block_damage = if (dmg_val < self.block) dmg_val else self.block;
        self.block -= block_damage;
        dmg_remaining -= block_damage;

        if (dmg_remaining == 0) return;

        self.direct_damage(dmg_remaining);
    }

    pub fn reduce_status(self: *Player, status_type: STATUSTYPE, amount: usize) void {
        const index = @intFromEnum(status_type);
        if (self.status[index] > 0) {
            self.status[index] -= amount;
            if (self.status[index] < 0) {
                self.status[index] = 0;
            }
        }
    }

    pub fn calc_damage(self: *Player, dmg_val: usize) usize {
        var dmg = dmg_val;

        if (self.status[@intFromEnum(STATUSTYPE.STRENGTH)] > 0) {
            dmg += self.status[@intFromEnum(STATUSTYPE.STRENGTH)];
        }

        if (self.status[@intFromEnum(STATUSTYPE.WEAK)] > 0) {
            dmg = @divTrunc(dmg * 3, 4);
        }

        return dmg;
    }

    // Adds a temporary card to the players Hand, Discard Pile or Draw Pile

    pub fn add_temp_card(self: *Player, pile:game.CARDPILE, card_type: cards.CARDTYPE, upgraded: bool) void {
       
       var dest = pile;
        
        if (dest == .HAND and self.game_state.hand.len >= game.HAND_CAPACITY) {
            std.debug.print("Cannot add card to hand, hand is full - into discard {} {}\n", .{card_type, upgraded});
            dest = .DISCARD_PILE;
        }

        self.game_state.add_generated_card(card_type, upgraded, dest);
    }
};