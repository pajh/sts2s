const std = @import("std");
const cards = @import("cards.zig");
const card_defs = @import("card_defs.zig");
const enemies = @import("enemies.zig");
const mechanics = @import("mechanics.zig");
const player = @import("player.zig");
const Player = player.Player;

const STATUSTYPE = mechanics.STATUSTYPE;

const CARDTYPE = card_defs.CARDTYPE;

pub const CardPlayError = card_defs.CardPlayError;
pub const CardDatabase = cards.CardDatabase;
pub const CardDef = cards.CardDef;
pub const GAMESTATE = enum { PLAYER_TURN, ENEMY_TURN, OOC, GAME_OVER };
pub const CARDPILE = enum {
    HAND,
    DRAW_PILE,
    DISCARD_PILE,
};

pub const Card = struct {
    card_def: *const CardDef,
    upgraded: bool,
    generic_data: usize,

    pub fn get_cost(self: *Card) usize {
        if (self.upgraded) {
            return self.card_def.upgraded_cost;
        } else {
            return self.card_def.cost;
        }
    }
};

pub const DECK_CAPACITY: usize = 255;
pub const GENERATED_CAPACITY: usize = 255;
pub const DRAW_PILE_CAPACITY: usize = 255;
pub const HAND_CAPACITY: usize = 10;
pub const DISCARD_PILE_CAPACITY: usize = 255;
pub const EXHAUST_PILE_CAPACITY: usize = 255;
pub const MAX_ENEMIES: usize = 8;

pub const CardSource = enum(u8) {
    deck,
    generated,
};

pub const CardRef = struct {
    source: CardSource,
    index: usize,
};

// Types for the decks and piles
pub const DeckPile = cards.CardList(Card, DECK_CAPACITY);
pub const GeneratedPile = cards.CardList(Card, GENERATED_CAPACITY);
pub const DrawPile = cards.CardList(CardRef, DRAW_PILE_CAPACITY);
pub const Hand = cards.CardList(CardRef, HAND_CAPACITY);
pub const DiscardPile = cards.CardList(CardRef, DISCARD_PILE_CAPACITY);
pub const ExhaustPile = cards.CardList(CardRef, EXHAUST_PILE_CAPACITY);

