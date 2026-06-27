// test string print formatters
const std = @import("std");
// main

pub fn main() !void {
    
    const c:u8 = 195;
    const s = "├";
    std.debug.print("[{c}] [{s}]\n", .{c,s});    

}