const std = @import("std");
const builtin = @import("builtin");

const windows = std.os.windows;
const BOOL = windows.BOOL;
const HANDLE = windows.HANDLE;

const STD_INPUT_HANDLE: i32 = -10;

extern "kernel32" fn GetStdHandle(nStdHandle: i32) callconv(.winapi) HANDLE;
extern "kernel32" fn GetConsoleMode(hConsoleHandle: HANDLE, lpMode: *u32) callconv(.winapi) BOOL;
extern "kernel32" fn SetConsoleMode(hConsoleHandle: HANDLE, dwMode: u32) callconv(.winapi) BOOL;
extern "kernel32" fn GetEnvironmentVariableA(lpName: [*:0]const u8, lpBuffer: [*]u8, nSize: u32) callconv(.winapi) u32;

var stdout_buf: [4096]u8 = undefined;
var stdin_buf: [128]u8 = undefined;

var stdout_writer: ?std.Io.File.Writer = null;
var stdin_reader: ?std.Io.File.Reader = null;
var terminal_input_state: InputModeState = .{};
var terminal_visual_mode_active: bool = false;

fn panicVisibleModeEnabled() bool {
    if (builtin.os.tag != .windows) return false;

    var buf: [32]u8 = undefined;
    const n = GetEnvironmentVariableA("STS2S_PANIC_VISIBLE", @ptrCast(&buf), buf.len);
    if (n == 0) return false;

    // A too-long value still counts as enabled.
    if (n >= buf.len) return true;

    const value = buf[0..n];
    return value.len > 0 and !std.mem.eql(u8, value, "0");
}

pub fn initStdout(init: std.process.Init) void {
    if (stdout_writer != null) return;
    stdout_writer = std.Io.File.Writer.init(.stdout(), init.io, stdout_buf[0..]);
}

pub fn initStdin(init: std.process.Init) void {
    if (stdin_reader != null) return;
    stdin_reader = std.Io.File.Reader.init(.stdin(), init.io, stdin_buf[0..]);
}

pub fn print(comptime fmt: []const u8, args: anytype) void {
    if (stdout_writer) |*w| {
        w.interface.print(fmt, args) catch {};
        w.flush() catch {};
    }
}

pub fn beginTerminalSession(init: std.process.Init) void {
    initStdout(init);
    initStdin(init);

    enableVirtualTerminal() catch unreachable;
    if (!panicVisibleModeEnabled()) {
        enterAlternateScreen();
        disableLineWrap();
        hideCursor();
        terminal_visual_mode_active = true;
    } else {
        terminal_visual_mode_active = false;
    }

    enableRawInput(&terminal_input_state) catch unreachable;
}

pub fn endTerminalSession() void {
    restoreInputMode(&terminal_input_state);
    if (terminal_visual_mode_active) {
        reset();
        showCursor();
        enableLineWrap();
        leaveAlternateScreen();
        terminal_visual_mode_active = false;
    }
}

pub const InputModeState = struct {
    stdin_handle: ?HANDLE = null,
    previous_mode: u32 = 0,
    active: bool = false,
};

pub const ElementType = enum {
    TEXT,
    BUTTON,
    BOX,
};

pub const ScreenElement = struct {
    etype: ElementType = .TEXT,
    row: usize = 0,
    col: usize = 0,
    width: ?usize = null,
    height: ?usize = null,
    text: []const u8,
    fg: Color = .default,
    bg: Color = .default,
    action: ?u8 = null,
};

