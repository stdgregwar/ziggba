//! gba-asset-converter: converts image files to GBA-ready binary formats.
//!
//! Subcommands:
//!   tiles-4bpp   Convert image to 4bpp tile data (8x8 pixel tiles)
//!   tiles-8bpp   Convert image to 8bpp tile data (8x8 pixel tiles)
//!   bitmap-8bpp  Convert image(s) to 8bpp bitmap data (palette-indexed)
//!   bitmap-16bpp Convert image to 16bpp bitmap data (RGB555)
//!   font         Convert font image to ZigGBA font binary

const std = @import("std");
const zigimg = @import("zigimg");

// ---------------------------------------------------------------------------
// GBA color and tile types (replicated from src/gba/ to keep tool self-contained)
// ---------------------------------------------------------------------------

/// 16-bit GBA color (RGB555).
const ColorRgb555 = packed struct(u16) {
    r: u5 = 0,
    g: u5 = 0,
    b: u5 = 0,
    _: u1 = 0,

    fn fromRgba32(c: ColorRgba32) ColorRgb555 {
        return .{
            .r = @intCast(c.r >> 3),
            .g = @intCast(c.g >> 3),
            .b = @intCast(c.b >> 3),
        };
    }
};

/// 4bpp GBA tile (8x8 pixels, 32 bytes). Two pixels per byte (low=left, high=right).
const Tile4Bpp = struct {
    data: [32]u8 = .{0} ** 32,

    fn setPixel(self: *Tile4Bpp, x: u3, y: u3, color: u4) void {
        const i: u8 = x + (@as(u8, y) << 3);
        const i_half = i >> 1;
        if ((x & 1) == 0) {
            self.data[i_half] = (self.data[i_half] & 0xf0) | color;
        } else {
            self.data[i_half] = (self.data[i_half] & 0x0f) | (@as(u8, color) << 4);
        }
    }
};

/// 8bpp GBA tile (8x8 pixels, 64 bytes). One byte per pixel.
const Tile8Bpp = struct {
    data: [64]u8 = .{0} ** 64,

    fn setPixel(self: *Tile8Bpp, x: u3, y: u3, color: u8) void {
        self.data[x + (@as(usize, y) << 3)] = color;
    }
};

// ---------------------------------------------------------------------------
// Color helpers
// ---------------------------------------------------------------------------

/// 32-bit RGBA color (matches src/build/color.zig).
const ColorRgba32 = packed struct(u32) {
    r: u8,
    g: u8,
    b: u8,
    a: u8,

    const transparent: ColorRgba32 = .{ .r = 0, .g = 0, .b = 0, .a = 0 };
};