pub const GameState = struct {
    player: Player = undefined,
    turn: u32 = 0,
    seed: u64 = 0,
    deck: DeckPile = .{},
    generated: GeneratedPile = .{},
    draw: DrawPile = .{},
    hand: Hand = .{},
    discard: DiscardPile = .{},
    exhaust: ExhaustPile = .{},
    db: *CardDatabase,
    prng: std.Random.DefaultPrng = undefined,
    enemies: [MAX_ENEMIES]enemies.Enemy = undefined,
    enemy_count: usize = 0,
    state: GAMESTATE = .OOC,

    pub fn init(self: *GameState, seed: u64, database: *CardDatabase) void {
        self.seed = seed;
        self.db = database;
        self.deck = .{};
        self.generated = .{};
        self.draw = .{};
        self.hand = .{};
        self.discard = .{};
        self.exhaust = .{};
        self.player = Player.create(self);
        self.prng = std.Random.DefaultPrng.init(seed);
        self.enemy_count = 0;
        self.state = .OOC;
    }

    pub const Error = error{
        InvalidCardRef,
        IndexTooLarge,
    };

    fn clear(self: *GameState) void {
        self.generated.clear();
        self.draw.clear();
        self.hand.clear();
        self.discard.clear();
        self.exhaust.clear();
        self.turn = 0;
    }

    pub fn rng(self: *GameState) std.Random {
        // Cheap wrapper that points at self.prng state
        return self.prng.random();
    }

    // Run once at the start of a game to initialize any game state.
    // 1. copy the starting deck into the draw pile
    // 2. clears the discard pile and hand (just in case)
    // 3. shuffle the draw pile
    pub fn game_start(self: *GameState) void {
        self.clear();
        if (self.deck.len == 0) std.debug.panic("Starting deck cannot be empty", .{});

        for (0..self.deck.len) |idx| {
            const cref: CardRef = .{
                .source = .deck,
                .index = @intCast(idx),
            };
            _ = self.draw.add(cref);
        }
        self.draw.shuffle(self.rng());
        self.enemy_count = 0;
        self.state = .ENEMY_TURN;
    }

    pub fn start_turn(self: *GameState) void {
        if (self.state != GAMESTATE.ENEMY_TURN) std.debug.panic("Cannot start turn when not in combat", .{});
        self.turn += 1;
        self.prng = std.Random.DefaultPrng.init(self.seed + self.turn);
        _ = self.basic_draw(self.player.base_draw + self.player.temp_draw);
        self.player.energy = self.player.energy_regen;
        self.player.temp_draw = 0;
        self.player.block = 0;

        const elist = self.enemies[0..self.enemy_count];

        // Do the player start turn for each enemy (intent etc.)
        for (elist) |*e| {
            e.player_start_turn(&self.player);
        }

        self.state = .PLAYER_TURN;
    }

    // basic_draw : moves up to n cards from the draw pile into the hand if room (max HAND_CAPACITY)
    // 1. calculates how many of the n cards can be drawn based on the current hand size and HAND_CAPACITY
    // 2. moves up to that amount into the hand from the draw pile.
    // 3. if the draw pile is empty, it will shuffle the discard pile into the draw pile and continue drawing.
    // RETURN: the number of cards actually drawn.

    pub fn basic_draw(self: *GameState, n: usize) usize {
        var drawn: usize = 0;
        while (drawn < n) {
            if (self.hand.len >= HAND_CAPACITY) break;
            if (self.draw.len == 0)
                self.shuffle_discard_into_draw();

            if (self.draw.len == 0) break; // no more cards to draw
            const cref = self.draw.pop().?;
            _ = self.hand.add(cref);
            drawn += 1;
        }
        return drawn;
    }

    pub fn shuffle_discard_into_draw(self: *GameState) void {
        for (self.discard.as_slice()) |cref| {
            _ = self.draw.add(cref);
        }
        self.discard.clear();
        self.draw.shuffle(self.rng());
    }

    pub fn end_turn(self: *GameState) void {
        if (self.state != GAMESTATE.PLAYER_TURN) std.debug.panic("Cannot end turn when not in player turn", .{});
        // Now each enemy acts
        self.state = .ENEMY_TURN;

        for (self.enemies[0..self.enemy_count]) |*e| {
            e.player_end_turn(&self.player);
        }

        //self.player.block = 0;
        self.player.reduce_status(STATUSTYPE.POISON, 1);
        self.player.reduce_status(STATUSTYPE.VULNERABLE, 1);
        self.player.reduce_status(STATUSTYPE.WEAK, 1);

        self.discard_hand();
    }

    // discard_hand : moves all cards from the hand into the discard pile and clears the hand.
    // end of turn only, no discard mechanics for card effects.
    pub fn discard_hand(self: *GameState) void {
        for (self.hand.as_slice()) |cref| {
            _ = self.discard.add(cref);
        }
        self.hand.clear();
    }

    // Adds a new card to either the main deck or the temporary generated deck.
    pub fn add_new_card(self: *GameState, src: CardSource, t: CARDTYPE, upgraded: bool) usize {
        const card = Card{
            .card_def = self.db.get_card_def(t),
            .upgraded = upgraded,
            .generic_data = 0,
        };

        const dtype: u8 = if (src == .deck) 'D' else 'G';

        std.debug.print("Adding card: {s}({c}{d}) pos: {d}\n", .{ card.card_def.name, dtype, @intFromEnum(card.card_def.card_type), self.deck.len });
        switch (src) {
            .deck => return self.deck.add(card),
            .generated => return self.generated.add(card),
        }
    }

    // Adds a new card to the main deck using the add_new_card function.
    pub fn add_deck_card(self: *GameState, t: CARDTYPE, upgraded: bool) void {
        _ = self.add_new_card(.deck, t, upgraded);
    }

    // Adds a new card to the temporary generated deck using the add_new_card function.
    pub fn add_generated_card(self: *GameState, t: CARDTYPE, upgraded: bool, pile: CARDPILE) void {
        const idx = self.add_new_card(.generated, t, upgraded);
        const ref: CardRef = .{
            .source = .generated,
            .index = idx,
        };

        switch (pile) {
            .HAND => _ = self.hand.add(ref),
            .DRAW_PILE => _ = self.draw.add(ref),
            .DISCARD_PILE => _ = self.discard.add(ref),
        }
    }

    pub fn card_ref_from_deck_index(self: *const GameState, idx: usize) Error!CardRef {
        if (idx >= self.deck.len) return error.InvalidCardRef;
        if (idx > std.math.maxInt(u16)) return error.IndexTooLarge;
        return .{
            .source = .deck,
            .index = @intCast(idx),
        };
    }

    pub fn get_card(self: *GameState, cref: CardRef) Error!*Card {
        const idx: usize = @intCast(cref.index);
        return switch (cref.source) {
            .deck => blk: {
                if (idx >= self.deck.len) break :blk error.InvalidCardRef;
                break :blk &self.deck.items[idx];
            },
            .generated => blk: {
                if (idx >= self.generated.len) break :blk error.InvalidCardRef;
                break :blk &self.generated.items[idx];
            },
        };
    }

    pub fn get_card_const(self: *const GameState, cref: CardRef) Error!*const Card {
        const idx: usize = @intCast(cref.index);
        return switch (cref.source) {
            .deck => blk: {
                if (idx >= self.deck.len) break :blk error.InvalidCardRef;
                break :blk &self.deck.items[idx];
            },
            .generated => blk: {
                if (idx >= self.generated.len) break :blk error.InvalidCardRef;
                break :blk &self.generated.items[idx];
            },
        };
    }

    pub fn spawn_enemy(self: *GameState, etype: enemies.ENEMY_TYPE) void {
        std.debug.print("Spawning Enemy: ({}).\n", .{@intFromEnum(etype)});
        if (self.enemy_count >= MAX_ENEMIES) std.debug.panic("Cannot spawn more than {d} enemies", .{MAX_ENEMIES});
        self.enemies[self.enemy_count] = enemies.Enemy.create(etype, self.rng());
        self.enemy_count += 1;
    }

    pub fn dbg_print_hand(self: *const GameState) void {
        std.debug.print("Hand for turn {}: [", .{self.turn});
        for (self.hand.as_slice(), 0..) |cref, idx| {
            const card = self.get_card_const(cref) catch unreachable;
            std.debug.print("{s}({d})", .{ card.card_def.name, @intFromEnum(card.card_def.card_type) });
            if (idx < self.hand.len - 1) std.debug.print(", ", .{});
        }
        std.debug.print("]\n", .{});
    }

    pub fn dbg_print_discard(self: *const GameState) void {
        std.debug.print("Discard Pile ({})\n", .{self.discard.len});
        for (self.discard.as_slice(), 0..) |cref, idx| {
            const card = self.get_card_const(cref) catch unreachable;
            std.debug.print("{d}:{s}({d})\n", .{ idx, card.card_def.name, @intFromEnum(card.card_def.card_type) });
        }
    }

    pub fn play_card(self: *GameState, hand_idx: usize, enemy_idx: ?usize) CardPlayError!CARDTYPE {
        if (hand_idx >= self.hand.len) std.debug.panic("Invalid hand index", .{});
        const cref = self.hand.items[hand_idx];
        const card = self.get_card(cref) catch unreachable;

        var enemy: ?*enemies.Enemy = null;
        if (enemy_idx) |eidx|
            enemy = &self.enemies[eidx];

        const result = try card_defs.play_card(&self.player, enemy, card);
        _ = self.discard.add(cref);
        _ = self.hand.remove_ordered(hand_idx);
        return result;
    }
};

pub const Deck = struct {
    cards: DeckPile,
    db: *const CardDatabase,

    pub fn create(_: std.mem.Allocator, db: *const CardDatabase) !Deck {
        return Deck{
            .cards = .{},
            .db = db,
        };
    }

    pub fn add_card(self: *Deck, t: CARDTYPE, upgraded: bool) !void {
        const ctype = @intFromEnum(t);
        //std.debug.print("Add to Deck: {d} pos: {d}\n", .{ ctype, self.cards.len });
        const card = Card{
            .card_def = self.db.get_card_def(@intCast(ctype)),
            .upgraded = upgraded,
            .generic_data = 0,
        };
        try self.cards.add(card);
    }

    pub fn deinit(self: *Deck) void {
        self.cards.clear();
    }
};

pub fn ironclad_start_deck(game_state: *GameState) void {
    game_state.player.max_health = 80;
    game_state.player.health = 66;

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
