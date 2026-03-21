const std = @import("std");
const GbaBuild = @import("build.zig").GbaBuild;
const RectU16 = @import("../gba/math.zig").RectU16;
const Vec2U16 = @import("../gba/math.zig").Vec2U16;

pub const CharsetFlags = @import("../gba/text.zig").CharsetFlags;

pub const Charset = struct {
    /// Represents an invalid or missing charset.
    pub const none: Charset = .init("", "", .{}, .{});

    /// Name of the charset, e.g. `"latin"`.
    name: []const u8,
    /// Name of image containing charset bitmap data.
    image_name: []const u8,
    /// Characters are placed on a grid with the given cell size in pixels.
    grid_size: Vec2U16,
    /// Subrect of the image to take character bitmap data from.
    image_rect: RectU16,

    pub fn init(
        name: []const u8,
        image_name: []const u8,
        grid_size: Vec2U16,
        image_rect: RectU16,
    ) Charset {
        return .{
            .name = name,
            .image_name = image_name,
            .grid_size = grid_size,
            .image_rect = image_rect,
        };
    }
};

/// List of supported font charsets which can be individually selected
/// for embedding, depending on one's expected usage of `gba.text`.
pub const charsets = [_]Charset{
    .init("latin", "latin", .init(8, 12), .init(0, 24, 128, 72)),
    .init("latin_supplement", "latin", .init(8, 12), .init(0, 120, 128, 72)),
    .init("greek", "greek", .init(8, 12), .init(0, 0, 128, 108)),
    .init("cyrillic", "cyrillic", .init(9, 12), .init(0, 0, 144, 192)),
    .init("arrows", "arrows", .init(10, 12), .init(0, 0, 160, 84)),
    .init("cjk_symbols", "cjk_symbols", .init(10, 12), .init(0, 0, 160, 48)),
    .init("kana", "kana", .init(10, 12), .init(0, 0, 160, 144)),
    .init("fullwidth", "fullwidth", .init(10, 12), .init(0, 0, 160, 180)),
};

/// Build step that regenerates font `.bin` files in `assets/` by invoking
/// `gba-asset-converter font` for each charset. Run with `zig build font`.
pub const BuildFontsStep = struct {
    step: std.Build.Step,
    b: *GbaBuild,

    pub fn create(b: *GbaBuild) *BuildFontsStep {
        const fonts_step = b.allocator().create(BuildFontsStep) catch @panic("OOM");
        fonts_step.* = .{
            .b = b,
            .step = std.Build.Step.init(.{
                .id = .custom,
                .owner = b.b,
                .makeFn = noop,
                .name = "BuildFontsStep",
            }),
        };
        const converter = b.getConverterExe();
        // Resolve the ziggba build root for writing .bin files to source tree.
        const ziggba_b: *std.Build = if (b.ziggba_dep) |dep| dep.builder else b.b;
        inline for (charsets) |charset| {
            const run = b.b.addRunArtifact(converter);
            run.has_side_effects = true;
            run.addArg("font");
            run.addArg("--in");
            _ = run.addFileArg(b.ziggbaPath("assets/font_" ++ charset.image_name ++ ".png"));
            run.addArg("--out");
            run.addArg(ziggba_b.pathFromRoot("assets/font_" ++ charset.name ++ ".bin"));
            run.addArg("--grid-size");
            run.addArg(b.b.fmt("{d},{d}", .{ charset.grid_size.x, charset.grid_size.y }));
            run.addArg("--rect");
            run.addArg(b.b.fmt("{d},{d},{d},{d}", .{
                charset.image_rect.x,
                charset.image_rect.y,
                charset.image_rect.width,
                charset.image_rect.height,
            }));
            fonts_step.step.dependOn(&run.step);
        }
        return fonts_step;
    }

    fn noop(_: *std.Build.Step, _: std.Build.Step.MakeOptions) !void {}
};
