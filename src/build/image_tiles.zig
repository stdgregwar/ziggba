const std = @import("std");
const GbaBuild = @import("build.zig").GbaBuild;
const PalettizerConfig = @import("color_palettizer.zig").PalettizerConfig;
const addPalettizerArgs = @import("color_palettizer.zig").addPalettizerArgs;

/// Options for tile conversion build steps.
const ConvertImageTilesOptions = struct {
    name: ?[]const u8 = null,
    /// Source image path (relative to project root).
    image_path: []const u8,
    /// Output binary path (relative to project root).
    output_path: []const u8,
    /// Palettizer configuration.
    palettizer: PalettizerConfig,
    /// If set, also write the palette to this path.
    palette_output_path: ?[]const u8 = null,
    /// If not set, an empty input image will trigger an error.
    allow_empty: bool = false,
};

/// Options expected by `ConvertImageTiles4BppStep`.
pub const ConvertImageTiles4BppOptions = ConvertImageTilesOptions;

/// Options expected by `ConvertImageTiles8BppStep`.
pub const ConvertImageTiles8BppOptions = ConvertImageTilesOptions;

/// Creates a build step that converts a PNG/BMP image to 4bpp GBA tile data
/// by invoking `gba-asset-converter tiles-4bpp`.
pub const ConvertImageTiles4BppStep = struct {
    pub const Options = ConvertImageTiles4BppOptions;

    pub fn create(b: *GbaBuild, options: Options) *std.Build.Step.Run {
        const run = b.b.addRunArtifact(b.getConverterExe());
        run.has_side_effects = true;
        run.addArg("tiles-4bpp");
        run.addArg("--in");
        _ = run.addFileArg(b.b.path(options.image_path));
        run.addArg("--out");
        run.addArg(b.b.pathFromRoot(options.output_path));
        addPalettizerArgs(b.b, run, options.palettizer, options.palette_output_path);
        if (options.allow_empty) run.addArg("--allow-empty");
        return run;
    }
};

/// Creates a build step that converts a PNG/BMP image to 8bpp GBA tile data
/// by invoking `gba-asset-converter tiles-8bpp`.
pub const ConvertImageTiles8BppStep = struct {
    pub const Options = ConvertImageTiles8BppOptions;

    pub fn create(b: *GbaBuild, options: Options) *std.Build.Step.Run {
        const run = b.b.addRunArtifact(b.getConverterExe());
        run.has_side_effects = true;
        run.addArg("tiles-8bpp");
        run.addArg("--in");
        _ = run.addFileArg(b.b.path(options.image_path));
        run.addArg("--out");
        run.addArg(b.b.pathFromRoot(options.output_path));
        addPalettizerArgs(b.b, run, options.palettizer, options.palette_output_path);
        if (options.allow_empty) run.addArg("--allow-empty");
        return run;
    }
};