/// Read RGBA32 color from a zigimg pixel union at a given index.
fn getPixelRgba32(pixels: zigimg.color.PixelStorage, index: usize) ColorRgba32 {
    return switch (pixels) {
        .invalid => .transparent,
        .indexed1 => |px| @bitCast(px.palette[px.indices[index]]),
        .indexed2 => |px| @bitCast(px.palette[px.indices[index]]),
        .indexed4 => |px| @bitCast(px.palette[px.indices[index]]),
        .indexed8 => |px| @bitCast(px.palette[px.indices[index]]),
        .indexed16 => |px| @bitCast(px.palette[px.indices[index]]),
        .grayscale1 => |px| blk: {
            const i: u8 = if (px[index].value == 0) 0 else 0xff;
            break :blk .{ .r = i, .g = i, .b = i, .a = 0xff };
        },
        .grayscale2 => |px| blk: {
            const t = [4]u8{ 0x00, 0x55, 0xaa, 0xff };
            const i = t[px[index].value];
            break :blk .{ .r = i, .g = i, .b = i, .a = 0xff };
        },
        .grayscale4 => |px| blk: {
            const i = (@as(u8, px[index].value) << 4) | px[index].value;
            break :blk .{ .r = i, .g = i, .b = i, .a = 0xff };
        },
        .grayscale8 => |px| blk: {
            const i = px[index].value;
            break :blk .{ .r = i, .g = i, .b = i, .a = 0xff };
        },
        .grayscale8Alpha => |px| blk: {
            const i = px[index].value;
            break :blk .{ .r = i, .g = i, .b = i, .a = px[index].alpha };
        },
        .grayscale16 => |px| blk: {
            const i: u8 = @truncate(px[index].value);
            break :blk .{ .r = i, .g = i, .b = i, .a = 0xff };
        },
        .grayscale16Alpha => |px| blk: {
            const i: u8 = @truncate(px[index].value);
            break :blk .{ .r = i, .g = i, .b = i, .a = @truncate(px[index].alpha) };
        },
        .rgb24 => |px| .{ .r = px[index].r, .g = px[index].g, .b = px[index].b, .a = 0xff },
        .rgba32 => |px| .{ .r = px[index].r, .g = px[index].g, .b = px[index].b, .a = px[index].a },
        .rgb332 => |px| .{ .r = px[index].r, .g = px[index].g, .b = px[index].b, .a = 0xff },
        .rgb565 => |px| .{ .r = px[index].r, .g = px[index].g, .b = px[index].b, .a = 0xff },
        .rgb555 => |px| .{ .r = px[index].r, .g = px[index].g, .b = px[index].b, .a = 0xff },
        .bgr555 => |px| .{ .r = px[index].r, .g = px[index].g, .b = px[index].b, .a = 0xff },
        .bgr24 => |px| .{ .r = px[index].r, .g = px[index].g, .b = px[index].b, .a = 0xff },
        .bgra32 => |px| .{ .r = px[index].r, .g = px[index].g, .b = px[index].b, .a = px[index].a },
        .rgb48 => |px| .{ .r = @truncate(px[index].r), .g = @truncate(px[index].g), .b = @truncate(px[index].b), .a = 0xff },
        .rgba64 => |px| .{ .r = @truncate(px[index].r), .g = @truncate(px[index].g), .b = @truncate(px[index].b), .a = @truncate(px[index].a) },
        .float32 => |px| .{
            .r = @intFromFloat(@round(px[index].r * 255)),
            .g = @intFromFloat(@round(px[index].g * 255)),
            .b = @intFromFloat(@round(px[index].b * 255)),
            .a = @intFromFloat(@round(px[index].a * 255)),
        },
        .sega_grb333 => |px| .{ .r = px[index].r, .g = px[index].g, .b = px[index].b, .a = 0xff },
        .sega_bgr333 => |px| .{ .r = px[index].r, .g = px[index].g, .b = px[index].b, .a = 0xff },
    };
}

fn colorDistance(a: ColorRgba32, b: ColorRgba32) i32 {
    const dr = @as(i32, a.r) - @as(i32, b.r);
    const dg = @as(i32, a.g) - @as(i32, b.g);
    const db = @as(i32, a.b) - @as(i32, b.b);
    return dr * dr + dg * dg + db * db;
}

fn nearestColorIndex(color: ColorRgba32, palette: []const ColorRgba32) u8 {
    var best_i: u8 = 1;
    var best_dist = colorDistance(color, palette[1]);
    for (2..palette.len) |i| {
        const d = colorDistance(color, palette[i]);
        if (d < best_dist) {
            best_dist = d;
            best_i = @intCast(i);
        }
    }
    return best_i;
}

// ---------------------------------------------------------------------------
// Palettizer
// ---------------------------------------------------------------------------

const PalettizerTag = enum { nearest, naive };

const Palettizer = union(PalettizerTag) {
    nearest: NearestPalettizer,
    naive: NaivePalettizer,

    fn getIndex(self: *Palettizer, color: ColorRgba32) u8 {
        if (color.a < 0xff) return 0;
        return switch (self.*) {
            .nearest => |*p| p.getIndex(color),
            .naive => |*p| p.getIndex(color),
        };
    }

    fn palette(self: *const Palettizer) []const ColorRgba32 {
        return switch (self.*) {
            .nearest => |*p| p.colors,
            .naive => |*p| p.colors[0..p.count],
        };
    }
};

const NearestPalettizer = struct {
    colors: []const ColorRgba32,

    fn getIndex(self: *const NearestPalettizer, color: ColorRgba32) u8 {
        return nearestColorIndex(color, self.colors);
    }
};

