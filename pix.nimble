# Copyright (c) 2024-2026 Nicolas ROBERT.
# Distributed under MIT license. Please see LICENSE for details.
# pix - Tcl wrapper around Pixie, a full-featured 2D graphics library written in Nim.
# (https://github.com/treeform/pixie)

# 03-Jun-2024 : v0.1 Initial release
# 25-Jun-2024 : v0.2
               # Add `font` namespace + test file.
               # Add `image` namespace + test file.
               # Add `paint` namespace + test file.
               # Add `path` namespace + test file.
               # Rename `pix::ctx::getSize` by `pix::ctx::get`
               # Rename `pix::img::read` by `pix::img::readImage`
               # Rename `pix::font::read` by `pix::font::readFont`
               # Add documentation based on Pixie API reference.
               # Add binary for Linux.
               # Code refactoring.
# 06-Oct-2024 : v0.3
               # Doc : Jpeg format is not supported for pix::ctx::writeFile.
               # Rename pix::parsePath to pix::pathObjToString
               # Add pix::svgStyleToPathObj proc (convert SVG path string to path object)
               # Add pix::rotMatrix proc (matrix rotation)
               # Fix bug `pix::path::fillOverlaps` bad arguments, used.
               # Code refactoring.
# 02-Mar-2025 : v0.4
               # Support for `Tcl/Tk9`.
               # Adds binary for MacOS `arm64`.
               # Adds `X11` for purpose testing.
               # Code refactoring ++.
# 03-Apr-2025 : v0.5
               # Try to improve the comments for the documentation.
               # Fixes bug for `pix::ctx::clip` + `pix::ctx::isPointInPath`
               # procedures when args count was equal to 2.
               # Adds `pix::toBinary` procedure.
               # Adds `pix::getKeys` procedure for image & context, useful for debugging.
               # Adds procedures for working with `matrices` (translate, scale, multiply).
               # Adds `useMalloc` flag for `nim c` command.
               # Adds another test for fonts (works only with Tcl9)
               # Reworks tests files (Compare the result with pix::img::diff proc).
               # Simplification of some procedures + cosmetic changes.
# 07-Sep-2025 : v0.6
               # Fix doc : Matrix values are in column order.
               # Adds HSL color.
               # Redefining Tcl/Tk procedures for transition to Nim version `2.2.4`.
               # Fixes `setLineDash` command to get around pixie's problem when Tcl list is not even.
               # Try to improve the `X11` binding.
               # Cosmetic changes.
# 13-Oct-2025 : v0.7
               # Adds new procedures for playing with colours (mix, darken,...).
               # Improved compilation support.
               # Bump `pixie` to version `5.1.0`.
               # Refactoring matrix3x3 procedure.
               # Fix doc: Matrix values are in row order (I think it's good now!).
# 17-Nov-2025 : v0.8
               # Adds `hsl` color + `spin` command.
               # Adds matrix inverse procedure.
               # Adds `toGrayScale` procedure.
               # Update `ruff` version to `2.7.0`.
               # `resvg` rust library [C-API] for SVG rendering, is now a
               # part of this project (optional). From now on there will be two releases 
               # distributions, one with `resvg` binding and one without. 
               # Previous versions `(v0.1-v0.7)` included Ruff! documentation 
               # assets without proper license attribution. This has been corrected 
               # in `v0.8+`.
# 26-Oct-2026 : v0.9
               # Adds `pix::img::drawCopies` and `pix::path::addCopies`: a path drawn at many positions from pre-rendered copies.
               # Adds new procedures: `pix::fromB64`, `pix::paint::get`, `pix::path::polyPath`, `pix::path::polyLine`, `pix::deg2Rad`, 
               # `pix::nearlyEqualMatrix`, `pix::img::setColor`, `pix::img::getSize`, `pix::ctx::getSize`, `pix::ctx::getInfoStruct`, 
               # `pix::ctx::getImage`, `pix::font::destroyTface`.
               # Adds the `WebP` format.
               # Adds a CI workflow.
               # `pix::ctx::get` now returns the fill and stroke styles.
               # `pix::ctx::strokePath` / `pix::ctx::fillPath` are now documented as deprecated in favor of 
               # `pix::ctx::stroke` / `pix::ctx::fill`.
               # Reverse the angle of `pix::rotMatrix` (new version of `treeform/vmath`). **Breaking change**.
               # Improved compilation support (macOS, Windows with gcc 14+, Linux X11).
               # Faster `pix::img::toGrayScale` (flat buffer iteration).
               # Harmonized error messages and refreshed API documentation.
               # Adjusted test tolerances for macOS arm64.
               # Fix segfault in `$` when the Tcl interpreter is nil.
               # Fix swapped `windingRule`/`transform` arguments in `pix::path::fillOverlaps`.
               # Bump `pixie` to version `6.1.0+` (tile fixes).
               # Bump `ruff` to version to `3.1.0`
               # The `X11` library is now part of this project.

