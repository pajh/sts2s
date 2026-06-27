const std = @import("std");
const expect = std.testing.expect;
const eql = std.mem.eql;

const card_defs = @import("card_defs.zig");
const CARDTYPE = card_defs.CARDTYPE;
const game = @import("game.zig");
const player = @import("player.zig");
const enemies = @import("enemies.zig");

pub fn ironclad_start_deck(game_state: *game.GameState) void {
    game_state.seed = 123456789; // Set a fixed seed for deterministic shuffling
    // Add 5 Defend cards
    for (0..5) |_|
        game_state.add_deck_card(CARDTYPE.DEFEND, false);
    // Add 5 Strike cards
    for (0..5) |_|
        game_state.add_deck_card(CARDTYPE.STRIKE, false);

    // Add 1 Bash card
    game_state.add_deck_card(CARDTYPE.BASH, false);
    game_state.player.health = 80;
}

test "Basic Deck" {
    const db = card_defs.create_database(std.testing.allocator);
    defer db.deinit();

    var blob: game.GameState = undefined;
    blob.init(123456789, db);
    blob.player.health = 100;

    try std.testing.expectEqual(@as(usize, 0), blob.generated.len);
    try std.testing.expectEqual(@as(usize, 0), blob.deck.len);

    blob.add_deck_card(CARDTYPE.DEFEND, false);
    try std.testing.expectEqual(@as(usize, 1), blob.deck.len);

    blob.add_deck_card(CARDTYPE.STRIKE, false);
    try std.testing.expectEqual(@as(usize, 2), blob.deck.len);

    blob.add_deck_card(CARDTYPE.BASH, false);
    try std.testing.expectEqual(@as(usize, 3), blob.deck.len);

    blob.add_deck_card(CARDTYPE.BASH, true);
    try std.testing.expectEqual(@as(usize, 4), blob.deck.len);

    blob.add_deck_card(CARDTYPE.DEFEND, true);
    try std.testing.expectEqual(@as(usize, 5), blob.deck.len);

    blob.add_generated_card(CARDTYPE.SLIMED, false, game.CARDPILE.DISCARD_PILE);
    try std.testing.expectEqual(@as(usize, 1), blob.generated.len);

    var card = blob.deck.items[0];
    try std.testing.expectEqual(CARDTYPE.DEFEND, card.card_def.card_type);
    try expect(eql(u8, card.card_def.name, "Defend"));
    try std.testing.expectEqual(@as(i32, 1), card.get_cost());
    try std.testing.expectEqual(false, card.upgraded);

    card = blob.deck.items[1];
    try std.testing.expectEqual(CARDTYPE.STRIKE, card.card_def.card_type);
    try expect(eql(u8, card.card_def.name, "Strike"));
    try std.testing.expectEqual(@as(i32, 1), card.get_cost());

    card = blob.deck.items[2];
    try std.testing.expectEqual(CARDTYPE.BASH, card.card_def.card_type);
    try expect(eql(u8, card.card_def.name, "Bash"));
    try std.testing.expectEqual(@as(i32, 2), card.get_cost());

    card = blob.deck.items[3];
    try std.testing.expectEqual(CARDTYPE.BASH, card.card_def.card_type);
    try std.testing.expectEqual(@as(i32, 2), card.get_cost());
    try std.testing.expectEqual(true, card.upgraded);

    card = blob.deck.items[4];
    try std.testing.expectEqual(CARDTYPE.DEFEND, card.card_def.card_type);
    try std.testing.expectEqual(@as(i32, 1), card.get_cost());
    try std.testing.expectEqual(true, card.upgraded);

    blob.game_start();
    const my_draw_pile = blob.draw.as_slice();
    try std.testing.expectEqual(@as(usize, 5), my_draw_pile.len);

    // print all the cards in the draw pile
    for (my_draw_pile, 0..) |cref, i| {
        const c = blob.get_card_const(cref) catch unreachable;
        const upgrd: u8 = if (c.upgraded) '+' else ' ';

        std.debug.print("Draw pile card #{d}: index:{d} {s}{c}\n", .{ i, cref.index, c.card_def.name, upgrd });
    }

    // Hardcoded from the seed and shuffle first card is normal bash
    try std.testing.expectEqual(game.CardSource.deck, my_draw_pile[0].source);
    try std.testing.expectEqual(@as(u16, 2), my_draw_pile[0].index);
    const dp0 = blob.get_card_const(my_draw_pile[0]) catch unreachable;
    try std.testing.expectEqual(false, dp0.upgraded);
    try std.testing.expectEqual(CARDTYPE.BASH, dp0.card_def.card_type);

    // 2nd card is normal defend
    try std.testing.expectEqual(game.CardSource.deck, my_draw_pile[1].source);
    try std.testing.expectEqual(@as(u16, 0), my_draw_pile[1].index);
    const dp1 = blob.get_card_const(my_draw_pile[1]) catch unreachable;
    try std.testing.expectEqual(false, dp1.upgraded);
    try std.testing.expectEqual(CARDTYPE.DEFEND, dp1.card_def.card_type);

    //3rd card is normal strike from index 1
    try std.testing.expectEqual(game.CardSource.deck, my_draw_pile[2].source);
    try std.testing.expectEqual(@as(u16, 1), my_draw_pile[2].index);
    const dp2 = blob.get_card_const(my_draw_pile[2]) catch unreachable;
    try std.testing.expectEqual(false, dp2.upgraded);
    try std.testing.expectEqual(CARDTYPE.STRIKE, dp2.card_def.card_type);

    //4th card is upgraded defend from index 4
    try std.testing.expectEqual(game.CardSource.deck, my_draw_pile[3].source);
    try std.testing.expectEqual(@as(u16, 4), my_draw_pile[3].index);
    const dp3 = blob.get_card_const(my_draw_pile[3]) catch unreachable;
    try std.testing.expectEqual(true, dp3.upgraded);
    try std.testing.expectEqual(CARDTYPE.DEFEND, dp3.card_def.card_type);

    //5th card is upgraded bash from index 3
    try std.testing.expectEqual(game.CardSource.deck, my_draw_pile[4].source);
    try std.testing.expectEqual(@as(u16, 3), my_draw_pile[4].index);
    const dp4 = blob.get_card_const(my_draw_pile[4]) catch unreachable;
    try std.testing.expectEqual(true, dp4.upgraded);
    try std.testing.expectEqual(CARDTYPE.BASH, dp4.card_def.card_type);
}