const NaivePalettizer = struct {
    colors: []ColorRgba32,
    count: usize = 1,

    fn getIndex(self: *NaivePalettizer, color: ColorRgba32) u8 {
        // Check for exact match first
        for (1..self.count) |i| {
            if (colorDistance(color, self.colors[i]) == 0) return @intCast(i);
        }
        // Add new color if room
        if (self.count < self.colors.len) {
            self.colors[self.count] = color;
            defer self.count += 1;
            return @intCast(self.count);
        }
        // Fall back to nearest
        return nearestColorIndex(color, self.colors[0..self.count]);
    }
};

// ---------------------------------------------------------------------------
// Image loading helper
// ---------------------------------------------------------------------------

const LoadedImage = struct {
    img: zigimg.Image,
    allocator: std.mem.Allocator,

    fn load(allocator: std.mem.Allocator, path: []const u8) !LoadedImage {
        var read_buf: [4 * 1024]u8 = undefined;
        const img = try zigimg.Image.fromFilePath(allocator, path, &read_buf);
        return .{ .img = img, .allocator = allocator };
    }

    fn deinit(self: *LoadedImage) void {
        self.img.deinit(self.allocator);
    }

    fn width(self: LoadedImage) usize {
        return self.img.width;
    }

    fn height(self: LoadedImage) usize {
        return self.img.height;
    }

    fn getPixel(self: LoadedImage, x: usize, y: usize) ColorRgba32 {
        return getPixelRgba32(self.img.pixels, x + y * self.img.width);
    }
};

// ---------------------------------------------------------------------------
// Conversions
// ---------------------------------------------------------------------------

fn convertTiles4Bpp(
    allocator: std.mem.Allocator,
    image: LoadedImage,
    palettizer: *Palettizer,
    allow_empty: bool,
) ![]Tile4Bpp {
    const w = image.width();
    const h = image.height();
    if (w == 0 or h == 0) {
        if (allow_empty) return &.{};
        return error.EmptyImage;
    }
    if ((w & 7) != 0 or (h & 7) != 0) return error.UnexpectedImageSize;
    const tile_cols = w >> 3;
    const tile_count = tile_cols * (h >> 3);
    if (tile_count > 65535) return error.ImageTooLarge;
    const tiles = try allocator.alloc(Tile4Bpp, tile_count);
    @memset(tiles, .{});
    for (0..tile_count) |ti| {
        for (0..8) |ty| {
            for (0..8) |tx| {
                const ix = (ti % tile_cols) * 8 + tx;
                const iy = (ti / tile_cols) * 8 + ty;
                const idx = palettizer.getIndex(image.getPixel(ix, iy));
                if (idx >= 16) return error.UnexpectedPaletteIndex;
                tiles[ti].setPixel(@intCast(tx), @intCast(ty), @intCast(idx));
            }
        }
    }
    return tiles;
}

fn convertTiles8Bpp(
    allocator: std.mem.Allocator,
    image: LoadedImage,
    palettizer: *Palettizer,
    allow_empty: bool,
) ![]Tile8Bpp {
    const w = image.width();
    const h = image.height();
    if (w == 0 or h == 0) {
        if (allow_empty) return &.{};
        return error.EmptyImage;
    }
    if ((w & 7) != 0 or (h & 7) != 0) return error.UnexpectedImageSize;
    const tile_cols = w >> 3;
    const tile_count = tile_cols * (h >> 3);
    if (tile_count > 65535) return error.ImageTooLarge;
    const tiles = try allocator.alloc(Tile8Bpp, tile_count);
    @memset(tiles, .{});
    for (0..tile_count) |ti| {
        for (0..8) |ty| {
            for (0..8) |tx| {
                const ix = (ti % tile_cols) * 8 + tx;
                const iy = (ti / tile_cols) * 8 + ty;
                const idx = palettizer.getIndex(image.getPixel(ix, iy));
                tiles[ti].setPixel(@intCast(tx), @intCast(ty), idx);
            }
        }
    }
    return tiles;
}

fn convertBitmap8Bpp(
    allocator: std.mem.Allocator,
    image: LoadedImage,
    palettizer: *Palettizer,
    rect: ?[4]usize,
    allow_empty: bool,
) ![]u8 {
    const rx: usize = if (rect) |r| r[0] else 0;
    const ry: usize = if (rect) |r| r[1] else 0;
    const rw: usize = if (rect) |r| r[2] else image.width();
    const rh: usize = if (rect) |r| r[3] else image.height();
    if (rw == 0 or rh == 0) {
        if (allow_empty) return try allocator.alloc(u8, 0);
        return error.EmptyImage;
    }
    const data = try allocator.alloc(u8, rw * rh);
    for (0..rh) |py| {
        for (0..rw) |px| {
            data[px + py * rw] = palettizer.getIndex(image.getPixel(rx + px, ry + py));
        }
    }
    return data;
}

