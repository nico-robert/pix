# Copyright (c) 2024-2026 Nicolas ROBERT.
# Distributed under MIT license. Please see LICENSE for details.

proc pix_image(clientData: Tcl.TClientData, interp: Tcl.PInterp, objc: cint, objv: Tcl.PPObj): cint {.cdecl.} =
  # Creates and returns a new image object.
  #
  # size  - A list {width height}
  #
  # Returns: A *new* handle [img] object.
  if objc != 2:
    Tcl.WrongNumArgs(interp, 1, objv, "size")
    return Tcl.ERROR

  var width, height: int
  let ptable = cast[PixTable](clientData)

  # Size
  if getListInt(interp, objv[1], width, height, 
    "wrong # args: 'size' should be {width height}") != Tcl.OK:
    return Tcl.ERROR

  # Create a new image of the specified width and height.
  let img = try:
    newImage(width, height)
  except PixieError as e:
    return pixUtils.errorMSG(interp, "pix(error): " & e.msg)

  let imgKey = img.toHexPtr()
  ptable.add(imgKey, img)

  Tcl.SetObjResult(interp, Tcl.NewStringObj(imgKey.cstring, -1))

  return Tcl.OK

proc pix_image_copy(clientData: Tcl.TClientData, interp: Tcl.PInterp, objc: cint, objv: Tcl.PPObj): cint {.cdecl.} =
  # This procedure creates a new image by copying the contents 
  # of the given image object.
  #
  # image - [img]
  #
  # Returns: A *new* handle [img] object.
  if objc != 2:
    Tcl.WrongNumArgs(interp, 1, objv, "<img>")
    return Tcl.ERROR

  # Image
  let ptable = cast[PixTable](clientData)
  let img = ptable.load(interp, objv[1], pixie.Image)
  if img.isNil: return Tcl.ERROR

  # Attempt to create a copy of the image object
  let copyimg = img.copy()

  let imgKey = copyimg.toHexPtr()
  ptable.add(imgKey, copyimg)

  Tcl.SetObjResult(interp, Tcl.NewStringObj(imgKey.cstring, -1))

  return Tcl.OK

proc pix_image_draw(clientData: Tcl.TClientData, interp: Tcl.PInterp, objc: cint, objv: Tcl.PPObj): cint {.cdecl.} =
  # Draws a source image onto a destination image using an optional 
  # transformation matrix and blend mode.
  #
  # image1    - destination [img]
  # image2    - source [img]
  # matrix3   - A list of 9 values (optional:identityMatrix)
  # blendMode - Enum value (optional:NormalBlend)
  #
  # Returns: Nothing.
  if objc notin (3..5):
    Tcl.WrongNumArgs(interp, 1, objv,
      "<img1> <img2> ?matrix3? ?blendMode?"
    )
    return Tcl.ERROR

  var count: Tcl.Size

  let ptable = cast[PixTable](clientData)

  # Get destination image
  let img1 = ptable.load(interp, objv[1], pixie.Image)
  if img1.isNil: return Tcl.ERROR

  # Get source image
  let img2 = ptable.load(interp, objv[2], pixie.Image)
  if img2.isNil: return Tcl.ERROR

  try:
    if objc == 3:
      img1.draw(img2)
    elif objc == 4:
      # If 4 arguments are provided, draw <img2> onto <img1> with the transformation
      # specified by the 3rd argument. The 4th argument can be either a
      # matrix or a blend mode.
      if Tcl.ListObjLength(interp, objv[3], count) != Tcl.OK:
        return Tcl.ERROR
      if count == 1:
        # Blend mode
        let myEnum = getEnum[BlendMode](objv[3])
        img1.draw(img2, blendMode = myEnum)
      else:
        # Matrix specified as a list
        img1.draw(img2, transform = objv[3].getMtx())
    else:
      # If 5 arguments are provided, draw <img2> onto <img1> with the transformation
      # specified by the 4th argument and the blend mode specified by the 5th
      # argument.

      # Blend mode
      let myEnum = getEnum[BlendMode](objv[4])

      img1.draw(
        img2, 
        transform = objv[3].getMtx(), 
        blendMode = myEnum
      )
  except CatchableError as e:
    return pixUtils.errorMSG(interp, "pix(error): " & e.msg)

  return Tcl.OK