test "Blocking" {
    const db = card_defs.create_database(std.testing.allocator);
    defer db.deinit();

    var game_state: game.GameState = .{ .db = db };
    game_state.init(123456789, db);

    game_state.add_deck_card(CARDTYPE.DEFEND, false);
    try std.testing.expectEqual(CARDTYPE.DEFEND, game_state.deck.items[0].card_def.card_type);
    game_state.add_deck_card(CARDTYPE.DEFEND, true);

    game_state.player.health = 100;
    game_state.player.block = 0;
    game_state.game_start();

    //game_state.end_turn();
    try std.testing.expectEqual(@as(i32, 100), game_state.player.health);
    try std.testing.expectEqual(@as(i32, 0), game_state.player.block);

    game_state.start_turn();
    try std.testing.expectEqual(@as(i32, 3), game_state.player.energy);
    try std.testing.expectEqual(@as(i32, 0), game_state.player.block);

    var picked_card = &game_state.deck.items[0];
    try std.testing.expectEqual(CARDTYPE.DEFEND, picked_card.card_def.card_type);
    var c_played = try card_defs.play_card(&game_state.player, null, picked_card);
    try std.testing.expectEqual(CARDTYPE.DEFEND, c_played);
    try std.testing.expectEqual(@as(i32, 5), game_state.player.block);
    try std.testing.expectEqual(@as(i32, 2), game_state.player.energy);

    picked_card = &game_state.deck.items[1];
    c_played = try card_defs.play_card(&game_state.player, null, picked_card);
    try std.testing.expectEqual(CARDTYPE.DEFEND, c_played);
    try std.testing.expectEqual(@as(i32, 13), game_state.player.block);
    try std.testing.expectEqual(@as(i32, 1), game_state.player.energy);

    std.debug.print("BLOCK OK.\n", .{});
}