fn convertBitmap16Bpp(
    allocator: std.mem.Allocator,
    image: LoadedImage,
    rect: ?[4]usize,
    allow_empty: bool,
) ![]ColorRgb555 {
    const rx: usize = if (rect) |r| r[0] else 0;
    const ry: usize = if (rect) |r| r[1] else 0;
    const rw: usize = if (rect) |r| r[2] else image.width();
    const rh: usize = if (rect) |r| r[3] else image.height();
    if (rw == 0 or rh == 0) {
        if (allow_empty) return try allocator.alloc(ColorRgb555, 0);
        return error.EmptyImage;
    }
    const data = try allocator.alloc(ColorRgb555, rw * rh);
    for (0..rh) |py| {
        for (0..rw) |px| {
            data[px + py * rw] = ColorRgb555.fromRgba32(image.getPixel(rx + px, ry + py));
        }
    }
    return data;
}

fn convertFont(
    allocator: std.mem.Allocator,
    image: LoadedImage,
    grid_w: usize,
    grid_h: usize,
    rect_x: usize,
    rect_y: usize,
    rect_w: usize,
    rect_h: usize,
) ![]u8 {
    const grid_cols = rect_w / grid_w;
    const grid_rows = rect_h / grid_h;
    const glyph_count = grid_cols * grid_rows;

    // Determine if a pixel is "set" (dark, non-transparent).
    const isSet = struct {
        fn f(img: LoadedImage, px: usize, py: usize) bool {
            const c = img.getPixel(px, py);
            if (c.a < 0x80) return false;
            return c.r < 0x80 or c.g < 0x80 or c.b < 0x80;
        }
    }.f;

    // Build glyph headers and bitmap data.
    var headers = std.ArrayList(u8){};
    defer headers.deinit(allocator);
    var bitmaps = std.ArrayList(u8){};
    defer bitmaps.deinit(allocator);

    const headers_len = glyph_count * 4;

    for (0..grid_rows) |row| {
        for (0..grid_cols) |col| {
            const gx = rect_x + col * grid_w;
            const gy = rect_y + row * grid_h;

            // Find tight bounds within the grid cell.
            var x_min: usize = gx + grid_w;
            var x_max: usize = gx;
            var y_min: usize = gy + grid_h;
            var y_max: usize = gy;
            for (gy..gy + grid_h) |py| {
                for (gx..gx + grid_w) |px| {
                    if (isSet(image, px, py)) {
                        if (px < x_min) x_min = px;
                        if (px + 1 > x_max) x_max = px + 1;
                        if (py < y_min) y_min = py;
                        if (py + 1 > y_max) y_max = py + 1;
                    }
                }
            }

            // Blank glyph.
            if (x_min >= x_max or y_min >= y_max) {
                try headers.append(allocator, 0);
                try headers.append(allocator, 0);
                try headers.append(allocator, 0);
                try headers.append(allocator, 0);
                continue;
            }

            const width = x_max - x_min;
            const height = y_max - y_min;
            const y_offset = y_min - gy;
            const offset = bitmaps.items.len + headers_len;
            const wide = width > 8;

            // Write bitmap rows.
            for (y_min..y_max) |py| {
                var bits: u16 = 0;
                for (x_min..x_max) |px| {
                    if (isSet(image, px, py)) {
                        bits |= @as(u16, 1) << @intCast(px - x_min);
                    }
                }
                if (wide) {
                    try bitmaps.append(allocator, @intCast(bits & 0xff));
                    try bitmaps.append(allocator, @intCast((bits >> 8) & 0xff));
                } else {
                    try bitmaps.append(allocator, @intCast(bits & 0xff));
                }
            }

            // Write header: [width/height packed, y_offset, offset_lo, offset_hi]
            try headers.append(allocator, @intCast((width & 0xf) | ((height & 0xf) << 4)));
            try headers.append(allocator, @intCast(y_offset & 0xf));
            try headers.append(allocator, @intCast(offset & 0xff));
            try headers.append(allocator, @intCast((offset >> 8) & 0xff));
        }
    }

    try headers.appendSlice(allocator, bitmaps.items);
    return headers.toOwnedSlice(allocator);
}

