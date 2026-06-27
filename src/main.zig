const std = @import("std");
const game = @import("game.zig");
const card_defs = @import("card_defs.zig");
const screen = @import("screen.zig");
const game_ui = @import("game_ui.zig");
const enemies = @import("enemies.zig");

pub fn main(init: std.process.Init) !void {
    const allocator = std.heap.page_allocator;
    screen.beginTerminalSession(init);
    defer screen.endTerminalSession();

    var screen_elements = screen.ScreenElements{};
    screen_elements.init(allocator);
    defer screen_elements.deinit();
  
    const db = card_defs.create_database(allocator);
    defer db.deinit();

    var game_state: game.GameState = undefined;
    game_state.init(123456789, db);
    game.ironclad_start_deck(&game_state);
    game_state.spawn_enemy(enemies.ENEMY_TYPE.LEAF_SLIME);

    var gui = game_ui.GameUI.create(&screen_elements, &game_state);
    gui.resetTempStrings();
    gui.build_ui();

    while (true) {
        
        screen_elements.show();
        screen.reset();

        const action = screen_elements.get_action();
        if (action == 0) break;
    }

    screen.writeAtStyled(1, 1, "Exited terminal demo.", .bright_black, .default, false, false, null);
    screen.moveTo(2, 1);
}
