const std = @import("std");

pub const gba = @import("src/build/build.zig");

/// Build example ROMs.
pub fn build(std_b: *std.Build) void {
    const b = gba.GbaBuild.create(std_b);
    
    // TODO: Use tile and palette data created by the build system for demos
    
    // Build font data with `zig build font`.
    
    const font_step = std_b.step("font", "Build fonts for gba.text");
    font_step.dependOn(&b.addBuildFontsStep().step);
    
    // Build examples.
    
    _ = b.addExecutable(.{
        .name = "charBlock",
        .root_source_file = b.path("examples/charBlock/charBlock.zig"),
    });
    _ = b.addExecutable(.{
        .name = "debugPrint",
        .root_source_file = b.path("examples/debugPrint/debugPrint.zig"),
    });
    _ = b.addExecutable(.{
        .name = "first",
        .root_source_file = b.path("examples/first/first.zig"),
    });
    _ = b.addExecutable(.{
        .name = "helloWorld",
        .root_source_file = b.path("examples/helloWorld/helloWorld.zig"),
        .build_options = .{ .text_charsets = .all },
    });
    _ = b.addExecutable(.{
        .name = "interrupts",
        .root_source_file = b.path("examples/interrupts/interrupts.zig"),
        .build_options = .{ .text_charsets = .all },
    });
    _ = b.addExecutable(.{
        .name = "keydemo",
        .root_source_file = b.path("examples/keydemo/keydemo.zig"),
    });
    _ = b.addExecutable(.{
        .name = "memory",
        .root_source_file = b.path("examples/memory/memory.zig"),
        .build_options = .{ .text_charsets = .all },
    });
    _ = b.addExecutable(.{
        .name = "mode3draw",
        .root_source_file = b.path("examples/mode3draw/mode3draw.zig"),
    });
    _ = b.addExecutable(.{
        .name = "mode4draw",
        .root_source_file = b.path("examples/mode4draw/mode4draw.zig"),
    });
    _ = b.addExecutable(.{
        .name = "objAffine",
        .root_source_file = b.path("examples/objAffine/objAffine.zig"),
    });
    _ = b.addExecutable(.{
        .name = "objDemo",
        .root_source_file = b.path("examples/objDemo/objDemo.zig"),
    });
    _ = b.addExecutable(.{
        .name = "panic",
        .root_source_file = b.path("examples/panic/panic.zig"),
        .build_options = .{ .text_charsets = .all },
    });
    _ = b.addExecutable(.{
        .name = "secondsTimer",
        .root_source_file = b.path("examples/secondsTimer/secondsTimer.zig"),
    });
    _ = b.addExecutable(.{
        .name = "screenBlock",
        .root_source_file = b.path("examples/screenBlock/screenBlock.zig"),
    });
    _ = b.addExecutable(.{
        .name = "surfaces",
        .root_source_file = b.path("examples/surfaces/surfaces.zig"),
        .build_options = .{ .text_charsets = .all },
    });
    _ = b.addExecutable(.{
        .name = "tileDemo",
        .root_source_file = b.path("examples/tileDemo/tileDemo.zig"),
    });
    
    var bgAffine = b.addExecutable(.{
        .name = "bgAffine",
        .root_source_file = b.path("examples/bgAffine/bgAffine.zig"),
        .build_options = .{ .text_charsets = .all },
    });
    _ = bgAffine.addConvertImageTiles8BppStep(.{
        .image_path = "examples/bgAffine/tiles.png",
        .output_path = "examples/bgAffine/tiles.bin",
        .palettizer = .{ .nearest = .{ .colors = &[_]gba.color.ColorRgba32{
            .transparent, .white, .red, .green, .aqua,
        }}},
    });

    var jesuMusic = b.addExecutable(.{
        .name = "jesuMusic",
        .root_source_file = b.path("examples/jesuMusic/jesuMusic.zig"),
    });
    _ = jesuMusic.addConvertImageTiles4BppStep(.{
        .image_path = "examples/jesuMusic/charset.png",
        .output_path = "examples/jesuMusic/charset.bin",
        .palettizer = .{ .nearest = .{ .colors = &[_]gba.color.ColorRgba32{
            .transparent, .white, .black,
        }}},
    });

    var mode4flip = b.addExecutable(.{
        .name = "mode4flip",
        .root_source_file = b.path("examples/mode4flip/mode4flip.zig"),
    });
    _ = mode4flip.addConvertImageBitmap8BppStep(.{
        .images = &[_]gba.image.ImagePair{
            .{ .image_path = "examples/mode4flip/front.bmp", .output_path = "examples/mode4flip/front.agi" },
            .{ .image_path = "examples/mode4flip/back.bmp",  .output_path = "examples/mode4flip/back.agi"  },
        },
        .palettizer = .{ .naive = .{ .max_colors = 256 } },
        .palette_output_path = "examples/mode4flip/mode4flip.agp",
    });
    
    // Run tests with `zig build test`.
    
    const test_math = std_b.addRunArtifact(std_b.addTest(.{
        .root_module = std_b.createModule(.{
            .root_source_file = std_b.path("src/gba/math.zig"),
            .target = std_b.graph.host,
        }),
    }));
    const test_format = std_b.addRunArtifact(std_b.addTest(.{
        .root_module = std_b.createModule(.{
            .root_source_file = std_b.path("src/gba/format.zig"),
            .target = std_b.graph.host,
        }),
    }));

    const test_step = std_b.step("test", "Run unit tests");
    test_step.dependOn(&test_math.step);
    test_step.dependOn(&test_format.step);
}