fn savePalette(palette: []const ColorRgba32, path: []const u8) !void {
    var file = try std.fs.cwd().createFile(path, .{});
    defer file.close();
    for (palette) |color| {
        const gba_color = ColorRgb555.fromRgba32(color);
        const bytes: [2]u8 = @bitCast(gba_color);
        try file.writeAll(&bytes);
    }
}

// ---------------------------------------------------------------------------
// Arg parsing helpers
// ---------------------------------------------------------------------------

fn parseRect(s: []const u8) ![4]usize {
    var it = std.mem.splitScalar(u8, s, ',');
    const x = try std.fmt.parseInt(usize, it.next() orelse return error.BadRect, 10);
    const y = try std.fmt.parseInt(usize, it.next() orelse return error.BadRect, 10);
    const w = try std.fmt.parseInt(usize, it.next() orelse return error.BadRect, 10);
    const h = try std.fmt.parseInt(usize, it.next() orelse return error.BadRect, 10);
    return .{ x, y, w, h };
}

fn parseGridSize(s: []const u8) ![2]usize {
    var it = std.mem.splitScalar(u8, s, ',');
    const w = try std.fmt.parseInt(usize, it.next() orelse return error.BadSize, 10);
    const h = try std.fmt.parseInt(usize, it.next() orelse return error.BadSize, 10);
    return .{ w, h };
}

/// Parse comma-separated RRGGBB hex color list into a slice of ColorRgba32.
fn parseColors(allocator: std.mem.Allocator, s: []const u8) ![]ColorRgba32 {
    var list = std.ArrayList(ColorRgba32){};
    var it = std.mem.splitScalar(u8, s, ',');
    while (it.next()) |hex| {
        const v = try std.fmt.parseInt(u24, hex, 16);
        try list.append(allocator, ColorRgba32{
            .r = @intCast((v >> 16) & 0xff),
            .g = @intCast((v >> 8) & 0xff),
            .b = @intCast(v & 0xff),
            .a = 0xff,
        });
    }
    return list.toOwnedSlice(allocator);
}

// ---------------------------------------------------------------------------
// Main
// ---------------------------------------------------------------------------

pub fn main() !void {
    var gpa = std.heap.GeneralPurposeAllocator(.{}){};
    defer _ = gpa.deinit();
    const allocator = gpa.allocator();

    const args = try std.process.argsAlloc(allocator);
    defer std.process.argsFree(allocator, args);

    if (args.len < 2) return usage();
    const subcmd = args[1];

    if (std.mem.eql(u8, subcmd, "tiles-4bpp")) {
        try cmdTiles(allocator, args[2..], 4);
    } else if (std.mem.eql(u8, subcmd, "tiles-8bpp")) {
        try cmdTiles(allocator, args[2..], 8);
    } else if (std.mem.eql(u8, subcmd, "bitmap-8bpp")) {
        try cmdBitmap8Bpp(allocator, args[2..]);
    } else if (std.mem.eql(u8, subcmd, "bitmap-16bpp")) {
        try cmdBitmap16Bpp(allocator, args[2..]);
    } else if (std.mem.eql(u8, subcmd, "font")) {
        try cmdFont(allocator, args[2..]);
    } else {
        return usage();
    }
}

fn usage() void {
    std.debug.print(
        \\Usage: gba-asset-converter <subcommand> [options]
        \\
        \\Subcommands:
        \\  tiles-4bpp   --in IMG --out TILES.bin --palettizer (nearest --colors RRGGBB,... | naive [--max-colors N] [--palette-out PAL.bin]) [--allow-empty]
        \\  tiles-8bpp   --in IMG --out TILES.bin --palettizer (nearest --colors RRGGBB,... | naive [--max-colors N] [--palette-out PAL.bin]) [--allow-empty]
        \\  bitmap-8bpp  [--in IMG --out BMP.bin]... --palettizer (nearest --colors RRGGBB,... | naive [--max-colors N] [--palette-out PAL.bin]) [--allow-empty] [--rect x,y,w,h]
        \\  bitmap-16bpp --in IMG --out BMP.bin [--allow-empty] [--rect x,y,w,h]
        \\  font         --in IMG --out FONT.bin --grid-size w,h --rect x,y,w,h
        \\
    , .{});
}