pub const ScreenElements = struct {
    elements: std.ArrayList(ScreenElement) = undefined,
    selected: usize = 0,
    allocator: std.mem.Allocator = undefined,

    max_row: usize = 0,

    pub fn init(self: *ScreenElements, allocator: std.mem.Allocator) void {
        self.allocator = allocator;
        self.elements = std.ArrayList(ScreenElement).initCapacity(self.allocator, 16) catch unreachable;
    }

    pub fn deinit(self: *ScreenElements) void {
        self.elements.deinit(self.allocator);
    }

    // get action:
    // gets a key press or sequences using stdin_reader
    // 'W' or 'w' or up arrow move left (and stay in loop)
    // 'S' or 's' or down arrow move right (and stay in loop)
    // 'Enter' or 'Return' select the current element and return its action value
    // otherwise reshow the screen and wait for another key press

    pub fn get_action(self: *ScreenElements) u8 {
        const Move = enum { none, left, right };

        while (true) {
            if (stdin_reader) |*r| {
                const key = r.interface.takeByte() catch |err| switch (err) {
                    error.EndOfStream => return 0,
                    else => unreachable,
                };
                var move: Move = .none;

                switch (key) {
                    'w', 'W', 'k', 'K' => move = .left,
                    's', 'S', 'j', 'J' => move = .right,
                    ' ', '\r', '\n' => {
                        const action = self.elements.items[self.selected].action orelse unreachable;
                        return action;
                    },
                    0x1b => {
                        const b1 = r.interface.takeByte() catch continue;
                        if (b1 == 'O') {
                            const b2 = r.interface.takeByte() catch continue;
                            move = switch (b2) {
                                'A' => .left,
                                'B' => .right,
                                else => .none,
                            };
                        } else {
                            if (b1 != '[') continue;

                            var i: usize = 0;
                            while (i < 8) : (i += 1) {
                                const b = r.interface.takeByte() catch break;
                                switch (b) {
                                    'A' => {
                                        move = .left;
                                        break;
                                    },
                                    'B' => {
                                        move = .right;
                                        break;
                                    },
                                    '0'...'9', ';' => continue,
                                    else => break,
                                }
                            }
                        }
                    },
                    0x00, 0xE0 => {
                        const scan = r.interface.takeByte() catch continue;
                        move = switch (scan) {
                            72 => .left,
                            80 => .right,
                            else => .none,
                        };
                    },
                    else => {
                        std.debug.print("Unhandled key: {d}\n", .{key});
                    },
                }

                switch (move) {
                    .left => self.selectNextLeft(),
                    .right => self.selectNextRight(),
                    .none => continue,
                }
                self.show();
            } else @panic("get_action called without init on stdin reader.");
        }
    }

    pub fn clear(self: *ScreenElements) void {
        // Keep allocated capacity and just reset the logical length.
        self.elements.items.len = 0;
        self.selected = 0;
        self.max_row = 0;
    }

    pub fn add(self: *ScreenElements, element: ScreenElement) usize {
        self.elements.append(self.allocator, element) catch unreachable;
        if (element.row > self.max_row) self.max_row = element.row;
        return self.elements.items.len - 1;
    }

    pub fn show(self: *ScreenElements) void {
        clear_screen();
        for (self.elements.items[0..self.elements.items.len], 0..) |element, idx| {
            switch (element.etype) {
                .BOX => drawBox(element.row, element.col, element.width orelse 0, element.height orelse 0),
                .TEXT => {
                    const is_selected = idx == self.selected;
                    writeAtStyled(element.row, element.col, element.text, element.fg, element.bg, is_selected, is_selected, element.width);
                },
                else => {},
            }
        }
    }

    pub fn add_box(self: *ScreenElements, row: usize, col: usize, width: usize, height: usize, fg: Color) usize {
        return self.add(ScreenElement{
            .etype = .BOX,
            .row = row,
            .col = col,
            .width = width,
            .height = height,
            .text = "",
            .fg = fg,
        });
    }

    pub fn select(self: *ScreenElements, index: usize) void {
        if (index >= self.elements.items.len) std.debug.panic("Index out of bounds", .{});
        if (self.elements.items[index].action == null) std.debug.panic("Element at index is not selectable", .{});
        self.selected = index;
    }

    // Given a row find the element that is on the smallest row greater than or equal to the given row.
    // If mutiple elements are on that row then chosse the leftmost element (smallest col).
    fn findTopLeftFromRow(self: *ScreenElements, row: usize) ?usize {
        if (self.elements.items.len == 0) std.debug.panic("No elements in ScreenElements", .{});

        var element_index_found: ?usize = null;

        for (self.elements.items[0..self.elements.items.len], 0..) |element, idx| {
            if (element.action == null) continue;
            if (element.row < row) continue;
            if (element_index_found) |best_idx| {
                const best = self.elements.items[best_idx];
                if (element.row < best.row or (element.row == best.row and element.col < best.col)) {
                    element_index_found = idx;
                }
            } else element_index_found = idx;
        }

        return element_index_found;
    }

    // Given a row search upwards from that row (inlcuding that row) to find the element that is on the largest row less than or equal to the given row.
    // If mutiple elements are on that row then choose the rightmost element (largest col).
    fn findBottomRightFromRow(self: *ScreenElements, row: usize) ?usize {
        // if (self.elements.items.len == 0)
        //     std.debug.panic("No elements in ScreenElements", .{});
        var element_index_found: ?usize = null;

        for (self.elements.items[0..self.elements.items.len], 0..) |element, idx| {
            if (element.action == null) continue;
            if (element.row > row) continue;

            if (element_index_found) |best_idx| {
                const best = self.elements.items[best_idx];
                if (element.row > best.row or (element.row == best.row and element.col > best.col)) {
                    element_index_found = idx;
                }
            } else {
                element_index_found = idx;
            }
        }

        return element_index_found;
    }

    fn findTopLeft(self: *ScreenElements) usize {
        if (self.elements.items.len == 0) std.debug.panic("No elements in ScreenElements", .{});
        if (self.elements.items.len == 1) return 0;
        const element_index_found = self.findTopLeftFromRow(0) orelse std.debug.panic("No elements found", .{});

        return element_index_found;
    }

    // Based on the current selected element, find the next element, on the same row to the right having the smallerst column
    // that is larger thand the current elelements col.
    pub fn findNextRightStrict(self: *ScreenElements) ?usize {
        if (self.elements.items.len == 0) std.debug.panic("No elements in ScreenElements", .{});
        const current_element = self.elements.items[self.selected];
        var next_index: ?usize = null;

        for (self.elements.items[0..self.elements.items.len], 0..) |element, idx| {
            if (element.action == null) continue;
            if (element.row != current_element.row) continue;
            if (element.col <= current_element.col) continue;
            if (next_index) |best_idx| {
                const best = self.elements.items[best_idx];
                if (element.col > current_element.col and element.col < best.col) {
                    next_index = idx;
                }
            } else next_index = idx;
        }
        return next_index;
    }

    // Based on the current selected element, find the next element.
    // if strict find an element strictly to the right on the same row.
    // if not strict, find the next element on the same row or the next row, then check rows below, then jump back to top left.
    pub fn findNextRight(self: *ScreenElements) usize {
        if (self.elements.items.len == 0) std.debug.panic("No elements in ScreenElements", .{});

        const current_element = self.elements.items[self.selected];
        var next_index: ?usize = self.findNextRightStrict();
        if (next_index) |idx| return idx;
        next_index = self.findTopLeftFromRow(current_element.row + 1);
        if (next_index) |idx| return idx;
        next_index = self.findTopLeftFromRow(0);
        if (next_index) |idx| return idx;
        std.debug.panic("No next element found", .{});
    }

    // Find the closest element to the left of the current selected element on the same row.
    // If no element is found on the same row, return null.
    pub fn findNextLeftStrict(self: *ScreenElements) ?usize {
        if (self.elements.items.len == 0) std.debug.panic("No elements in ScreenElements", .{});
        const current_element = self.elements.items[self.selected];
        var next_index: ?usize = null;

        for (self.elements.items[0..self.elements.items.len], 0..) |element, idx| {
            if (element.action == null) continue;
            if (element.row != current_element.row) continue;
            if (element.col >= current_element.col) continue;
            if (next_index) |best_idx| {
                const best = self.elements.items[best_idx];
                if (element.col < current_element.col and element.col > best.col) {
                    next_index = idx;
                }
            } else next_index = idx;
        }
        return next_index;
    }

    pub fn findNextLeft(self: *ScreenElements) usize {
        if (self.elements.items.len == 0) @panic("No elements in ScreenElements");

        const current_element = self.elements.items[self.selected];
        var next_index: ?usize = self.findNextLeftStrict();
        if (next_index) |idx| return idx;
        if (current_element.row > 0) {
            next_index = self.findBottomRightFromRow(current_element.row - 1);
            if (next_index) |idx| return idx;
        }

        const idx = self.findBottomRightFromRow(self.max_row);
        if (idx) |i| return i else std.debug.panic("No next element found", .{});
    }

    pub fn selectNextLeft(self: *ScreenElements) void {
        self.select(self.findNextLeft());
    }

    pub fn selectNextRight(self: *ScreenElements) void {
        self.select(self.findNextRight());
    }
};

