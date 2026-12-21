[![CI](https://github.com/Games-By-Mason/sdl_zig/actions/workflows/ci.yaml/badge.svg)](https://github.com/Games-By-Mason/sdl_zig/actions)

# SDL Zig

SDL ported to the Zig build system.

Supports cross compilation and custom platform configuration.

# Branches

Releases of this project are available on its `release-*` branches. The last release branch to
support Zig 0.16 and 0.17 is `release-1.1.x+3.4.x`.

Versions are split between the package version (before the plus) and the SDL version (after the
plus.) For example, version `1.1.2+3.4.22` is package version `1.1.2` which builds SDL version
`3.4.22`.

For SDL2, see the SDL2 branch.

# Setup

You can add SDL to your project like this by updating `build.zig.zon` from the command line:

```sh
zig fetch --save <url-of-this-repo>
```

And then you can add it to your `build.zig` like this:

```zig
const sdl = b.dependency("sdl", .{
    .optimize = optimize,
    .target = target,
});
exe.root_module.addImport("sdl3", sdl.module("sdl3"));
```

Finally, you can use SDL's C API from Zig like this:

```zig
const std = @import("std");
const sdl = @import("sdl3");
if (!sdl.SDL_Init(sdl.SDL_INIT_VIDEO)) {
    std.debug.panic("SDL_Init failed: {s}\n", .{sdl.SDL_GetError()});
}
defer sdl.SDL_Quit();
```

## Example

You can run `src/example.zig` from the command line:

```sh
zig build run-example
```

This should produce a window with a pulsing gradient.

### Emscripten Example

For Emscripten, the example is linked with `emcc` into `zig-out/web`, and `run-example` opens it in
your browser with `emrun`. Both need to be on your `PATH`, e.g. by sourcing `emsdk_env.sh`. On a
fresh emsdk install, the sysroot headers must be generated before the first build:

```sh
embuilder build sysroot
zig build run-example -Dtarget=wasm32-emscripten -Dinclude_path="$(em-config CACHE)/sysroot/include"
```

Zig can't link Emscripten executables, so your own app will need to be linked with `emcc` too. See
`build.zig` for an example of how to do this.

## Help, `SDL_Init` failed on Linux!

```sh
SDL_Init failed: No available video device
```

By default,
[SDL loads most of its dependencies at runtime on Linux.](https://wiki.libsdl.org/SDL3/README-linux)
This lets it decide at runtime which audio drivers to use, whether to use Wayland or X11, etc.

For this to work, the libraries SDL is looking for need to be on your `LD_LIBRARY_PATH`. This may
not be the case by default on distributions like NixOS.

Here's a `shell.nix` for a Vulkan app as an example of running an SDL application on NixOS with
either X11 or Wayland. You can enter it with `nix-shell shell.nix`.

```
{ pkgs ? import <nixpkgs> {}}:

pkgs.mkShell {
  packages = with pkgs; [
    vulkan-validation-layers
  ];
  LD_LIBRARY_PATH = pkgs.lib.makeLibraryPath (with pkgs; [
    alsa-lib
    libdecor
    libusb1
    libxkbcommon
    vulkan-loader
    wayland
    libX11
    libXext
    libXi
    udev
  ]);
}
```

Not all of these dependencies in this example are required. Since both X11 and Wayland dependencies
are listed, SDL will use its judgement to decide which to prefer unless `SDL_VIDEODRIVER` is set.

# System Integration

All dependencies are provided via the build system where possible. If you prefer to get dependencies
from your system, you can override this behavior for individual dependencies with `-fsys` or for all
dependencies with `--system`. See `zig build --help` for more info, also note `--search-prefix`.

# Target Configuration

This library provides a default configuration for common targets.

All targets support cross compilation, although some targets are owned by companies that don't let
us provide you with their SDKs because they're under a strange illusion that this will net them more
money somehow. In those cases, instructions are provided on how to obtain the SDK yourself.

- [x] Linux
  - Including Steam Deck, dependencies track latest Steam Linux Runtime.
- [x] Windows
- [x] macOS
  - You can get the SDK with `xcrun --sdk macosx --show-sdk-path` on a mac
  - Then pass the following options, either on the command line or into `b.dependency`:
    - `-Dinclude_path=$SDK/usr/include`
    - `-Dlibrary_path=$SDK/usr/lib`
    - `-Dframework_path=$SDK/System/Library/Frameworks`.
- [x] iOS
  - You can get the SDK with `xcrun --sdk iphoneos --show-sdk-path` on a mac
  - Then pass the following options, either on the command line or into `b.dependency`:
    - `-Dinclude_path=$SDK/usr/bin`
    - `-Dlibrary_path=$SDK/usr/lib`
    - `-Dframework_path=$SDK/System/Library/Frameworks`.
- [x] Android
  - Find the Android SDK online
    - I don't personally target Android. If you do and you think we're allowed to distribute the SDK
      via a Lazy dependency, or just want to update these instructions to add a link, open a PR or
      file an issue!
  - Pass the following options, either on the command line or into `b.dependency`:
    - `-Dinclude_path=$SDK/toolchains/llvm/prebuilt/$HOST/sysroot/usr/include`
- [x] Emscripten
  - Install [emscripten](https://emscripten.org/docs/getting_started/downloads.html)
  - Then pass the following options, either on the command line or into `b.dependency`:
    - `-Dinclude_path=$(em-config CACHE)/sysroot/include`
- [ ] [Consoles (help wanted!)](https://github.com/allyourcodebase/SDL/issues/6)

You can override the default target configuration by setting `default_target_config` to `false`, and
then providing your own configuration. This is typically only necessary when your platform doesn't
yet have a default configuration:

```zig
const sdl = b.dependency("sdl", .{
    .optimize = optimize,
    .target = target,
    .default_target_config = false,
});
const sdl_lib = sdl.artifact("SDL3");
sdl_lib.addIncludePath(...); // Path to your `SDL_build_config.h`, see `windows.zig` for an example of generating this
```

Any other necessary tweaks such as turning of linking with libc, linking with dependencies, or
adding other headers can be done here as well.

If you're interested in adding default configuration for additional targets, listed or not,
contributions are welcome! See [src/linux.zig](src/linux.zig) or [src/windows.zig](src/windows.zig)
for examples of how this works.

When making a PR that adds support for a new target:

- Replicate the
  [default SDL configuration for the target](https://github.com/libsdl-org/SDL/tree/main/include/build_config)
  within reason
- Pull dependencies in via the build system rather than vendoring them when possible. If this isn't
  possible, vendor the needed files in `/deps` with a README explaining why they couldn't be pulled
  in via the build system and any relevant licensing information.
- Cross compilation to all targets should be possible within reason unless forbidden by licensing.
- Update [.github/workflows/ci.yaml](.github/workflows/ci.yaml) to test the new target.

# Updating Dependencies

## SDL

- Modify `build.zig.zon` to point to the desired SDL version
- If you get linker errors or missing headers relating to Wayland protocols on Linux, new Wayland
  protocols were added upstream. You can fix this by running `zig build wayland-scanner` with
  `wayland-scanner`.
- If you get any other linker errors or missing files, sources were added or renamed upstream, and
  you need to update `src/sdl.zon`.
- Check if any headers need to be added to to `src/sdl.h`, or alternatively, if the intentional
  absence of any headers from this file needs to be documented.

## SDL's Dependencies

This should rarely be necessary. When it is, you can update their version in `build.zig.zon` if
present, and any relevant files in `/deps` if present.