fn cmdTiles(allocator: std.mem.Allocator, raw_args: []const []const u8, bpp: u8) !void {
    var in_path: ?[]const u8 = null;
    var out_path: ?[]const u8 = null;
    var allow_empty = false;
    var palettizer_type: ?[]const u8 = null;
    var palette_colors_str: ?[]const u8 = null;
    var max_colors: u16 = 256;
    var palette_out_path: ?[]const u8 = null;

    var i: usize = 0;
    while (i < raw_args.len) : (i += 1) {
        const arg = raw_args[i];
        if (std.mem.eql(u8, arg, "--in")) {
            i += 1;
            in_path = raw_args[i];
        } else if (std.mem.eql(u8, arg, "--out")) {
            i += 1;
            out_path = raw_args[i];
        } else if (std.mem.eql(u8, arg, "--palettizer")) {
            i += 1;
            palettizer_type = raw_args[i];
        } else if (std.mem.eql(u8, arg, "--colors")) {
            i += 1;
            palette_colors_str = raw_args[i];
        } else if (std.mem.eql(u8, arg, "--max-colors")) {
            i += 1;
            max_colors = try std.fmt.parseInt(u16, raw_args[i], 10);
        } else if (std.mem.eql(u8, arg, "--palette-out")) {
            i += 1;
            palette_out_path = raw_args[i];
        } else if (std.mem.eql(u8, arg, "--allow-empty")) {
            allow_empty = true;
        }
    }

    const image_path = in_path orelse return error.MissingInput;
    const output_path = out_path orelse return error.MissingOutput;

    var pal = try buildPalettizer(allocator, palettizer_type, palette_colors_str, max_colors);

    var image = try LoadedImage.load(allocator, image_path);
    defer image.deinit();

    var file = try std.fs.cwd().createFile(output_path, .{});
    defer file.close();

    if (bpp == 4) {
        const tiles = try convertTiles4Bpp(allocator, image, &pal, allow_empty);
        defer allocator.free(tiles);
        try file.writeAll(std.mem.sliceAsBytes(tiles));
    } else {
        const tiles = try convertTiles8Bpp(allocator, image, &pal, allow_empty);
        defer allocator.free(tiles);
        try file.writeAll(std.mem.sliceAsBytes(tiles));
    }

    if (palette_out_path) |ppath| {
        try savePalette(pal.palette(), ppath);
    }
}

fn cmdBitmap8Bpp(allocator: std.mem.Allocator, raw_args: []const []const u8) !void {
    var inputs = std.ArrayList([]const u8){};
    defer inputs.deinit(allocator);
    var outputs = std.ArrayList([]const u8){};
    defer outputs.deinit(allocator);
    var allow_empty = false;
    var palettizer_type: ?[]const u8 = null;
    var palette_colors_str: ?[]const u8 = null;
    var max_colors: u16 = 256;
    var palette_out_path: ?[]const u8 = null;
    var rect: ?[4]usize = null;

    var i: usize = 0;
    while (i < raw_args.len) : (i += 1) {
        const arg = raw_args[i];
        if (std.mem.eql(u8, arg, "--in")) {
            i += 1;
            try inputs.append(allocator, raw_args[i]);
        } else if (std.mem.eql(u8, arg, "--out")) {
            i += 1;
            try outputs.append(allocator, raw_args[i]);
        } else if (std.mem.eql(u8, arg, "--palettizer")) {
            i += 1;
            palettizer_type = raw_args[i];
        } else if (std.mem.eql(u8, arg, "--colors")) {
            i += 1;
            palette_colors_str = raw_args[i];
        } else if (std.mem.eql(u8, arg, "--max-colors")) {
            i += 1;
            max_colors = try std.fmt.parseInt(u16, raw_args[i], 10);
        } else if (std.mem.eql(u8, arg, "--palette-out")) {
            i += 1;
            palette_out_path = raw_args[i];
        } else if (std.mem.eql(u8, arg, "--allow-empty")) {
            allow_empty = true;
        } else if (std.mem.eql(u8, arg, "--rect")) {
            i += 1;
            rect = try parseRect(raw_args[i]);
        }
    }

    if (inputs.items.len == 0) return error.MissingInput;
    if (inputs.items.len != outputs.items.len) return error.InputOutputMismatch;

    var pal = try buildPalettizer(allocator, palettizer_type, palette_colors_str, max_colors);

    for (inputs.items, outputs.items) |image_path, output_path| {
        var image = try LoadedImage.load(allocator, image_path);
        defer image.deinit();

        const data = try convertBitmap8Bpp(allocator, image, &pal, rect, allow_empty);
        defer allocator.free(data);

        var file = try std.fs.cwd().createFile(output_path, .{});
        defer file.close();
        try file.writeAll(data);
    }

    if (palette_out_path) |ppath| {
        try savePalette(pal.palette(), ppath);
    }
}