test "Incoming Damage" {
    const db = card_defs.create_database(std.testing.allocator);
    defer db.deinit();

    var game_state: game.GameState = undefined;
    game_state.init(123456789, db);
    game_state.player.health = 100;

    game_state.add_deck_card(CARDTYPE.DEFEND, false);
    game_state.add_deck_card(CARDTYPE.DEFEND, true);
    game_state.game_start();

    game_state.start_turn();

    try std.testing.expectEqual(@as(i32, 3), game_state.player.energy);
    try std.testing.expectEqual(@as(i32, 0), game_state.player.block);
    try std.testing.expectEqual(@as(i32, 100), game_state.player.health);

    game_state.player.take_damage(10);
    try std.testing.expectEqual(@as(i32, 90), game_state.player.health);
    try std.testing.expectEqual(@as(i32, 0), game_state.player.block);

    const block_card = &game_state.deck.items[0];
    const upgraded_block_card = &game_state.deck.items[1];
    const c_played =try card_defs.play_card(&game_state.player, null, block_card);
    try std.testing.expectEqual(CARDTYPE.DEFEND, c_played);
    try std.testing.expectEqual(@as(i32, 5), game_state.player.block);
    _= try card_defs.play_card(&game_state.player, null, upgraded_block_card);
    try std.testing.expectEqual(@as(i32, 13), game_state.player.block);

    game_state.player.take_damage(10);
    try std.testing.expectEqual(@as(i32, 90), game_state.player.health);
    try std.testing.expectEqual(@as(i32, 3), game_state.player.block);

    game_state.player.take_damage(10);
    try std.testing.expectEqual(@as(i32, 83), game_state.player.health);
    try std.testing.expectEqual(@as(i32, 0), game_state.player.block);

    std.debug.print("DAMAGE OK.\n", .{});
}

test "Basic draw and turns" {
    const db = card_defs.create_database(std.testing.allocator);
    defer db.deinit();

    var game_state: game.GameState = undefined;
    game_state.init(123456789, db);

    ironclad_start_deck(&game_state);
    try std.testing.expectEqual(@as(usize, 11), game_state.deck.len);
    try std.testing.expectEqual(@as(usize, 0), game_state.draw.len);
    try std.testing.expectEqual(@as(usize, 0), game_state.discard.len);
    try std.testing.expectEqual(@as(usize, 0), game_state.generated.len);
    try std.testing.expectEqual(@as(usize, 0), game_state.hand.len);

    game_state.game_start();
    try std.testing.expectEqual(@as(usize, 11), game_state.draw.len);
    try std.testing.expectEqual(@as(usize, 0), game_state.discard.len);
    try std.testing.expectEqual(@as(usize, 0), game_state.hand.len);
    try std.testing.expectEqual(@as(usize, 0), game_state.generated.len);
    try std.testing.expectEqual(@as(usize, 11), game_state.deck.len);

    game_state.start_turn();
    try std.testing.expectEqual(@as(u32, 1), game_state.turn);
    try std.testing.expectEqual(@as(usize, 6), game_state.draw.len);
    try std.testing.expectEqual(@as(usize, 5), game_state.hand.len);
    try std.testing.expectEqual(@as(usize, 0), game_state.discard.len);

    game_state.end_turn();

    try std.testing.expectEqual(@as(usize, 6), game_state.draw.len);
    try std.testing.expectEqual(@as(usize, 0), game_state.hand.len);
    try std.testing.expectEqual(@as(usize, 5), game_state.discard.len);

    game_state.start_turn();

    try std.testing.expectEqual(@as(u32, 2), game_state.turn);
    try std.testing.expectEqual(@as(usize, 1), game_state.draw.len);
    try std.testing.expectEqual(@as(usize, 5), game_state.hand.len);
    try std.testing.expectEqual(@as(usize, 5), game_state.discard.len);

    game_state.end_turn();

    try std.testing.expectEqual(@as(usize, 1), game_state.draw.len);
    try std.testing.expectEqual(@as(usize, 0), game_state.hand.len);
    try std.testing.expectEqual(@as(usize, 10), game_state.discard.len);

    game_state.start_turn();

    try std.testing.expectEqual(@as(u32, 3), game_state.turn);
    try std.testing.expectEqual(@as(usize, 6), game_state.draw.len);
    try std.testing.expectEqual(@as(usize, 5), game_state.hand.len);
    try std.testing.expectEqual(@as(usize, 0), game_state.discard.len);
}

fn check_hand(game_state: *game.GameState, expected: []const CARDTYPE) !void {
    try std.testing.expectEqual(expected.len, game_state.hand.len);
    for (expected, 0..) |e, i| {
        const card_ref = game_state.hand.items[i];
        const card = game_state.get_card_const(card_ref) catch unreachable;
        try std.testing.expectEqual(e, card.card_def.card_type);
    }
}