version     = "0.9"
author      = "Nicolas ROBERT"
description = "Tcl wrapper around Pixie (https://github.com/treeform/pixie), " &
              "a full-featured 2D graphics library written in Nim."
license     = "MIT"
srcDir      = "src"

# Dependencies
requires "nim >= 2.0.6"
requires "pixie#30bb510" # Pixie v6.1.0+ with tile correction.

# Task definition for generating the pix Tcl/Tk library
# Compile bindings for 2 versions of Tcl/Tk.
task pix, "Generate pix Tcl library.":

  proc extractPixVersionFromNimble(): string =
    let nimbleContent = readFile("pix.nimble")

    for line in nimbleContent.splitLines():
      let trimmedLine = line.strip()
      if trimmedLine.startsWith("version"):
        let parts = trimmedLine.split("=")
        if parts.len >= 2:
          return parts[1].strip().replace("\"", "")

    quit("pix(error): Unable to extract version from 'pix.nimble' file.")

  proc getResvgconfig(): bool =
    let cfgContent = readFile("src/pix.nim.cfg")

    let arch = 
      when defined(macosx):  "@if macosx:" 
      elif defined(windows): "@if windows:"
      elif defined(linux):   "@if linux:"
      else: return false

    var platform: bool = false
    var resvg: bool = false

    for line in cfgContent.splitLines():
      let trimmedLine = line.strip()
      if trimmedLine.startsWith(arch):
        platform = true
      if platform:
        if trimmedLine.startsWith("@if resvg:"):
          resvg = true
      if resvg:
        if trimmedLine.startsWith("--passL:"):
          let parts = trimmedLine.split(":", maxsplit = 1)
          if parts.len > 1:
            let path = parts[1].strip().replace("\"", "")
            if fileExists(path): return true
          platform = false
          resvg = false

    return false

  proc generatePixPkgIndexFile(version: string) =
    let templatePath = "src/pkgIndex.tcl.in"
    if not fileExists(templatePath):
      quit("pix(error): Unable to find template file: " & templatePath)

    let templateContent = readFile(templatePath)
    let finalContent = templateContent.replace("@PACKAGE_VERSION@", version)

    # Write the final content to the output file
    let outputPath = "pkgIndex.tcl"
    try:
      writeFile(outputPath, finalContent)
    except IOError as e:
      quit("pix(error): Unable to write to file: " & outputPath)

  proc compile(libName: string, flags: string) =
    exec "nim c " & flags & " --out:" & libName & " src/pix.nim"

  proc getArchFolder(): tuple[folder: string, suffix: string, ext: string] =
    when defined(arm64):
      result.suffix = "arm"
    else:
      result.suffix = "x86_64"

    when defined(windows):
      result.folder = "win32-" & result.suffix
      result.ext    = ".dll"
    elif defined(macosx):
      result.folder = "macosx-" & result.suffix
      result.ext    = ".dylib"
    elif defined(linux):
      result.folder = "linux-" & result.suffix
      result.ext    = ".so"

  let arch = getArchFolder()
  let resvgEnabled = getResvgconfig()

  # Generate pix Tcl/Tk library:
  const baseFlags = " -d:strip -d:useMalloc -d:release -d:x11"
  var flags: string

  for withResvg in [true, false]:
    if withResvg and not resvgEnabled:
      echo "pix(warning): Skipping resvg build (disabled in config)"
      continue

    for vtcl in ["8", "9"]:
      let resvgSuffix = if withResvg: "r" else: ""
      let resvgFlag   = if withResvg: " -d:resvg" else: ""

      flags = "-d:tcl" & vtcl & baseFlags & resvgFlag

      when defined(windows):
        if vtcl == "9":
          let cmd = "cmd /c \"echo puts [::tcl::build-info compiler] | tclsh90\""
          let (output, exitCode) = gorgeEx(cmd)
          if exitCode == 0:
            let buildInfo = output.strip()
            if buildInfo.startsWith("msvc"):
              flags = flags & " -d:useVCC"
              echo "pix(info): Using Visual C++ compiler for Windows with Tcl/Tk v" & vtcl

      let libDir =
        when defined(windows):
          "./" & arch.folder & "/pix" & vtcl & "-" & version & resvgSuffix & arch.ext
        elif defined(macosx) or defined(linux):
          "./" & arch.folder & "/lib" & vtcl & "pix" & version & resvgSuffix & arch.ext
        else:
          quit("pix(error): Unsupported operating system!")

      compile(libDir, flags)

  # Generate pkgIndex.tcl:
  let currentVersion = extractPixVersionFromNimble()
  generatePixPkgIndexFile(currentVersion)