fn cmdBitmap16Bpp(allocator: std.mem.Allocator, raw_args: []const []const u8) !void {
    var in_path: ?[]const u8 = null;
    var out_path: ?[]const u8 = null;
    var allow_empty = false;
    var rect: ?[4]usize = null;

    var i: usize = 0;
    while (i < raw_args.len) : (i += 1) {
        const arg = raw_args[i];
        if (std.mem.eql(u8, arg, "--in")) {
            i += 1;
            in_path = raw_args[i];
        } else if (std.mem.eql(u8, arg, "--out")) {
            i += 1;
            out_path = raw_args[i];
        } else if (std.mem.eql(u8, arg, "--allow-empty")) {
            allow_empty = true;
        } else if (std.mem.eql(u8, arg, "--rect")) {
            i += 1;
            rect = try parseRect(raw_args[i]);
        }
    }

    const image_path = in_path orelse return error.MissingInput;
    const output_path = out_path orelse return error.MissingOutput;

    var image = try LoadedImage.load(allocator, image_path);
    defer image.deinit();

    const data = try convertBitmap16Bpp(allocator, image, rect, allow_empty);
    defer allocator.free(data);

    var file = try std.fs.cwd().createFile(output_path, .{});
    defer file.close();
    try file.writeAll(std.mem.sliceAsBytes(data));
}

fn cmdFont(allocator: std.mem.Allocator, raw_args: []const []const u8) !void {
    var in_path: ?[]const u8 = null;
    var out_path: ?[]const u8 = null;
    var grid_size: ?[2]usize = null;
    var rect: ?[4]usize = null;

    var i: usize = 0;
    while (i < raw_args.len) : (i += 1) {
        const arg = raw_args[i];
        if (std.mem.eql(u8, arg, "--in")) {
            i += 1;
            in_path = raw_args[i];
        } else if (std.mem.eql(u8, arg, "--out")) {
            i += 1;
            out_path = raw_args[i];
        } else if (std.mem.eql(u8, arg, "--grid-size")) {
            i += 1;
            grid_size = try parseGridSize(raw_args[i]);
        } else if (std.mem.eql(u8, arg, "--rect")) {
            i += 1;
            rect = try parseRect(raw_args[i]);
        }
    }

    const image_path = in_path orelse return error.MissingInput;
    const output_path = out_path orelse return error.MissingOutput;
    const gs = grid_size orelse return error.MissingGridSize;
    const r = rect orelse return error.MissingRect;

    var image = try LoadedImage.load(allocator, image_path);
    defer image.deinit();

    const data = try convertFont(allocator, image, gs[0], gs[1], r[0], r[1], r[2], r[3]);
    defer allocator.free(data);

    var file = try std.fs.cwd().createFile(output_path, .{});
    defer file.close();
    try file.writeAll(data);
}

fn buildPalettizer(
    allocator: std.mem.Allocator,
    palettizer_type: ?[]const u8,
    colors_str: ?[]const u8,
    max_colors: u16,
) !Palettizer {
    const ptype = palettizer_type orelse "naive";
    if (std.mem.eql(u8, ptype, "nearest")) {
        const colors = try parseColors(allocator, colors_str orelse return error.MissingColors);
        return .{ .nearest = .{ .colors = colors } };
    } else if (std.mem.eql(u8, ptype, "naive")) {
        const colors = try allocator.alloc(ColorRgba32, max_colors);
        colors[0] = .transparent;
        return .{ .naive = .{ .colors = colors, .count = 1 } };
    } else {
        return error.UnknownPalettizer;
    }
}