proc pix_image_drawCopies(clientData: Tcl.TClientData, interp: Tcl.PInterp, objc: cint, objv: Tcl.PPObj): cint {.cdecl.} =
  # Draws a path at many positions: filled, then stroked, like one shape
  # drawn after the other.
  #
  # image       - [img]
  # path        - [path] the shape, around {0 0}
  # coordinates - A list of {x y} pairs {{x1 y1} {x2 y2} ...}
  # fillColor   - string [color]
  # strokeColor - string [color]
  # options     - A Tcl dict, the options of [img::strokePath] (optional).
  #
  # The options are those of [img::strokePath]: **strokeWidth** (in path
  # units, 0 to fill only), **transform** (the matrix of the whole drawing:
  # the shapes take its linear part, the positions the whole matrix),
  # **lineCap**, **lineJoin**, **miterLimit**, **dashes** and **blendMode**
  # (Enum, optional:NormalBlend): how each copy combines with the image,
  # e.g. SubtractMaskBlend erases the image under the copies (their colors
  # are then not used).<br>
  # The shape is rendered once for each quarter-pixel offset, then copied at
  # every position (the nearest quarter pixel), in the order of the list.
  #
  # Returns: Nothing.
  if objc notin [6, 7]:
    Tcl.WrongNumArgs(
      interp, 1, objv,
      "<img> <path> coordinates fillColor strokeColor ?{?strokeWidth value transform value ...?}?"
    )
    return Tcl.ERROR

  let ptable = cast[PixTable](clientData)

  # Image
  let img = ptable.load(interp, objv[1], pixie.Image)
  if img.isNil: return Tcl.ERROR

  # Path
  let path = ptable.load(interp, objv[2], pixie.Path)
  if path.isNil: return Tcl.ERROR

  # Coordinates
  var
    count, len: Tcl.Size
    coords, elements: Tcl.PPObj
    x, y: float32

  if Tcl.ListObjGetElements(interp, objv[3], count, elements) != Tcl.OK:
    return Tcl.ERROR

  if count == 0:
    return Tcl.OK

  try:
    var opts = pixParses.RenderOptions()
    if objc == 7:
      pixParses.dictOptions(interp, objv[6], opts)
    let
      matrix    = opts.transform
      hasStroke = opts.strokeWidth > 0
      fill      = newPaint(SolidPaint)
      stroke    = newPaint(SolidPaint)

    fill.color = getColor(objv[4], ptable)
    if hasStroke:
      stroke.color = getColor(objv[5], ptable)

    # A shape takes the matrix without its translation: the positions carry
    # it. Stamp box: the shape, the stroke reach (miter joins, square caps)
    # and room for antialiasing and the quarter-pixel shift.
    var shape = matrix
    shape[2, 0] = 0
    shape[2, 1] = 0
    var factor = 1.0'f32
    if opts.lineJoin == MiterJoin: 
      factor = max(factor, opts.miterLimit)
    if opts.lineCap == SquareCap: 
      factor = max(factor, sqrt(2.0'f32))
    let
      shapeScale = max(
        vec2(shape[0, 0], shape[0, 1]).length,
        vec2(shape[1, 0], shape[1, 1]).length
      )
      reach = (
        if hasStroke: 
          opts.strokeWidth / 2 * factor * shapeScale 
        else: 0'f32
      ) + 2
      b = path.computeBounds(shape)
      x0 = floor(b.x - reach).int
      y0 = floor(b.y - reach).int
      w = ceil(b.x + b.w + reach).int - x0 + 1
      h = ceil(b.y + b.h + reach).int - y0 + 1

    # stamps[4 * qy + qx]: the shape shifted by {qx/4 qy/4}.
    var stamps: array[16, pixie.Image]
    for q in 0 ..< 16:
      let
        stamp = newImage(w, h)
        shift = vec2(
          float32(q mod 4) / 4 - x0.float32, 
          float32(q div 4) / 4 - y0.float32
        )
      stamp.fillPath(path, fill, translate(shift) * shape)
      if hasStroke:
        stamp.strokePath(
          path, stroke, translate(shift) * shape, opts.strokeWidth,
          opts.lineCap, opts.lineJoin, opts.miterLimit, opts.dashes
        )
      stamps[q] = stamp

    # Far positions are skipped before the conversion to integers.
    const farPosition = 1e7'f32
    for i in 0 ..< count:
      if Tcl.ListObjGetElements(interp, elements[i], len, coords) != Tcl.OK:
        raise newException(ValueError, Tcl.GetStringResult(interp))
      if len != 2:
        raise newException(ValueError, 
          "wrong # args: each point should be {x y}"
        )
      let p = matrix * vec2(coords[0].getFloat(true), coords[1].getFloat(true))
      if abs(p.x) > farPosition or abs(p.y) > farPosition: continue
      # Position in quarter pixels: the whole pixel and the stamp.
      let
        qx = int(floor(p.x * 4 + 0.5))
        qy = int(floor(p.y * 4 + 0.5))
      img.blendAt(
        stamps[4 * (qy and 3) + (qx and 3)],
        floorDiv(qx, 4) + x0, 
        floorDiv(qy, 4) + y0, 
        opts.blendMode
      )
  except CatchableError as e:
    return pixUtils.errorMSG(interp, "pix(error): " & e.msg)

  return Tcl.OK

proc pix_image_fill(clientData: Tcl.TClientData, interp: Tcl.PInterp, objc: cint, objv: Tcl.PPObj): cint {.cdecl.} =
  # Fills the entire image with a solid color or a paint pattern.
  #
  # image  - [img]
  # color  - A [color] string or [paint] object
  #
  # If a paint object is provided, it must be created via `pix::paint::new`.
  #
  # Returns: Nothing.
  if objc != 3:
    Tcl.WrongNumArgs(interp, 1, objv, "<img> color")
    return Tcl.ERROR

  # Image
  let ptable = cast[PixTable](clientData)
  let img = ptable.load(interp, objv[1], pixie.Image)
  if img.isNil: return Tcl.ERROR

  # Handle paint object or color value
  try:
    img.fill(getPaint(objv[2], ptable))
  except InvalidColor as e:
    return pixUtils.errorMSG(interp, "pix(error): " & e.msg)

  return Tcl.OK

proc pix_image_readImage(clientData: Tcl.TClientData, interp: Tcl.PInterp, objc: cint, objv: Tcl.PPObj): cint {.cdecl.} =
  # Reads an image file from the disk and creates a new image object.
  #
  # filePath - full path to the image file (*.png, *.jpg, *.svg, etc.)
  #
  # Returns: A handle to the new [img] object.
  if objc != 2:
    Tcl.WrongNumArgs(interp, 1, objv, "filePath")
    return Tcl.ERROR

  let file = $objv[1]
  let ptable = cast[PixTable](clientData)

  # Read the image from the file
  # Note: This will throw an exception if the file does not exist,
  # or if the file is not a valid image or supported.
  let img = try:
    when defined(resvg):
      # Use resvg for svg files.
      if file.endsWith(".svg") or file.endsWith(".svgz"):
        let data = readFile(file)
        resvg.toImage(resvg.parse(data))
      else:
        readimage(file)
    else:
      # Use pixie
      readimage(file)
  except CatchableError as e:
    return pixUtils.errorMSG(interp, "pix(error): " & e.msg)
  
  let imgKey = img.toHexPtr()
  ptable.add(imgKey, img)

  Tcl.SetObjResult(interp, Tcl.NewStringObj(imgKey.cstring, -1))

  return Tcl.OK

proc pix_image_fillpath(clientData: Tcl.TClientData, interp: Tcl.PInterp, objc: cint, objv: Tcl.PPObj): cint {.cdecl.} =
  # Fills a path with a color or paint object.
  #
  # image      - The destination [img] object.
  # pathValue  - A [path] object or a SVG path string (e.g., "M 0 0 L 100 0...").
  # paintValue - A [color] string or a [paint] object.
  # matrix     - An optional 3x3 transformation matrix (optional:identityMatrix).
  #
  # Returns: Nothing.
  if objc notin [4, 5]:
    Tcl.WrongNumArgs(interp, 1, objv,
      "<img> '<path>|stringPath' 'color|<paint>' ?matrix?"
    )
    return Tcl.ERROR

  var
    img: pixie.Image
    matrix3: vmath.Mat3
    hasMatrix: bool = false

  let ptable = cast[PixTable](clientData)

  if $objv[0] == "pix::ctx::fillPath":
    # Context
    let ctx = ptable.load(interp, objv[1], pixie.Context)
    if ctx.isNil: return Tcl.ERROR
    img = ctx.image
  else:
    # Image
    img = ptable.load(interp, objv[1], pixie.Image)
    if img.isNil: return Tcl.ERROR

  # Get path and paint/color arguments
  let pathArg = $objv[2]

  # Handle optional matrix
  if objc == 5:
    hasMatrix = try:
      matrix3 = getMtx(objv[4], true)
      true
    except ValueError:
      false

  try:
    # Get path object or use string path
    let path = 
      if ptable.has(pathArg, pixie.Path):
        ptable.get(pathArg, pixie.Path)
      else: 
        parsePath(pathArg)

    # Get paint/color object
    let paint = getPaint(objv[3], ptable)

    # Apply fill with or without matrix
    if hasMatrix:
      img.fillPath(path, paint, matrix3)
    else:
      img.fillPath(path, paint)
  except CatchableError as e:
    return pixUtils.errorMSG(interp, "pix(error): " & e.msg)

  return Tcl.OK

proc pix_image_strokePath(clientData: Tcl.TClientData, interp: Tcl.PInterp, objc: cint, objv: Tcl.PPObj): cint {.cdecl.} =
  # Strokes a path with a color or a paint object and optional
  # stroke and line join options.
  #
  # image   - The [img] object to draw on.
  # value   - A string path or a [path] object created with the
  #          `pix::path::new` Tcl proc.
  # color   - A string [color] or a [paint] object created with the
  #          `pix::paint::new` Tcl proc.
  # options - A Tcl dict, see attributes below.
  #
  #  * A dictionary of options to customize the stroke. The options are:<br>
  #  #Begintable
  #  **strokeWidth** : The width of the stroke.
  #  **transform**   : The transformation matrix to apply to the path.
  #  **lineCap**     : The line cap style (Enum).
  #  **miterLimit**  : The miter limit for the line join.
  #  **lineJoin**    : The line join style (Enum).
  #  **dashes**      : The dashes to apply to the stroke.
  #  #EndTable
  #
  # Returns: Nothing.
  if objc != 5:
    Tcl.WrongNumArgs(interp, 1, objv,
      "<img> 'pathstring' 'color|<paint>' {?strokeWidth value transform value ...?}"
    )
    return Tcl.ERROR

  # Parse the options from the Tcl dict and set the fields of 
  # the 'RenderOptions' object.
  var 
    opts = pixParses.RenderOptions()
    img: pixie.Image

  let ptable = cast[PixTable](clientData)

  if $objv[0] == "pix::ctx::strokePath":
    # Context
    let ctx = ptable.load(interp, objv[1], pixie.Context)
    if ctx.isNil: return Tcl.ERROR
    # Load context information.
    img = ctx.image
    opts.strokeWidth = ctx.lineWidth
    opts.lineCap     = ctx.lineCap
    opts.lineJoin    = ctx.lineJoin
    opts.miterLimit  = ctx.miterLimit
    opts.transform   = ctx.getTransform()
    opts.dashes      = ctx.getLineDash()
  else:
    # Image
    img = ptable.load(interp, objv[1], pixie.Image)
    if img.isNil: return Tcl.ERROR

  let somepath = $objv[2]

  try:
    pixParses.dictOptions(interp, objv[4], opts)

    let path = 
      if ptable.has(somepath, pixie.Path):
        ptable.get(somepath, pixie.Path)
      else: 
        parsePath(somepath)
    let paint = getPaint(objv[3], ptable)

    img.strokePath(
      path,
      paint,
      transform = opts.transform,
      strokeWidth = opts.strokeWidth,
      lineCap = opts.lineCap,
      lineJoin = opts.lineJoin,
      miterLimit = opts.miterLimit,
      dashes = opts.dashes
    )
  except CatchableError as e:
    return pixUtils.errorMSG(interp, "pix(error): " & e.msg)

  return Tcl.OK

proc pix_image_blur(clientData: Tcl.TClientData, interp: Tcl.PInterp, objc: cint, objv: Tcl.PPObj): cint {.cdecl.} =
  # Applies a Gaussian blur to the image.
  #
  # image  - [img]
  # radius - blur intensity (double)
  # color  - optional background color for the blur effect (optional)
  #
  # Returns: Nothing.
  if objc notin [3, 4]:
    Tcl.WrongNumArgs(interp, 1, objv, "<img> radius ?color?")
    return Tcl.ERROR

  # Image
  let ptable = cast[PixTable](clientData)
  let img = ptable.load(interp, objv[1], pixie.Image)
  if img.isNil: return Tcl.ERROR

  # Radius
  let radius = objv[2].getFloat()

  # 'blur' blurs the image using a Gaussian blur algorithm. The blur radius
  # is the distance from the point of the image to the point of the blur
  # effect.  The color is the color of the blur effect.
  try:
    if objc == 4:
      # If the user has provided a color, blur the image with that color.
      let color = getColor(objv[3], ptable)
      img.blur(radius, color)
    else:
      img.blur(radius)
  except CatchableError as e:
    return pixUtils.errorMSG(interp, "pix(error): " & e.msg)

  return Tcl.OK

proc pix_image_drawTiled(clientData: Tcl.TClientData, interp: Tcl.PInterp, objc: cint, objv: Tcl.PPObj): cint {.cdecl.} =
  # Draws a tiled version of an image.
  #
  # dest      - [img] destination image
  # src       - [img] source image
  # matrix3   - A list of 9 values
  # blendMode - blend mode for the tile effect (optional:NormalBlend)
  #
  # Returns: Nothing.
  if objc notin [4, 5]:
    Tcl.WrongNumArgs(interp, 1, objv, "<img dest> <img src> <matrix> ?blendMode?")
    return Tcl.ERROR

  # Image
  let ptable = cast[PixTable](clientData)
  let dest = ptable.load(interp, objv[1], pixie.Image)
  if dest.isNil: return Tcl.ERROR

  # Source
  let src = ptable.load(interp, objv[2], pixie.Image)
  if src.isNil: return Tcl.ERROR

  # Matrix
  let matrix = objv[3].getMtx()

  var blendMode= NormalBlend
  try:
    if objc == 5:
      blendMode = getEnum[BlendMode](objv[4])
    dest.drawTiled(src, matrix, blendMode)
  except CatchableError as e:
    return pixUtils.errorMSG(interp, "pix(error): " & e.msg)

  return Tcl.OK

proc pix_image_shadow(clientData: Tcl.TClientData, interp: Tcl.PInterp, objc: cint, objv: Tcl.PPObj): cint {.cdecl.} =
  # Create a shadow of the image with the offset, spread and blur.
  #
  # image   - [img]
  # options - dict (offset, spread, blur, [color])
  #
  # Returns: A *new* handle [img] object.
  if objc != 3:
    Tcl.WrongNumArgs(interp, 1, objv,
      "<img> {?offset value spread value ...?}"
    )
    return Tcl.ERROR

  # Image
  let ptable = cast[PixTable](clientData)
  let img = ptable.load(interp, objv[1], pixie.Image)
  if img.isNil: return Tcl.ERROR

  var shadow: pixie.Image
  # Parse the options from the Tcl dict and set the fields of 
  # the 'ShadowOptions' object.
  var opts = pixParses.RenderOptions()

  try:
    pixParses.shadowOptions(interp, objv[2], ptable, opts)

    shadow = img.shadow(
      offset = opts.offset,
      spread = opts.spread,
      blur   = opts.blur,
      color  = opts.color
    )
  except CatchableError as e:
    return pixUtils.errorMSG(interp, "pix(error): " & e.msg)

  let imgKey = shadow.toHexPtr()
  ptable.add(imgKey, shadow)

  Tcl.SetObjResult(interp, Tcl.NewStringObj(imgKey.cstring, -1))

  return Tcl.OK

proc pix_image_fillText(clientData: Tcl.TClientData, interp: Tcl.PInterp, objc: cint, objv: Tcl.PPObj): cint {.cdecl.} =
  # Fills the image with the rendered text.
  #
  # image  - [img]
  # object - [font::typeset] or [font::readFont] object
  # args   - A Tcl dict (options described below)
  #
  # There are two ways to use this proc:
  #
  # 1. With an [font::typeset] object:<br>
  #    * `$img arrangement {?matrix3 value}`<br>
  #    This will render the arrangement onto the image. If the matrix3 optional
  #    argument is provided, it will be used to transform the arrangement before
  #    rendering.
  #
  # 2. With a [font] object and a `text` string:<br>
  #    * `$img font text options`<br>
  #    This will render the text string onto the image using the font object.
  #    The options dict can be used to specify the following:
  #      #Begintable
  #      **transform** : A list transform to apply to the text.
  #      **bounds**    : A list bounds to use for the text.
  #      **hAlign**    : A Enum horizontal alignment of the text.
  #      **vAlign**    : A Enum vertical alignment of the text.
  #     #EndTable
  #
  # In either case, the [img] object is the first argument, and the [font::typeset]
  # or [font::readFont] object is the second argument.
  #
  # Returns: Nothing.
  if objc notin (3..5):
    let errMsg = "<img> <arrangement> ?matrix3? or " &
    "<img> <font> 'text' {?transform value bounds value ...?}"
    Tcl.WrongNumArgs(interp, 1, objv, errMsg.cstring)
    return Tcl.ERROR

  # Image
  let ptable = cast[PixTable](clientData)
  let img = ptable.load(interp, objv[1], pixie.Image)
  if img.isNil: return Tcl.ERROR

  # Font or arrangement.
  let arg2 = $objv[2]

  if ptable.has(arg2, pixie.Arrangement):
    # Arrangement
    let arrangement = ptable.get(arg2, pixie.Arrangement)
    if objc == 4:
      let matrix3 = objv[3].getMtx()
      try:
        # Use the fillText method of the image to render text based on the given arrangement.
        # The arrangement object contains pre-calculated positions and styles for text glyphs.
        # The matrix3 argument is a transformation matrix that will be applied to the text.
        # This allows for transformations such as scaling, rotation, or translation of the text.
        img.fillText(arrangement, matrix3)
      except PixieError as e:
        return pixUtils.errorMSG(interp, "pix(error): " & e.msg)

    else:
      try:
        img.fillText(arrangement)
      except PixieError as e:
        return pixUtils.errorMSG(interp, "pix(error): " & e.msg)
  else:
    # Font
    let font = ptable.load(interp, objv[2], pixie.Font)
    if font.isNil: return Tcl.ERROR

    if objc < 4:
      return pixUtils.errorMSG(interp,
        "pix(error): 'text' argument is required when using a font object."
      )

    let text = $objv[3]
    # Create a new RenderOptions object to store font rendering options.
    var opts = pixParses.RenderOptions()

    try:
      if objc == 5:
        pixParses.fontOptions(interp, objv[4], opts)

        img.fillText(
          font,
          text,
          transform = opts.transform,
          bounds = opts.bounds,
          hAlign = opts.hAlign,
          vAlign = opts.vAlign
        )
      else:
        img.fillText(font, text)
    except CatchableError as e:
      return pixUtils.errorMSG(interp, "pix(error): " & e.msg)

  return Tcl.OK

proc pix_image_resize(clientData: Tcl.TClientData, interp: Tcl.PInterp, objc: cint, objv: Tcl.PPObj): cint {.cdecl.} =
  # Resize an image to a given height and width.
  #
  # image  - [img]
  # size   - A list {width height}
  #
  # Returns: A new [img] handle.
  if objc != 3:
    Tcl.WrongNumArgs(interp, 1, objv, "<img> size")
    return Tcl.ERROR

  # Image
  let ptable = cast[PixTable](clientData)
  let img = ptable.load(interp, objv[1], pixie.Image)
  if img.isNil: return Tcl.ERROR

  # Gets size.
  var width, height: int

  if getListInt(interp, objv[2], width, height, 
    "wrong # args: 'size' should be {width height}") != Tcl.OK:
    return Tcl.ERROR

  # We create a new image with the new size
  # This takes care of creating a new image with the correct size
  # and scaling the image.  The `pix::img::resize` proc is smart enough
  # to scale the image to the new size.
  let newimg = try:
    img.resize(width, height)
  except PixieError as e:
    return pixUtils.errorMSG(interp, "pix(error): " & e.msg)

  let imgKey = newimg.toHexPtr()
  ptable.add(imgKey, newimg)

  Tcl.SetObjResult(interp, Tcl.NewStringObj(imgKey.cstring, -1))

  return Tcl.OK

proc pix_image_getSize(clientData: Tcl.TClientData, interp: Tcl.PInterp, objc: cint, objv: Tcl.PPObj): cint {.cdecl.} =
  # Gets image size.
  #
  # image - [img]
  #
  # Returns: A Tcl dictionary with keys containing the width and the 
  # height of the [img].
  if objc != 2:
    Tcl.WrongNumArgs(interp, 1, objv, "<img>")
    return Tcl.ERROR

  # Image
  let ptable = cast[PixTable](clientData)
  let img = ptable.load(interp, objv[1], pixie.Image)
  if img.isNil: return Tcl.ERROR

  Tcl.SetObjResult(interp, img.toDictObj())

  return Tcl.OK

proc pix_image_getPixel(clientData: Tcl.TClientData, interp: Tcl.PInterp, objc: cint, objv: Tcl.PPObj): cint {.cdecl.} =
  # Gets a pixel at {x y} or returns transparent black if outside of bounds.
  #
  # image        - [img]
  # coordinates  - A list {x y} (x column of the pixel, y row of the pixel)
  #
  # Returns: A Tcl dictionary with keys {r g b a} representing 
  # the red, green, blue, and alpha (opacity) values of the pixel
  # color in ColorRGBX (premultiplied).
  if objc != 3:
    Tcl.WrongNumArgs(interp, 1, objv, "<img> {x y}")
    return Tcl.ERROR

  # Image
  let ptable = cast[PixTable](clientData)
  let img = ptable.load(interp, objv[1], pixie.Image)
  if img.isNil: return Tcl.ERROR

  # Gets coordinates.
  var x, y: int

  if getListInt(interp, objv[2], x, y, 
    "wrong # args: 'coordinates' should be {x y}") != Tcl.OK:
    return Tcl.ERROR

  let data = img[x, y]

  Tcl.SetObjResult(interp, data.toDictObj())

  return Tcl.OK

proc pix_image_setColor(clientData: Tcl.TClientData, interp: Tcl.PInterp, objc: cint, objv: Tcl.PPObj): cint {.cdecl.} =
  # Sets a color at {x y} or does nothing if outside of bounds.
  #
  # image       - [img]
  # coordinates - A list {x y}
  # color       - string [color]
  #
  # Returns: Nothing.
  if objc != 4:
    Tcl.WrongNumArgs(interp, 1, objv, "<img> coordinates color")
    return Tcl.ERROR

  # Image
  let ptable = cast[PixTable](clientData)
  let img = ptable.load(interp, objv[1], pixie.Image)
  if img.isNil: return Tcl.ERROR

  # Gets coordinates.
  var x, y: int

  if getListInt(interp, objv[2], x, y, 
    "wrong # args: 'coordinates' should be {x y}") != Tcl.OK:
    return Tcl.ERROR

  try:
    img[x, y] = getColor(objv[3], ptable)
  except InvalidColor as e:
    return pixUtils.errorMSG(interp, "pix(error): " & e.msg)

  return Tcl.OK

proc pix_image_applyOpacity(clientData: Tcl.TClientData, interp: Tcl.PInterp, objc: cint, objv: Tcl.PPObj): cint {.cdecl.} =
  # Multiplies the alpha channel of the entire image by a given factor.
  #
  # image   - [img]
  # opacity - factor between 0.0 (transparent) and 1.0 (opaque).
  #
  # Returns: Nothing.
  if objc != 3:
    Tcl.WrongNumArgs(interp, 1, objv, "<img> opacity")
    return Tcl.ERROR

  # Image
  let ptable = cast[PixTable](clientData)
  let img = ptable.load(interp, objv[1], pixie.Image)
  if img.isNil: return Tcl.ERROR

  # Gets opacity.
  img.applyOpacity(objv[2].getFloat())

  return Tcl.OK

proc pix_image_ceil(clientData: Tcl.TClientData, interp: Tcl.PInterp, objc: cint, objv: Tcl.PPObj): cint {.cdecl.} =
  # A value of 0 stays 0. Anything else turns into 255.
  #
  # image - [img]
  #
  # The `pix::img::ceil` proc takes an image and replaces all pixels that are
  # not fully transparent (i.e. have an alpha of 0) with a pixel that
  # is fully opaque (i.e. has an alpha of 255). This is useful for
  # creating masks from images.
  #
  # Returns: Nothing.
  if objc != 2:
    Tcl.WrongNumArgs(interp, 1, objv, "<img>")
    return Tcl.ERROR

  # Image
  let ptable = cast[PixTable](clientData)
  let img = ptable.load(interp, objv[1], pixie.Image)
  if img.isNil: return Tcl.ERROR

  img.ceil()

  return Tcl.OK

proc pix_image_diff(clientData: Tcl.TClientData, interp: Tcl.PInterp, objc: cint, objv: Tcl.PPObj): cint {.cdecl.} =
  # Compares two images and calculates their difference.
  #
  # masterimage - The reference [img]
  # image       - The [img] to compare against the reference
  #
  # Returns: A Tcl dictionary containing the following keys:<br>
  # #Begintable
  # *score* : A value between 0 (identical) and 1 (completely different).
  # *img* : A new [img] object visualizing the differences.
  # #EndTable
  if objc != 3:
    Tcl.WrongNumArgs(interp, 1, objv, "<masterimg> <img>")
    return Tcl.ERROR

  let ptable = cast[PixTable](clientData)

  # Image master
  let masterimg = ptable.load(interp, objv[1], pixie.Image)
  if masterimg.isNil: return Tcl.ERROR

  # Image
  let img = ptable.load(interp, objv[2], pixie.Image)
  if img.isNil: return Tcl.ERROR

  let (score, newimg) = try:
    masterimg.diff(img)
  except PixieError as e:
    return pixUtils.errorMSG(interp, "pix(error): " & e.msg)

  let imgKey = newimg.toHexPtr()
  ptable.add(imgKey, newimg)

  let dictObj = Tcl.NewDictObj()

  discard Tcl.DictObjPut(nil, dictObj, Tcl.NewStringObj("score", 5), Tcl.NewDoubleObj(score))
  discard Tcl.DictObjPut(nil, dictObj, Tcl.NewStringObj("img", 3), Tcl.NewStringObj(imgKey.cstring, -1))

  Tcl.SetObjResult(interp, dictObj)

  return Tcl.OK

proc pix_image_flipHorizontal(clientData: Tcl.TClientData, interp: Tcl.PInterp, objc: cint, objv: Tcl.PPObj): cint {.cdecl.} =
  # This method modifies the image in place, flipping it around the Y-axis.
  #
  # image - [img]
  #
  # As a result, the left and right sides of the image are swapped.
  # This operation is useful for creating mirror images or for certain graphical effects.
  #
  # Returns: Nothing.
  if objc != 2:
    Tcl.WrongNumArgs(interp, 1, objv, "<img>")
    return Tcl.ERROR

  # Image
  let ptable = cast[PixTable](clientData)
  let img = ptable.load(interp, objv[1], pixie.Image)
  if img.isNil: return Tcl.ERROR

  img.flipHorizontal()

  return Tcl.OK

proc pix_image_flipVertical(clientData: Tcl.TClientData, interp: Tcl.PInterp, objc: cint, objv: Tcl.PPObj): cint {.cdecl.} =
  # This method modifies the image in place, flipping it around the X-axis.
  #
  # image - [img]
  #
  # As a result, the top and bottom sides of the image are swapped.
  # This operation is useful for creating mirror images or for certain graphical effects.
  #
  # Returns: Nothing.
  if objc != 2:
    Tcl.WrongNumArgs(interp, 1, objv, "<img>")
    return Tcl.ERROR

  # Image
  let ptable = cast[PixTable](clientData)
  let img = ptable.load(interp, objv[1], pixie.Image)
  if img.isNil: return Tcl.ERROR

  img.flipVertical()

  return Tcl.OK

proc pix_image_getColor(clientData: Tcl.TClientData, interp: Tcl.PInterp, objc: cint, objv: Tcl.PPObj): cint {.cdecl.} =
  # Gets a color at {x y} or returns transparent black if outside of bounds.
  #
  # image        - [img]
  # coordinates  - A list {x y}
  #
  # Returns: A Tcl dictionary with keys {r g b a} representing
  # the red, green, blue, and alpha (opacity) values of the pixel 
  # color in Color object format (red (0-1), green (0-1), blue (0-1), alpha (0-1)).
  if objc != 3:
    Tcl.WrongNumArgs(interp, 1, objv, "<img> coordinates")
    return Tcl.ERROR

  # Image
  let ptable = cast[PixTable](clientData)
  let img = ptable.load(interp, objv[1], pixie.Image)
  if img.isNil: return Tcl.ERROR

  # Gets coordinates.
  var x, y: int

  if getListInt(interp, objv[2], x, y, 
    "wrong # args: 'coordinates' should be {x y}") != Tcl.OK:
    return Tcl.ERROR

  # Retrieve the color of the pixel at coordinates {x y} from the image.
  let color = img.getColor(x, y)

  Tcl.SetObjResult(interp, color.toDictObj())

  return Tcl.OK

proc pix_image_inside(clientData: Tcl.TClientData, interp: Tcl.PInterp, objc: cint, objv: Tcl.PPObj): cint {.cdecl.} =
  # Returns true if {x y} is inside the image, false otherwise.
  #
  # image        - [img]
  # coordinates  - A list {x y}
  #
  if objc != 3:
    Tcl.WrongNumArgs(interp, 1, objv, "<img> coordinates")
    return Tcl.ERROR

  # Image
  let ptable = cast[PixTable](clientData)
  let img = ptable.load(interp, objv[1], pixie.Image)
  if img.isNil: return Tcl.ERROR

  # Gets coordinates.
  var x, y: int

  if getListInt(interp, objv[2], x, y, 
    "wrong # args: 'coordinates' should be {x y}") != Tcl.OK:
    return Tcl.ERROR

  Tcl.SetObjResult(interp, Tcl.NewIntObj(
    cint(img.inside(x, y)))
  )

  return Tcl.OK

proc pix_image_invert(clientData: Tcl.TClientData, interp: Tcl.PInterp, objc: cint, objv: Tcl.PPObj): cint {.cdecl.} =
  # Inverts all of the colors and alpha.
  #
  # image - [img]
  #
  # This will flip the image by changing the color and alpha of every pixel.
  # The result will be a new image where every pixel is the exact opposite of
  # the corresponding pixel in the original image.
  #
  # For example, if the original image is entirely white, the resulting image
  # will be entirely black. If the original image is entirely black, the
  # resulting image will be entirely white.
  # This is useful for things like getting the negative of an image, or
  # creating a **reverse** version of an image.
  #
  # Returns: Nothing.
  if objc != 2:
    Tcl.WrongNumArgs(interp, 1, objv, "<img>")
    return Tcl.ERROR

  # Image
  let ptable = cast[PixTable](clientData)
  let img = ptable.load(interp, objv[1], pixie.Image)
  if img.isNil: return Tcl.ERROR

  # Invert the image.
  img.invert()

  return Tcl.OK

proc pix_image_isOneColor(clientData: Tcl.TClientData, interp: Tcl.PInterp, objc: cint, objv: Tcl.PPObj): cint {.cdecl.} =
  # Checks if the entire image is the same color.
  #
  # image - [img]
  #
  # Returns: A Tcl boolean value.
  if objc != 2:
    Tcl.WrongNumArgs(interp, 1, objv, "<img>")
    return Tcl.ERROR

  # Image
  let ptable = cast[PixTable](clientData)
  let img = ptable.load(interp, objv[1], pixie.Image)
  if img.isNil: return Tcl.ERROR

  Tcl.SetObjResult(interp, Tcl.NewIntObj(
    cint(img.isOneColor()))
  )

  return Tcl.OK

proc pix_image_isOpaque(clientData: Tcl.TClientData, interp: Tcl.PInterp, objc: cint, objv: Tcl.PPObj): cint {.cdecl.} =
  # Checks if the entire image is opaque (alpha values are all 255).
  #
  # image - [img]
  #
  # Returns: A Tcl boolean value.
  if objc != 2:
    Tcl.WrongNumArgs(interp, 1, objv, "<img>")
    return Tcl.ERROR

  # Image
  let ptable = cast[PixTable](clientData)
  let img = ptable.load(interp, objv[1], pixie.Image)
  if img.isNil: return Tcl.ERROR

  Tcl.SetObjResult(interp, Tcl.NewIntObj(
    cint(img.isOpaque()))
  )

  return Tcl.OK

proc pix_image_isTransparent(clientData: Tcl.TClientData, interp: Tcl.PInterp, objc: cint, objv: Tcl.PPObj): cint {.cdecl.} =
  # Checks if this image is fully transparent or not.
  #
  # image - [img]
  #
  # Returns true, false otherwise.
  if objc != 2:
    Tcl.WrongNumArgs(interp, 1, objv, "<img>")
    return Tcl.ERROR

  # Image
  let ptable = cast[PixTable](clientData)
  let img = ptable.load(interp, objv[1], pixie.Image)
  if img.isNil: return Tcl.ERROR

  Tcl.SetObjResult(interp, Tcl.NewIntObj(
    cint(img.isTransparent()))
  )

  return Tcl.OK

proc pix_image_magnifyBy2(clientData: Tcl.TClientData, interp: Tcl.PInterp, objc: cint, objv: Tcl.PPObj): cint {.cdecl.} =
  # Scales image up by 2 ^ power.
  #
  # image  - [img]
  # power  - Integer value (optional:1)
  #
  # If only one argument is given (i.e. the image object), just magnify by 2.
  # This is a convenience for the user.
  #
  # Returns: A *new* handle [img] object.
  if objc notin [2, 3]:
    Tcl.WrongNumArgs(interp, 1, objv, "<img> ?power?")
    return Tcl.ERROR

  # Image
  let ptable = cast[PixTable](clientData)
  let img = ptable.load(interp, objv[1], pixie.Image)
  if img.isNil: return Tcl.ERROR

  # The result is stored in newimg.
  let newimg = try:
    if objc == 3:
      img.magnifyBy2(objv[2].getInt())
    else:
      img.magnifyBy2()
  except PixieError as e:
    return pixUtils.errorMSG(interp, "pix(error): " & e.msg)

  let imgKey = newimg.toHexPtr()
  ptable.add(imgKey, newimg)

  Tcl.SetObjResult(interp, Tcl.NewStringObj(imgKey.cstring, -1))

  return Tcl.OK

proc pix_image_minifyBy2(clientData: Tcl.TClientData, interp: Tcl.PInterp, objc: cint, objv: Tcl.PPObj): cint {.cdecl.} =
  # Scales the image down by an integer scale.
  #
  # image  - [img]
  # power  - Integer value (optional:1)
  #
  # We were given an integer power as an argument, so we call
  # img.minifyBy2() with that power. This will scale the image
  # down by 2^power.
  #
  # Returns: A *new* handle [img] object.
  if objc notin [2, 3]:
    Tcl.WrongNumArgs(interp, 1, objv, "<img> ?power?")
    return Tcl.ERROR

  # Image
  let ptable = cast[PixTable](clientData)
  let img = ptable.load(interp, objv[1], pixie.Image)
  if img.isNil: return Tcl.ERROR

  let newimg = try:
    if objc == 3:
      img.minifyBy2(objv[2].getInt())
    else:
      img.minifyBy2()
  except PixieError as e:
    return pixUtils.errorMSG(interp, "pix(error): " & e.msg)

  let imgKey = newimg.toHexPtr()
  ptable.add(imgKey, newimg)

  Tcl.SetObjResult(interp, Tcl.NewStringObj(imgKey.cstring, -1))

  return Tcl.OK

proc pix_image_opaqueBounds(clientData: Tcl.TClientData, interp: Tcl.PInterp, objc: cint, objv: Tcl.PPObj): cint {.cdecl.} =
  # Checks the bounds of opaque pixels.
  #
  # image - [img]
  #
  # Some images have transparency around them,
  # use this to find just the visible part of the image and then use subImage to cut
  # it out. Returns zero rect if whole image is transparent,
  # or just the size of the image if no edge is transparent.
  #
  # Returns A Tcl dictionary with keys {x y w h}.
  if objc != 2:
    Tcl.WrongNumArgs(interp, 1, objv, "<img>")
    return Tcl.ERROR

  # Image
  let ptable = cast[PixTable](clientData)
  let img = ptable.load(interp, objv[1], pixie.Image)
  if img.isNil: return Tcl.ERROR

  let rect = img.opaqueBounds()

  Tcl.SetObjResult(interp, rect.toDictObj())

  return Tcl.OK

proc pix_image_rotate90(clientData: Tcl.TClientData, interp: Tcl.PInterp, objc: cint, objv: Tcl.PPObj): cint {.cdecl.} =
  # Rotates the image 90 degrees clockwise.
  #
  # image - [img]
  #
  # Returns: Nothing.
  if objc != 2:
    Tcl.WrongNumArgs(interp, 1, objv, "<img>")
    return Tcl.ERROR

  # Image
  let ptable = cast[PixTable](clientData)
  let img = ptable.load(interp, objv[1], pixie.Image)
  if img.isNil: return Tcl.ERROR

  try:
    img.rotate90()
  except PixieError as e:
    return pixUtils.errorMSG(interp, "pix(error): " & e.msg)

  return Tcl.OK

proc pix_image_subImage(clientData: Tcl.TClientData, interp: Tcl.PInterp, objc: cint, objv: Tcl.PPObj): cint {.cdecl.} =
  # Gets a sub image from this image.
  #
  # image        - [img]
  # coordinates  - A list {x y}
  # size         - A list {width height}
  #
  # The subImage function extracts a portion of the original image starting at {x y} 
  # and spanning the width and height specified.
  #
  # Returns: A *new* handle [img] object.
  if objc != 4:
    Tcl.WrongNumArgs(interp, 1, objv, "<img> coordinates size")
    return Tcl.ERROR

  # Image
  let ptable = cast[PixTable](clientData)
  let img = ptable.load(interp, objv[1], pixie.Image)
  if img.isNil: return Tcl.ERROR

  # Coordinates
  var x, y, width, height: int

  if getListInt(interp, objv[2], x, y, 
    "wrong # args: 'coordinates' should be {x y}") != Tcl.OK:
    return Tcl.ERROR

  # Size
  if getListInt(interp, objv[3], width, height, 
    "wrong # args: 'size' should be {width height}") != Tcl.OK:
    return Tcl.ERROR

  # Create a subimage from the given image (img) based on specified 
  # coordinates and size.
  let subimage = try:
    img.subImage(x, y, width, height)
  except PixieError as e:
    return pixUtils.errorMSG(interp, "pix(error): " & e.msg)

  let imgKey = subimage.toHexPtr()
  ptable.add(imgKey, subimage)

  Tcl.SetObjResult(interp, Tcl.NewStringObj(imgKey.cstring, -1))

  return Tcl.OK

proc pix_image_superImage(clientData: Tcl.TClientData, interp: Tcl.PInterp, objc: cint, objv: Tcl.PPObj): cint {.cdecl.} =
  # Either cuts a sub image or returns a super image with padded transparency.
  #
  # image        - [img]
  # coordinates  - A list {x y}
  # size         - A list {width height}
  #
  # If the coordinates and size of the superImage are within the bounds of the original image,
  # a sub image is cut from the original image.
  #
  # If the coordinates and size of the superImage are outside the bounds of the original image,
  # a super image is created with the original image centered and padded with transparency.
  # The resulting super image is always the size specified in the arguments.
  #
  # If the resulting super image is different from the original image, a new image is created.
  # If the resulting super image is the same as the original image, the original image is returned.
  #
  # Returns: A *new* handle [img] object.
  if objc != 4:
    Tcl.WrongNumArgs(interp, 1, objv, "<img> coordinates size")
    return Tcl.ERROR

  # Image
  let ptable = cast[PixTable](clientData)
  let img = ptable.load(interp, objv[1], pixie.Image)
  if img.isNil: return Tcl.ERROR

  # Coordinates
  var x, y, width, height: int

  if getListInt(interp, objv[2], x, y, 
    "wrong # args: 'coordinates' should be {x y}") != Tcl.OK:
    return Tcl.ERROR

  # Size
  if getListInt(interp, objv[3], width, height, 
    "wrong # args: 'size' should be {width height}") != Tcl.OK:
    return Tcl.ERROR

  let subimage = try:
    img.superImage(x, y, width, height)
  except PixieError as e:
    return pixUtils.errorMSG(interp, "pix(error): " & e.msg)

  let imgKey = subimage.toHexPtr()
  ptable.add(imgKey, subimage)

  Tcl.SetObjResult(interp, Tcl.NewStringObj(imgKey.cstring, -1))

  return Tcl.OK

proc pix_image_fillGradient(clientData: Tcl.TClientData, interp: Tcl.PInterp, objc: cint, objv: Tcl.PPObj): cint {.cdecl.} =
  # Fills with the Paint gradient.
  #
  # image  - [img]
  # paint  - [paint]
  #
  # Returns: Nothing.
  if objc != 3:
    Tcl.WrongNumArgs(interp, 1, objv, "<img> <paint>")
    return Tcl.ERROR

  # Image
  let ptable = cast[PixTable](clientData)
  let img = ptable.load(interp, objv[1], pixie.Image)
  if img.isNil: return Tcl.ERROR

  # Paint
  let paint = ptable.load(interp, objv[2], pixie.Paint)
  if paint.isNil: return Tcl.ERROR

  try:
    img.fillGradient(paint)
  except PixieError as e:
    return pixUtils.errorMSG(interp, "pix(error): " & e.msg)

  return Tcl.OK

proc pix_image_strokeText(clientData: Tcl.TClientData, interp: Tcl.PInterp, objc: cint, objv: Tcl.PPObj): cint {.cdecl.} =
  # This procedure is responsible for rendering text onto an image with various styling options.
  #
  # image       - [img].
  # object      - This can either be a 'arrangement' or a [font] object.
  # text        - If the object is a [font] object, this parameter is the text string that needs to be rendered on the image.
  # options     - Check out the description below.
  #
  # * *arroptions*  : (Optional) A Tcl dictionary that contains various attributes for styling the text stroke. 
  #                 These attributes include:<br>
  #                 #Begintable
  #                 **transform**   : A list representing a transformation matrix to apply.
  #                 **strokeWidth** : A double value specifying the width of the stroke.
  #                 **lineCap**     : An enumeration value describing the shape of the stroke's end caps.
  #                 **lineJoin**    : An enumeration value for the shape of the corners in joined lines.
  #                 **miterLimit**  : A double value that limits the length of the miter when lineJoin is set to 'MiterJoin'.
  #                 **dashes**      : A list indicating the pattern for dashed lines.
  #                 #EndTable
  # * *fontoptions* : (Optional) A Tcl dictionary that provides additional styling options specific to the font rendering process:<br>
  #                 #Begintable
  #                 **transform** : A list for a transformation matrix to apply to the text.
  #                 **bounds**    : A list defining the bounding box for the text rendering region.
  #                 **hAlign**    : An enumeration for horizontal alignment of the text.
  #                 **vAlign**    : An enumeration for vertical alignment of the text.
  #                 #EndTable
  #
  # Returns: Nothing.
  if objc notin (3..5):
    let errMsg = "<img> <arrangement> {?transform value strokeWidth value lineCap value ...?} or " &
    "<img> <font> 'text' {?transform value bounds value ...?}"
    Tcl.WrongNumArgs(interp, 1, objv, errMsg.cstring)
    return Tcl.ERROR

  # Image
  let ptable = cast[PixTable](clientData)
  let img = ptable.load(interp, objv[1], pixie.Image)
  if img.isNil: return Tcl.ERROR

  # Font or Arrangement.
  let arg2 = $objv[2]

  # Arrangement
  if ptable.has(arg2, pixie.Arrangement):
    let arrangement = ptable.get(arg2, pixie.Arrangement)
    var opts = pixParses.RenderOptions()

    try:
      if objc == 4:
        pixParses.dictOptions(interp, objv[3], opts)

        img.strokeText(
          arrangement,
          transform = opts.transform,
          strokeWidth = opts.strokeWidth,
          lineCap = opts.lineCap,
          lineJoin = opts.lineJoin,
          dashes = opts.dashes,
          miterLimit = opts.miterLimit
        )
      else:
        img.strokeText(arrangement)
    except CatchableError as e:
      return pixUtils.errorMSG(interp, "pix(error): " & e.msg)
  else:
    # Font
    let font = ptable.load(interp, objv[2], pixie.Font)
    if font.isNil: return Tcl.ERROR

    if objc < 4:
      return pixUtils.errorMSG(interp,
        "pix(error): If <font> is present, a 'text' must be associated."
      )

    let text = $objv[3]
    var opts = pixParses.RenderOptions()

    try:
      if objc == 5:
        pixParses.fontOptions(interp, objv[4], opts)

        img.strokeText(
          font,
          text,
          transform = opts.transform,
          strokeWidth = opts.strokeWidth,
          lineCap = opts.lineCap,
          lineJoin = opts.lineJoin,
          dashes = opts.dashes,
          bounds = opts.bounds,
          hAlign = opts.hAlign,
          vAlign = opts.vAlign,
          miterLimit = opts.miterLimit
        )
      else:
        img.strokeText(font, text)
    except CatchableError as e:
      return pixUtils.errorMSG(interp, "pix(error): " & e.msg)

  return Tcl.OK

proc pix_image_toGrayScale(clientData: Tcl.TClientData, interp: Tcl.PInterp, objc: cint, objv: Tcl.PPObj): cint {.cdecl.} =
  # Converts an image to grayscale.
  #
  # img         - <img> object
  # handleAlpha - Boolean value that indicates whether to handle the alpha channel (optional:true).
  #
  # Returns: nothing.

  if objc notin [2, 3]:
    Tcl.WrongNumArgs(interp, 1, objv, "<img> ?handleAlpha?")
    return Tcl.ERROR

  # Image
  let ptable = cast[PixTable](clientData)
  let img = ptable.load(interp, objv[1], pixie.Image)
  if img.isNil: return Tcl.ERROR

  # Handle Alpha
  var handleAlpha = true
  if objc == 3:
    handleAlpha = objv[2].getBool()

  if handleAlpha:
    for px in img.data.mitems:
      let g = uint8(clamp(
        0.299 * px.r.float + 0.587 * px.g.float + 0.114 * px.b.float + 0.5,
        0.0, 255.0))
      px = ColorRGBX(r: g, g: g, b: g, a: 255)
  else:
    for px in img.data.mitems:
      let c = px.rgba()
      let g = uint8(clamp(
        0.299 * c.r.float + 0.587 * c.g.float + 0.114 * c.b.float + 0.5,
        0.0, 255.0))
      px = rgba(g, g, g, c.a).rgbx()

  return Tcl.OK

proc pix_image_setPixels(clientData: Tcl.TClientData, interp: Tcl.PInterp, objc: cint, objv: Tcl.PPObj): cint {.cdecl.} =
  # Replaces all the pixels of an image with the content of a binary buffer.
  #
  # image - [img]
  # data  - A byte array of width * height * 4 bytes, rows from top to bottom,
  #         each pixel as R G B A with premultiplied alpha.
  #
  # Returns: Nothing.
  if objc != 3:
    Tcl.WrongNumArgs(interp, 1, objv, "<img> data")
    return Tcl.ERROR

  # Image
  let ptable = cast[PixTable](clientData)
  let img = ptable.load(interp, objv[1], pixie.Image)
  if img.isNil: return Tcl.ERROR

  # Buffer
  var length: Tcl.Size
  let bytes = Tcl.GetBytesFromObj(interp, objv[2], length)
  if bytes.isNil: return Tcl.ERROR

  let expected = img.data.len * sizeof(ColorRGBX)
  if int(length) != expected:
    return pixUtils.errorMSG(interp,
      "pix(error): 'data' should be " & $expected & 
      " bytes, got " & $int(length) & "."
    )

  if expected > 0:
    copyMem(img.data[0].addr, bytes, expected)

  return Tcl.OK

proc pix_image_setColors(clientData: Tcl.TClientData, interp: Tcl.PInterp, objc: cint, objv: Tcl.PPObj): cint {.cdecl.} =
  # Replaces all the colors of an image with the content of a binary buffer.
  #
  # image - [img]
  # data  - A byte array of width * height * 4 bytes, rows from top to bottom,
  #         each color as R G B A with straight (non premultiplied) alpha.
  #         A Tcl list is not accepted: convert a flat list {r g b a r g b a ...}
  #         with [binary format c* $list], and flatten a nested list
  #         {{r g b a} ...} first with [concat {*}$list].
  #         Values outside 0-255 are truncated by [binary format].
  #
  # Returns: Nothing.
  if objc != 3:
    Tcl.WrongNumArgs(interp, 1, objv, "<img> data")
    return Tcl.ERROR

  # Image
  let ptable = cast[PixTable](clientData)
  let img = ptable.load(interp, objv[1], pixie.Image)
  if img.isNil: return Tcl.ERROR

  # Buffer
  var length: Tcl.Size
  let bytes = Tcl.GetBytesFromObj(interp, objv[2], length)
  if bytes.isNil: return Tcl.ERROR

  let expected = img.data.len * 4
  if int(length) != expected:
    return pixUtils.errorMSG(interp,
      "pix(error): 'data' should be " & $expected & 
      " bytes, got " & $int(length) & "."
    )

  let src = cast[ptr UncheckedArray[uint8]](bytes)
  for i in 0 ..< img.data.len:
    let p = i * 4
    let a = src[p+3]
    img.data[i] =
      if a == 255: 
        rgbx(src[p], src[p+1], src[p+2], 255)
      else: 
        rgba(src[p], src[p+1], src[p+2], a).rgbx()

  return Tcl.OK

proc pix_image_destroy(clientData: Tcl.TClientData, interp: Tcl.PInterp, objc: cint, objv: Tcl.PPObj): cint {.cdecl.} =
  # Destroy the [img] or all images if special word `all` is specified.
  #
  # value - [img] object or string
  #
  # Returns: Nothing.
  if objc != 2:
    Tcl.WrongNumArgs(interp, 1, objv, "<img>|string('all')")
    return Tcl.ERROR
  
  let ptable = cast[PixTable](clientData)
  let key = $objv[1]

  # Image
  if key == "all":
    ptable.clear(pixie.Image)
  else:
    ptable.delKey(key, pixie.Image)

  return Tcl.OK