test "Slime Fight" {
    std.debug.print("Starting Slime Fight Test.\n", .{});
    const db = card_defs.create_database(std.testing.allocator);
    defer db.deinit();

    var game_state: game.GameState = undefined;
    game_state.init(123456789, db);

    ironclad_start_deck(&game_state);
    try std.testing.expectEqual(@as(usize, 11), game_state.deck.len);

    game_state.game_start();
    try std.testing.expectEqual(@as(usize, 11), game_state.draw.len);
    const start_health = game_state.player.health;

    game_state.spawn_enemy(enemies.ENEMY_TYPE.LEAF_SLIME);

    try std.testing.expectEqual(@as(usize, 1), game_state.enemy_count);
    const slime = &game_state.enemies[0];
    try std.testing.expectEqual(enemies.ENEMY_TYPE.LEAF_SLIME, enemies.enemy_defs[slime.edef].etype);
    try std.testing.expectEqual(@as(i32, 12), slime.health);
    try std.testing.expectEqual(@as(i32, 0), slime.block);

    game_state.start_turn();
    try std.testing.expectEqual(@as(i32, 3), game_state.player.energy);
    try std.testing.expectEqual(@as(usize, 5), game_state.hand.len);
    std.debug.print("SLIME BUG INTENT {}.\n", .{slime.move});

    try std.testing.expectEqual(@as(i32, 1), slime.move);
    try std.testing.expectEqual(@as(i32, 12), slime.health);
    game_state.dbg_print_hand();
    try check_hand(&game_state, &.{
        .STRIKE,
        .STRIKE,
        .DEFEND,
        .STRIKE,
        .DEFEND,
    });

    var c_played = try game_state.play_card(3, 0); // 4th card in hand Strike
    try std.testing.expectEqual(CARDTYPE.STRIKE, c_played);
    try std.testing.expectEqual(@as(i32, 6), slime.health);
    try std.testing.expectEqual(@as(i32, 0), slime.block);
    try std.testing.expectEqual(@as(i32, 2), game_state.player.energy);
    try std.testing.expectEqual(@as(usize, 4), game_state.hand.len);
    try std.testing.expectEqual(@as(usize, 1), game_state.discard.len);

    try check_hand(&game_state, &.{
        .STRIKE,
        .STRIKE,
        .DEFEND,
        .DEFEND,
    });

    c_played = try game_state.play_card(2, null); // 3rd card in hand Defend
    try std.testing.expectEqual(CARDTYPE.DEFEND, c_played);
    try std.testing.expectEqual(@as(i32, 6), slime.health);
    try std.testing.expectEqual(@as(i32, 0), slime.block);
    try std.testing.expectEqual(@as(i32, 1), game_state.player.energy);
    try std.testing.expectEqual(@as(usize, 3), game_state.hand.len );
    try std.testing.expectEqual(@as(usize, 2), game_state.discard.len);
    // now have 5 block
    try std.testing.expectEqual(@as(i32, 5), game_state.player.block);
    game_state.end_turn(); // End of turn 1
    
    // fixed rng means that the slime should have hit us for 3 into out of 5 block

    try std.testing.expectEqual(start_health, game_state.player.health);
    try std.testing.expectEqual(@as(i32, 2), game_state.player.block);

    try std.testing.expectEqual(@as(usize, 5), game_state.discard.len);
    try std.testing.expectEqual(@as(i32, 6), slime.health);
    
    game_state.start_turn(); // Turn 2
    try std.testing.expectEqual(@as(u32, 2), game_state.turn);
    try std.testing.expectEqual(@as(usize, 5), game_state.hand.len);
    try std.testing.expectEqual(@as(i32, 3), game_state.player.energy);

    // Slime should be doing move 1
    try std.testing.expectEqual(@as(i32, 2), slime.move);
    // game turn should be 2
    
    std.debug.print("SLIME BUG TURN 2 : {}.\n", .{slime.move});
    game_state.dbg_print_hand();

    c_played = try game_state.play_card(1, null); // 2nd card in hand is defend
    try std.testing.expectEqual(CARDTYPE.DEFEND, c_played);
    try std.testing.expectEqual(@as(i32, 5), game_state.player.block);

    game_state.end_turn();
    // slime should added a slimed card to out discard pile and not have attacked us
    try std.testing.expectEqual(@as(usize, 11), game_state.discard.len);
    try std.testing.expectEqual(@as(i32, 5), game_state.player.block);
    // discard pile at position 6 should be the slimed card
    
    const slimed_card = game_state.get_card_const(game_state.discard.items[6]) catch unreachable;
    try std.testing.expectEqual(CARDTYPE.SLIMED, slimed_card.card_def.card_type);
    try std.testing.expectEqual(false, slimed_card.upgraded);
    


}
