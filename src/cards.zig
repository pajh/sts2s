const std = @import("std");
const card_defs = @import("card_defs.zig");
pub const CARDTYPE = card_defs.CARDTYPE;

// Compact, fixed-capacity list optimized for simulation loops where allocations
// must be avoided.
pub fn CardList(comptime T: type, comptime Capacity: usize) type {
    return struct {
        const Self = @This();

        pub const Error = error{
            OutOfCapacity,
            IndexOutOfBounds,
        };

        items: [Capacity]T = undefined,
        len: usize = 0,

        pub fn clear(self: *Self) void {
            self.len = 0;
        }

        pub fn count(self: *const Self) usize {
            return self.len;
        }

        pub fn is_empty(self: *const Self) bool {
            return self.len == 0;
        }

        pub fn as_slice(self: *const Self) []const T {
            return self.items[0..self.len];
        }

        pub fn as_mut_slice(self: *Self) []T {
            return self.items[0..self.len];
        }

        pub fn add(self: *Self, item: T) usize {
            if (self.len >= Capacity) std.debug.panic("CardList capacity exceeded", .{});
            self.items[self.len] = item;
            self.len += 1;
            return self.len - 1;
        }

        pub fn pop(self: *Self) ?T {
            if (self.len == 0) return null;
            self.len -= 1;
            return self.items[self.len];
        }

        pub fn get_ptr(self: *Self, idx: usize) Error!*T {
            if (idx >= self.len) return error.IndexOutOfBounds;
            return &self.items[idx];
        }

        pub fn remove_swap(self: *Self, idx: usize) T {
            if (idx >= self.len) std.debug.panic("Index out of bounds", .{});

            const removed = self.items[idx];
            self.len -= 1;
            if (idx != self.len) {
                self.items[idx] = self.items[self.len];
            }
            return removed;
        }

        pub fn remove_ordered(self: *Self, idx: usize) T {
            if (idx >= self.len) std.debug.panic("Index out of bounds", .{});

            const removed = self.items[idx];
            if (idx + 1 < self.len) {
                std.mem.copyForwards(T, self.items[idx .. self.len - 1], self.items[idx + 1 .. self.len]);
            }
            self.len -= 1;
            return removed;
        }

        pub fn shuffle(self: *Self, rng: std.Random) void {
            var i = self.len;
            while (i > 1) {
                i -= 1;
                const j = rng.uintLessThan(usize, i + 1);
                std.mem.swap(T, &self.items[i], &self.items[j]);
            }
        }
    };
}

// Immutable card metadata shared by all card instances.
pub const CardDef = struct {
    card_type: CARDTYPE,
    name: []const u8,
    cost: i32,
    upgraded_cost: i32,
    needs_target: bool,
};

const MAX_DB_SIZE = 255;

// Card definition lookup table. Keys are small dense ids, so array indexing is
// faster than hashing and keeps snapshots simple.
pub const CardDatabase = struct {
    map: [MAX_DB_SIZE]CardDef,
    max_card_type: u8,
    allocator: std.mem.Allocator,

    pub fn create(allocator: std.mem.Allocator) *CardDatabase {
        const db = allocator.create(CardDatabase) catch unreachable;
        db.* = CardDatabase{
            .map = undefined,
            .max_card_type = 0,
            .allocator = allocator,
        };
        return db;
    }

    pub fn deinit(self: *CardDatabase) void {
        self.allocator.destroy(self);
    }

    pub fn get_card_def(self: *const CardDatabase, c_type: CARDTYPE) *const CardDef {
        const card_type = @intFromEnum(c_type);
        if (card_type >= self.max_card_type) {
            std.debug.print(
                "Card type {d} is out of bounds for database with max_card_type {d}\n",
                .{ card_type, self.max_card_type },
            );
            std.debug.panic("Invalid card type", .{});
        }
        return &self.map[card_type];
    }

    pub fn add_card_def(self: *CardDatabase, card_def: CardDef) void {
        const card_type_index = @intFromEnum(card_def.card_type);

        if (card_type_index >= MAX_DB_SIZE) {
            std.debug.print(
                "Card type index {d} exceeds maximum of {d}\n",
                .{ card_type_index, MAX_DB_SIZE - 1 },
            );
            std.debug.panic("Card type index out of bounds", .{});
        }
        self.map[card_type_index] = card_def;
        if (card_type_index >= self.max_card_type) {
            self.max_card_type = card_type_index + 1;
        }
        std.debug.print(
            "Add Card Def: {d} of {d}, Name: {s}\n",
            .{ card_type_index, self.max_card_type, self.map[card_type_index].name },
        );
    }
};
