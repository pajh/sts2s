const std = @import("std");
const mechanics = @import("mechanics.zig");
const STATUSTYPE = mechanics.STATUSTYPE;

const player = @import("player.zig");

// function definition for the enemy attack (pointer to enemy and pointer to player)
const EnemyAttackFn = *const fn (e: *Enemy, p: *player.Player) void;

pub const ENEMY_TYPE = enum(u8) { LEAF_SLIME, SLIME_BOSS, NIBBIT };
pub const EnemyDef = struct {
    etype: ENEMY_TYPE,
    name: []const u8,
    max_h1: usize = 0,
    max_h2: usize = 0,
    attack_fn: EnemyAttackFn,
};



// Enemy definitions for the game. 
pub const enemy_defs: [3]EnemyDef = .{
    .{ .etype = ENEMY_TYPE.LEAF_SLIME, .name = "Leaf Slime", .max_h1 = 12, .max_h2 = 12,.attack_fn = leaf_slime_attack },
    .{ .etype = ENEMY_TYPE.SLIME_BOSS, .name = "Slime Boss", .max_h1 = 100, .max_h2 = 100, .attack_fn = slime_boss_attack },
    .{ .etype = ENEMY_TYPE.NIBBIT, .name = "Nibbit", .max_h1 = 42, .max_h2 = 46, .attack_fn = nibbit_attack },
};

// Comptime function to check that enemy_defs  is valid.  The intfromEnum of the enemy type must equal its index in the array.

comptime {
    for (enemy_defs, 0..) |def, idx| {
        const etype_idx: usize = @as(usize, @intFromEnum(def.etype));
        if (etype_idx != idx) {
            @compileError(std.fmt.comptimePrint(
                "enemy_defs[{d}] has etype enum value {d}; expected {d}",
                .{ idx, etype_idx, idx },
            ));
        }
    }
}

pub const Enemy = struct {
    edef: usize = 999,
    health: usize = 0,
    max_health: usize = 0,
    block: usize = 0,
    status: [@intFromEnum(STATUSTYPE.STATUS_FINAL)]usize,
    move: usize=0,

    pub fn status_value(self: *const Enemy, status_type: STATUSTYPE) usize {
        return self.status[@intFromEnum(status_type)];
    }

    pub fn create(etype: ENEMY_TYPE, rng:std.Random) Enemy {

        const idx = @intFromEnum(etype);

        const def = enemy_defs[idx];

        
        const calc_health = if (def.max_h1 == def.max_h2) 
                                    def.max_h1 
                                else 
                                    rng.intRangeLessThan(usize, def.max_h1, def.max_h2+1);
        
    
        std.debug.print("Creating Enemy: {s} ({}), Health: {d}\n", .{def.name, @intFromEnum(def.etype), calc_health});

        const e = Enemy{
            .edef = idx,
            .health = calc_health,
            .max_health = calc_health,
            .block = 0,
            .status = std.mem.zeroes([@intFromEnum(STATUSTYPE.STATUS_FINAL)]usize),
            .move = 0,
        };

        return e;
    }

    // Direct damage - no modifiers such as vuln, no block - does this damage to the enemy directly
    fn direct_damage(self: *Enemy, dmg_val: usize) void {
        self.health -= dmg_val;
    }

    // take_damage is the normal damage path, takes into account statuses and block etc.
    pub fn take_damage(self: *Enemy, dmg_val: usize) void {
        var dmg_remaining = dmg_val;
        if (self.status[@intFromEnum(STATUSTYPE.VULNERABLE)] > 0) {
            dmg_remaining = @divTrunc(dmg_remaining * 3, 2);
        }
        const block_damage = if (dmg_val < self.block) dmg_val else self.block;
        self.block -= block_damage;
        dmg_remaining -= block_damage;

        if (dmg_remaining <= 0) return;

        self.direct_damage(dmg_remaining);
    }

    fn dec_status(self: *Enemy, status_type: STATUSTYPE, amount: usize) void {
        const index = @intFromEnum(status_type);
        if (self.status[index] > 0) {

            if (self.status[index] <= amount) {
                self.status[index] = 0;
            } else {
                self.status[index] -= amount;
            }
        }
    }

    pub fn inc_status(self: *Enemy, status_type: STATUSTYPE, amount: usize) void {
        const index = @intFromEnum(status_type);
        if (amount == 0) return;
        self.status[index] += amount;
    }

    // Some status effects are either active or not, the actual number of turns remaining is not important, just whether the status is active or not.  This function returns true if the status 
    // is active (ie has a value greater than 0)
    fn is_status_active(self: *Enemy, status_type: STATUSTYPE) bool {
        const index = @intFromEnum(status_type);
        return self.status[index] > 0;
    }

    // start of player turn 
    // To simplify things we allways refer to the start and end of the players turn.
    // At the start of the players turn the enemy will:
    // 1. Make its intent decision for the turn (move)
    pub fn player_start_turn(self: *Enemy, p:*player.Player) void {

        std.debug.print("PST::", .{});
        const df = enemy_defs[self.edef];
        std.debug.print("Enemy {s} ({}).\n", .{df.name, @intFromEnum(df.etype)});
        switch (df.etype) {
            .LEAF_SLIME => leaf_slime_intent(self, p),
            .SLIME_BOSS => self.move = 0, // attack
            .NIBBIT => nibbit_intent(self, p),
            //else => std.debug.panic("Invalid enemy type {} for player_start_turn", .{@intFromEnum(df.etype)}),
        }        
    }

    // The player has finsihed - now the enemy actions occur:
    // 1. Poison damage is applied
    // 2. The enemy will perform its move (attack, debuff, etc)
    // 3. Status effects are decremented (vuln, weak, poison)
    //
    pub fn player_end_turn(self: *Enemy, p:*player.Player) void {

        std.debug.print("PET:{s}:\n", .{enemy_defs[self.edef].name});

        if ( self.status_value(.POISON) > 0) {
            self.take_damage(self.status_value(.POISON));
        }

        if (self.health < 0) {
            std.debug.print("Enemy {s} ({}): is dead.\n", .{enemy_defs[self.edef].name, @intFromEnum(enemy_defs[self.edef].etype)});
            return;
        }

        enemy_defs[self.edef].attack_fn(self, p);

    }

    pub fn enemy_end_of_turn(self: *Enemy) void {
        self.dec_status(STATUSTYPE.VULNERABLE, 1);
        self.dec_status(STATUSTYPE.WEAK, 1);
        self.dec_status(STATUSTYPE.POISON, 1);
    }

    pub fn start_enemy_turn(self: *Enemy) void {
        if (self.status[@intFromEnum(STATUSTYPE.POISON)] > 0) {
            self.take_damage(self.status[@intFromEnum(STATUSTYPE.POISON)]);
        }
    }

// In general this function needs to take into account any buffs/debuffs on the attacker (ie an enemy)
// then pass the damage to the player to allow any buffs/debuffs there to come into effect.
// 1 . Add strength
// 2. Add weak

fn attack_player(self: *Enemy, p: *player.Player, dmg_val: usize, rep: usize) void {
        var dmg_remaining = dmg_val;
        if (self.status[@intFromEnum(STATUSTYPE.WEAK)] > 0) {
            dmg_remaining = @divTrunc(dmg_remaining * 3, 2);
        }
        for (0..rep) |_| {
            std.debug.print("Enemy {s} ({}): Attacking player for {d} damage.\n", .{enemy_defs[self.edef].name, @intFromEnum(enemy_defs[self.edef].etype), dmg_remaining});
            p.take_damage(dmg_remaining);
        }
}


};