pub const Color = enum(i32) {
    default = -1,
    black = 30,
    red = 31,
    green = 32,
    yellow = 33,
    blue = 34,
    magenta = 35,
    cyan = 36,
    white = 37,
    bright_black = 90,
    bright_red = 91,
    bright_green = 92,
    bright_yellow = 93,
    bright_blue = 94,
    bright_magenta = 95,
    bright_cyan = 96,
    bright_white = 97,
};

pub fn enableVirtualTerminal() !void {
    // VS Code's integrated terminal and modern Windows Terminal already support ANSI.
    // Keep this hook so platform-specific setup can be added later without changing callers.
    if (builtin.os.tag == .windows) {
        return;
    }
}

pub fn enableRawInput(state: *InputModeState) !void {
    if (builtin.os.tag != .windows) return;

    const handle = GetStdHandle(STD_INPUT_HANDLE);
    if (handle == windows.INVALID_HANDLE_VALUE) return;

    var mode: u32 = 0;
    if (!GetConsoleMode(handle, &mode).toBool()) return;

    state.stdin_handle = handle;
    state.previous_mode = mode;

    const ENABLE_ECHO_INPUT: u32 = 0x0004;
    const ENABLE_LINE_INPUT: u32 = 0x0002;
    const ENABLE_PROCESSED_INPUT: u32 = 0x0001;
    const ENABLE_VIRTUAL_TERMINAL_INPUT: u32 = 0x0200;

    const new_mode = (mode & ~ENABLE_ECHO_INPUT & ~ENABLE_LINE_INPUT & ~ENABLE_PROCESSED_INPUT) |
        ENABLE_VIRTUAL_TERMINAL_INPUT;
    if (SetConsoleMode(handle, new_mode).toBool()) {
        state.active = true;
    }
}

