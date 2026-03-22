const std = @import("std");
const GbaBuild = @import("build.zig").GbaBuild;
const PalettizerConfig = @import("color_palettizer.zig").PalettizerConfig;
const addPalettizerArgs = @import("color_palettizer.zig").addPalettizerArgs;

/// One input/output pair for bitmap conversion.
pub const ImagePair = struct {
    image_path: []const u8,
    output_path: []const u8,
};

/// Options for `ConvertImageBitmap8BppStep`.
pub const ConvertImageBitmap8BppOptions = struct {
    name: ?[]const u8 = null,
    /// One or more input/output image pairs.
    images: []const ImagePair,
    /// Palettizer configuration.
    palettizer: PalettizerConfig,
    /// If set, write the resulting palette to this path after all images.
    palette_output_path: ?[]const u8 = null,
    /// If not set, an empty input image will trigger an error.
    allow_empty: bool = false,
    /// Optionally restrict conversion to a sub-rectangle: x,y,w,h.
    rect: ?[4]u16 = null,
};

/// Options for `ConvertImageBitmap16BppStep`.
pub const ConvertImageBitmap16BppOptions = struct {
    name: ?[]const u8 = null,
    /// Source image path (relative to project root).
    image_path: []const u8,
    /// Output binary path (relative to project root).
    output_path: []const u8,
    /// If not set, an empty input image will trigger an error.
    allow_empty: bool = false,
    /// Optionally restrict conversion to a sub-rectangle: x,y,w,h.
    rect: ?[4]u16 = null,
};

/// Creates a build step that converts one or more images to 8bpp GBA bitmap
/// data (palette-indexed) by invoking `gba-asset-converter bitmap-8bpp`.
///
/// Multiple images can share a single naive palette by providing multiple
/// `images` entries.
pub const ConvertImageBitmap8BppStep = struct {
    pub const Options = ConvertImageBitmap8BppOptions;

    pub fn create(b: *GbaBuild, options: Options) *std.Build.Step.Run {
        const run = b.b.addRunArtifact(b.getConverterExe());
        run.has_side_effects = true;
        run.addArg("bitmap-8bpp");
        for (options.images) |pair| {
            run.addArg("--in");
            _ = run.addFileArg(b.b.path(pair.image_path));
            run.addArg("--out");
            run.addArg(b.b.pathFromRoot(pair.output_path));
        }
        addPalettizerArgs(b.b, run, options.palettizer, options.palette_output_path);
        if (options.allow_empty) run.addArg("--allow-empty");
        if (options.rect) |r| {
            run.addArg("--rect");
            run.addArg(b.b.fmt("{d},{d},{d},{d}", .{ r[0], r[1], r[2], r[3] }));
        }
        return run;
    }
};

/// Creates a build step that converts an image to 16bpp GBA bitmap data
/// (RGB555) by invoking `gba-asset-converter bitmap-16bpp`.
pub const ConvertImageBitmap16BppStep = struct {
    pub const Options = ConvertImageBitmap16BppOptions;

    pub fn create(b: *GbaBuild, options: Options) *std.Build.Step.Run {
        const run = b.b.addRunArtifact(b.getConverterExe());
        run.has_side_effects = true;
        run.addArg("bitmap-16bpp");
        run.addArg("--in");
        _ = run.addFileArg(b.b.path(options.image_path));
        run.addArg("--out");
        run.addArg(b.b.pathFromRoot(options.output_path));
        if (options.allow_empty) run.addArg("--allow-empty");
        if (options.rect) |r| {
            run.addArg("--rect");
            run.addArg(b.b.fmt("{d},{d},{d},{d}", .{ r[0], r[1], r[2], r[3] }));
        }
        return run;
    }
};
