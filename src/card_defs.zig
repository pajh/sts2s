const std = @import("std");
const game = @import("game.zig");
const enemies = @import("enemies.zig");
const player = @import("player.zig");

pub const CARDTYPE = enum(u8) { INVALID,DEFEND, STRIKE, BASH,SLIMED };

pub const CardPlayError = error{
    NotEnoughEnergy,
    CardNotInHand,
    CardNeedsTarget,
};

// Card-specific gameplay rules live here so the generic game state and storage
// code can stay focused on simulation plumbing.
pub fn play_defend(p: *player.Player, _: ?*enemies.Enemy, card: *game.Card) void {
    if (card.upgraded) {
        p.block += 8;
    } else {
        p.block += 5;
    }
    
}

pub fn play_strike(p: *player.Player, enemy: ?*enemies.Enemy, card: *game.Card) void {
    const base_dmg: i32 = if (card.upgraded) 9 else 6;
    const dmg = p.calc_damage(base_dmg);
    if (enemy) |e| {
        e.take_damage(dmg);
    }
    
}

pub fn play_bash(p: *player.Player, enemy: ?*enemies.Enemy, card: *game.Card) void {
    const base_dmg: i32 = if (card.upgraded) 12 else 8;
    const dmg = p.calc_damage(base_dmg);
    if (enemy) |e| {
        e.take_damage(dmg);
    }
    
}

pub fn play_slimed(p: *player.Player, _: ?*enemies.Enemy, card: *game.Card) void {    
    p.energy -= card.get_cost();
    //TODO: DRAW A CARD
}


// This function does the actual card logic plus removes the cost from the player energy.
pub fn play_card(p: *player.Player, enemy: ?*enemies.Enemy, card: *game.Card) CardPlayError!CARDTYPE {

    if (p.energy < card.get_cost()) return CardPlayError.NotEnoughEnergy;
    if (card.card_def.needs_target and enemy == null) return CardPlayError.CardNeedsTarget;
    switch (card.card_def.card_type) {
        .DEFEND => play_defend(p, enemy, card),
        .STRIKE => play_strike(p, enemy, card),
        .BASH => play_bash(p, enemy, card),
        .SLIMED => play_slimed(p, enemy, card),
        
        else => { std.debug.panic("Unknown/invalid card type", .{}); },
    }
    p.energy -= card.get_cost();
    return card.card_def.card_type;
}

pub fn create_database(allocator: std.mem.Allocator) *game.CardDatabase {
    const db = game.CardDatabase.create(allocator);
    db.add_card_def(game.CardDef{
        .card_type = CARDTYPE.DEFEND,
        .name = "Defend",
        .cost = 1,
        .upgraded_cost = 1,
        .needs_target = false,
    });
    db.add_card_def(game.CardDef{
        .card_type = CARDTYPE.STRIKE,
        .name = "Strike",
        .cost = 1,
        .upgraded_cost = 1,
        .needs_target = true,
    });
    db.add_card_def(game.CardDef{
        .card_type = CARDTYPE.BASH,
        .name = "Bash",
        .cost = 2,
        .upgraded_cost = 2,
        .needs_target = true,
    });

    db.add_card_def(game.CardDef{
        .card_type = CARDTYPE.SLIMED,
        .name = "Slimed",
        .cost = 1,
        .upgraded_cost = 1,
        .needs_target = false,
    });

    return db;
}