pub fn restoreInputMode(state: *InputModeState) void {
    if (builtin.os.tag != .windows) return;
    if (!state.active) return;
    if (state.stdin_handle) |handle| {
        _ = SetConsoleMode(handle, state.previous_mode);
    }
    state.active = false;
}

pub fn clear_screen() void {
    print("\x1b[2J\x1b[H", .{});
}

pub fn reset() void {
    print("\x1b[0m", .{});
}

pub fn hideCursor() void {
    print("\x1b[?25l", .{});
}

pub fn showCursor() void {
    print("\x1b[?25h", .{});
}

pub fn enterAlternateScreen() void {
    print("\x1b[?1049h", .{});
}

pub fn leaveAlternateScreen() void {
    print("\x1b[?1049l", .{});
}

pub fn disableLineWrap() void {
    print("\x1b[?7l", .{});
}

pub fn enableLineWrap() void {
    print("\x1b[?7h", .{});
}

pub fn moveTo(row: usize, col: usize) void {
    print("\x1b[{d};{d}H", .{ row, col });
}

fn applyStyle(
    fg: Color,
    bg: Color,
    bold: bool,
    reverse: bool,
) void {
    if (bold) print("\x1b[1m", .{});
    if (reverse) print("\x1b[7m", .{});

    if (fg != .default) {
        print("\x1b[{d}m", .{@intFromEnum(fg)});
    }

    if (bg != .default) {
        const bg_code = @intFromEnum(bg) + 10;
        print("\x1b[{d}m", .{bg_code});
    }
}

pub fn writeAtStyled(
    row: usize,
    col: usize,
    text: []const u8,
    fg: Color,
    bg: Color,
    bold: bool,
    reverse: bool,
    width: ?usize,
) void {
    moveTo(row, col);
    reset();
    applyStyle(fg, bg, bold, reverse);

    if (width) |w| {
        const slice = if (text.len > w) text[0..w] else text;
        print("{[value]s: <[width]}", .{ .value = slice, .width = w });
    } else {
        print("{s}", .{text});
    }

    reset();
}

pub fn drawBox(
    top: usize,
    left: usize,
    width: usize,
    height: usize,
) void {
    if (width < 2 or height < 2) return;

    // CP437 single-byte box drawing chars keep width math 1 byte = 1 cell.
    const top_left: u8 = 218;
    const top_right: u8 = 191;
    const bottom_left: u8 = 192;
    const bottom_right: u8 = 217;
    const horizontal: u8 = 196;
    const vertical: u8 = 179;

    moveTo(top, left);
    print("{c}", .{top_left});
    for (1..(width - 1)) |_| {
        print("{c}", .{horizontal});
    }
    print("{c}", .{top_right});

    for ((top + 1)..(top + height - 1)) |row| {
        moveTo(row, left);
        print("{c}", .{vertical});
        moveTo(row, left + width - 1);
        print("{c}", .{vertical});
    }

    moveTo(top + height - 1, left);
    print("{c}", .{bottom_left});
    for (1..(width - 1)) |_| {
        print("{c}", .{horizontal});
    }
    print("{c}", .{bottom_right});
}