// Intent for LEAF SLIME this turn based on current move value, set a new move value
// 0 : randomly pick 1 or 2 with equal probability
// 1,2 : switch to the other move (if 1 then 2, if 2 then 1)

fn leaf_slime_intent(e: *Enemy, p:*player.Player) void {
    switch (e.move) {
        0 => {
            e.move = if (p.game_state.rng().boolean() ) 1 else 2;
        },
        1 => e.move = 2,
        2 => e.move = 1,
        else => std.debug.panic("Invalid move[{}] for leaf slime", .{e.move}),
    }
 }
 fn leaf_slime_attack(e: *Enemy, p: *player.Player) void {
    std.debug.print("Leaf Slime Attack: move={d}\n", .{e.move});
    switch (e.move) {
        1 => e.attack_player(p, 3, 1),
        2 => p.add_temp_card(player.CARDPILE.DISCARD_PILE, player.cards.CARDTYPE.SLIMED, false),
        else => std.debug.panic("Invalid move[{}] for leaf slime", .{e.move}),
    }
 }

fn slime_boss_intent(e: *Enemy, _:*player.Player) void {
    e.move = 1; // attack
}

fn slime_boss_attack(e: *Enemy, p: *player.Player) void {

    if (e.move == 1) {
        e.attack_player(p, 10, 1);
    } else {
        std.debug.panic("Invalid move[{}] for slime boss", .{e.move});
    }    
}

// Nibbit intent:
// If move is 0 then this signifies the first attack of the game as follows (by setting move )
// If nibbit is alone then fist attack will be 1 (Butt1)
// If nibbit is with other enemies and at the front then first attack will be 2 (Butt2)
// Otherwise (not alone and not at the front) then first attack will be 3 (Hiss3)

fn nibbit_intent(e: *Enemy, p:*player.Player) void {
    switch (e.move) {
    0 => { // first move
        if (p.game_state.enemies.len == 1) {
            e.move = 1; // Butt1
        } else if (&p.game_state.enemies[0] == e) {
            e.move = 2; // Butt2
        } else {
            e.move = 3; // Hiss3
        }   
    },
    1 => e.move = 2, // Butt1 is always followed by Butt2
    2 => e.move = 3, // Butt2 is always followed by Hiss3
    3 => e.move = 1, // Hiss3 is always followed by Butt1
    else => std.debug.panic("Invalid move[{}] for nibbit", .{e.move}),
    }
}

fn nibbit_attack(e: *Enemy, p: *player.Player) void {
    switch (e.move) {
        1 => e.attack_player(p, 12, 1), // Butt1
        2 => { // Butt2
            e.attack_player(p, 6, 1); // 
            e.block += 5; // gain 5 block
        },
        3 => e.inc_status(.STRENGTH, 2 ), // Hiss3
        else => std.debug.panic("Invalid move[{}] for nibbit", .{e.move}),
    }
}
