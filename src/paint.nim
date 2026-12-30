# Copyright (c) 2024-2026 Nicolas ROBERT.
# Distributed under MIT license. Please see LICENSE for details.

proc pix_paint(clientData: Tcl.TClientData, interp: Tcl.PInterp, objc: cint, objv: Tcl.PPObj): cint {.cdecl.} =
  # Creates and returns a new paint object.
  #
  # paintKind - Enum value (PaintKind)
  #
  # Returns: A *new* handle [paint] object.
  if objc != 2:
    Tcl.WrongNumArgs(interp, 1, objv, "enum:PaintKind")
    return Tcl.ERROR
  
  let ptable = cast[PixTable](clientData)
  var paint: pixie.Paint

  try:
    paint = newPaint(
      getEnum[PaintKind](objv[1])
    )
  except CatchableError as e:
    return pixUtils.errorMSG(interp, "pix(error): " & e.msg)

  let paintKey = paint.toHexPtr()
  ptable.add(paintKey, paint)

  Tcl.SetObjResult(interp, Tcl.NewStringObj(paintKey.cstring, -1))

  return Tcl.OK

proc pix_paint_configure(clientData: Tcl.TClientData, interp: Tcl.PInterp, objc: cint, objv: Tcl.PPObj): cint {.cdecl.} =
  # Configures the parameters of a paint object.
  #
  # paint   - [paint] object handle
  # options - A Tcl list of key-value pairs (see supported options below).
  #
  # #Begintable
  #  **image**                   : [img] object handle.
  #  **imageMat**                : 3x3 transformation matrix (list of 9 numbers).
  #  **color**                   : Color string.
  #  **blendMode**               : Enum value (BlendMode).
  #  **opacity**                 : Double value (0 to 1).
  #  **gradientHandlePositions** : List coordinates {{x y} {x y}}.
  #  **gradientStops**           : List of color stops {{color offset} {color1 offset1}}.
  # #EndTable
  #
  # Returns: Nothing.
  if objc != 3:
    Tcl.WrongNumArgs(interp, 1, objv, "<paint> {?image value color value ...?}")
    return Tcl.ERROR

  var
    x, y: float32
    count, subcount, len: Tcl.Size
    elements, subelements, stop: Tcl.PPObj

  # Paint
  let ptable = cast[PixTable](clientData)
  let paint = ptable.load(interp, objv[1], pixie.Paint)
  if paint.isNil: return Tcl.ERROR

  # Dict
  if Tcl.ListObjGetElements(interp, objv[2], count, elements) != Tcl.OK:
    return Tcl.ERROR

  if count mod 2 != 0:
    return pixUtils.errorMSG(interp,
      "wrong # args: 'options' should be a list of {?key value key1 value1 ...?}"
    )

  try:
    for i in countup(0, count - 1, 2):
      let
        mkey = Tcl.GetString(elements[i])
        value = elements[i+1]
      case mkey:
        of "color":
          paint.color = getColor(value, ptable)
        of "opacity":
          paint.opacity = getFloat(value, true)
        of "blendMode":
          paint.blendMode = getEnum[BlendMode](value)
        of "image":
          paint.image = ptable.get($value, pixie.Image)
        of "imageMat":
          paint.imageMat = getMtx(value, true)
        of "gradientHandlePositions":
          # Positions
          if Tcl.ListObjGetElements(interp, value, subcount, subelements) != Tcl.OK:
            return Tcl.ERROR
          if subcount != 0:
            var positions = newSeq[vmath.Vec2]()
            for j in 0..subcount-1:
              if getListFloat(interp, subelements[j], x, y, 
                "wrong # args: 'gradient positions' should be {x y}") != Tcl.OK:
                return Tcl.ERROR
              positions.add(vec2(x, y))
            paint.gradientHandlePositions = positions
        of "gradientStops":
          if Tcl.ListObjGetElements(interp, value, subcount, subelements) != Tcl.OK:
            return Tcl.ERROR
          if subcount != 0:
            var colorstops = newSeq[ColorStop]()
            for j in 0..subcount-1:
              if Tcl.ListObjGetElements(interp, subelements[j], len, stop) != Tcl.OK:
                return Tcl.ERROR
              if len != 2:
                return pixUtils.errorMSG(interp,
                  "wrong # args: 'items' should be 'color' 'position'"
                )

              colorstops.add(ColorStop(
                  color: getColor(stop[0], ptable), 
                  position: getFloat(stop[1], true)
                )
              )
            paint.gradientStops = colorstops
        else:
          return pixUtils.errorMSG(interp,
            "wrong # args: Key '" & $mkey & "' not supported."
          )
  except CatchableError as e:
    return pixUtils.errorMSG(interp, "pix(error): " & e.msg)

  return Tcl.OK

proc pix_paint_get(clientData: Tcl.TClientData, interp: Tcl.PInterp, objc: cint, objv: Tcl.PPObj): cint {.cdecl.} =
  # Gets the parameters of a paint object.
  #
  # paint - [paint] object handle
  #
  # The dictionary includes the keys of [paint::configure], plus **kind**:
  #
  # #Begintable
  #  **kind**                    : Enum value (PaintKind).
  #  **blendMode**               : Enum value (BlendMode).
  #  **opacity**                 : Double value (0 to 1).
  #  **color**                   : A colour in hexalpha format.
  #  **image**                   : [img] object handle, or an empty string.
  #  **imageMat**                : 3x3 transformation matrix (list of 9 numbers).
  #  **gradientHandlePositions** : List coordinates {{x y} {x y}}.
  #  **gradientStops**           : List of color stops {{color offset} {color1 offset1}}.
  # #EndTable
  #
  # Returns: A Tcl dictionary object.
  if objc != 2:
    Tcl.WrongNumArgs(interp, 1, objv, "<paint>")
    return Tcl.ERROR

  # Paint
  let ptable = cast[PixTable](clientData)
  let paint = ptable.load(interp, objv[1], pixie.Paint)
  if paint.isNil: return Tcl.ERROR

  # Image handle only when the image is one of the pix table.
  var imgKey = ""
  if paint.image != nil:
    let key = toHexPtr(paint.image)
    if ptable.has(key, pixie.Image):
      imgKey = key

  let positionsObj = Tcl.NewListObj(0, nil)
  for p in paint.gradientHandlePositions:
    let pointObj = Tcl.NewListObj(0, nil)
    discard Tcl.ListObjAppendElement(nil, pointObj, Tcl.NewDoubleObj(p.x))
    discard Tcl.ListObjAppendElement(nil, pointObj, Tcl.NewDoubleObj(p.y))
    discard Tcl.ListObjAppendElement(nil, positionsObj, pointObj)

  let stopsObj = Tcl.NewListObj(0, nil)
  for s in paint.gradientStops:
    let stopObj = Tcl.NewListObj(0, nil)
    discard Tcl.ListObjAppendElement(nil, stopObj, Tcl.NewStringObj(cstring(s.color.toHexAlpha()), -1))
    discard Tcl.ListObjAppendElement(nil, stopObj, Tcl.NewDoubleObj(s.position))
    discard Tcl.ListObjAppendElement(nil, stopsObj, stopObj)

  let dictObj = Tcl.NewDictObj()
  discard Tcl.DictObjPut(nil, dictObj, Tcl.NewStringObj("kind", 4), Tcl.NewStringObj(cstring($paint.kind), -1))
  discard Tcl.DictObjPut(nil, dictObj, Tcl.NewStringObj("blendMode", 9), Tcl.NewStringObj(cstring($paint.blendMode), -1))
  discard Tcl.DictObjPut(nil, dictObj, Tcl.NewStringObj("opacity", 7), Tcl.NewDoubleObj(paint.opacity))
  discard Tcl.DictObjPut(nil, dictObj, Tcl.NewStringObj("color", 5), Tcl.NewStringObj(cstring(paint.color.toHexAlpha()), -1))
  discard Tcl.DictObjPut(nil, dictObj, Tcl.NewStringObj("image", 5), Tcl.NewStringObj(imgKey.cstring, -1))
  discard Tcl.DictObjPut(nil, dictObj, Tcl.NewStringObj("imageMat", 8), paint.imageMat.addToListObj())
  discard Tcl.DictObjPut(nil, dictObj, Tcl.NewStringObj("gradientHandlePositions", 23), positionsObj)
  discard Tcl.DictObjPut(nil, dictObj, Tcl.NewStringObj("gradientStops", 13), stopsObj)

  Tcl.SetObjResult(interp, dictObj)

  return Tcl.OK

proc pix_paint_copy(clientData: Tcl.TClientData, interp: Tcl.PInterp, objc: cint, objv: Tcl.PPObj): cint {.cdecl.} =
  # Creates a copy of the specified paint object.
  #
  # paint - [paint] object handle
  #
  # Returns: A *new* copied type [paint] object.
  if objc != 2:
    Tcl.WrongNumArgs(interp, 1, objv, "<paint>")
    return Tcl.ERROR

  # Paint
  let ptable = cast[PixTable](clientData)
  let paint = ptable.load(interp, objv[1], pixie.Paint)
  if paint.isNil: return Tcl.ERROR

  let copy = paint.copy()

  let paintKey = copy.toHexPtr()
  ptable.add(paintKey, copy)

  Tcl.SetObjResult(interp, Tcl.NewStringObj(paintKey.cstring, -1))

  return Tcl.OK

proc pix_paint_fillGradient(clientData: Tcl.TClientData, interp: Tcl.PInterp, objc: cint, objv: Tcl.PPObj): cint {.cdecl.} =
  # Fills an entire image using the gradient settings of the paint object.
  #
  # paint - [paint] object handle
  # image - [img] object handle
  #
  # Returns: Nothing.
  if objc != 3:
    Tcl.WrongNumArgs(interp, 1, objv, "<paint> <img>")
    return Tcl.ERROR

  let ptable = cast[PixTable](clientData)

  # Paint
  let paint = ptable.load(interp, objv[1], pixie.Paint)
  if paint.isNil: return Tcl.ERROR

  # Image
  let img = ptable.load(interp, objv[2], pixie.Image)
  if img.isNil: return Tcl.ERROR

  try:
    img.fillGradient(paint)
  except PixieError as e:
    return pixUtils.errorMSG(interp, "pix(error): " & e.msg)

  return Tcl.OK

proc pix_paint_asColor*(clientData: Tcl.TClientData, interp: Tcl.PInterp, objc: cint, objv: Tcl.PPObj): cint {.cdecl.} =
  # Gets color string from [paint] object.
  #
  # paint - [paint] object handle
  #
  # Returns: A colour in hexalpha format.
  if objc != 2:
    Tcl.WrongNumArgs(interp, 1, objv, "<paint>")
    return Tcl.ERROR

  # Color
  let ptable = cast[PixTable](clientData)
  let paint = ptable.load(interp, objv[1], pixie.Paint)
  if paint.isNil: return Tcl.ERROR

  if paint.kind != SolidPaint:
    let msg = "pix(error): Only solid paints can be converted to colour strings."
    return pixUtils.errorMSG(interp, msg)

  Tcl.SetObjResult(interp, Tcl.NewStringObj(
    cstring(paint.color.toHexAlpha()), -1
  ))

  return Tcl.OK

proc pix_paint_rgba*(clientData: Tcl.TClientData, interp: Tcl.PInterp, objc: cint, objv: Tcl.PPObj): cint {.cdecl.} =
  # Creates a [paint] object from RGBA color.
  #
  # r - Integer value (0 to 255)
  # g - Integer value (0 to 255)
  # b - Integer value (0 to 255)
  # a - Double value (0.0 to 1.0)
  #
  # Returns: A [paint] object.
  if objc != 5:
    Tcl.WrongNumArgs(interp, 1, objv, "r g b a")
    return Tcl.ERROR

  let 
    r = objv[1].getInt()
    g = objv[2].getInt()
    b = objv[3].getInt()
    a = objv[4].getFloat()

  var color: Color

  color.r = min(1.0, r / 255)
  color.g = min(1.0, g / 255)
  color.b = min(1.0, b / 255)
  color.a = min(1.0, a)

  let 
    ptable = cast[PixTable](clientData)
    paint = toSolidPaint(color)
    paintKey = paint.toHexPtr()

  ptable.add(paintKey, paint)

  Tcl.SetObjResult(interp, Tcl.NewStringObj(
    paintKey.cstring, -1
  ))

  return Tcl.OK

proc pix_paint_rgb*(clientData: Tcl.TClientData, interp: Tcl.PInterp, objc: cint, objv: Tcl.PPObj): cint {.cdecl.} =
  # Creates a [paint] object from RGB color. (alpha defaults to 1.0).
  #
  # r - Integer value (0 to 255)
  # g - Integer value (0 to 255)
  # b - Integer value (0 to 255)
  #
  # Returns: A [paint] object.
  if objc != 4:
    Tcl.WrongNumArgs(interp, 1, objv, "r g b")
    return Tcl.ERROR

  let 
    r = objv[1].getInt()
    g = objv[2].getInt()
    b = objv[3].getInt()

  var color: Color

  color.r = min(1.0, r / 255)
  color.g = min(1.0, g / 255)
  color.b = min(1.0, b / 255)
  color.a = 1.0

  let 
    ptable = cast[PixTable](clientData)
    paint = toSolidPaint(color)
    paintKey = paint.toHexPtr()

  ptable.add(paintKey, paint)

  Tcl.SetObjResult(interp, Tcl.NewStringObj(
    paintKey.cstring, -1
  ))

  return Tcl.OK

proc pix_paint_hexHTML*(clientData: Tcl.TClientData, interp: Tcl.PInterp, objc: cint, objv: Tcl.PPObj): cint {.cdecl.} =
  # Creates a [paint] object from Hexadecimal color.
  #
  # hex - Hexadecimal color string (e.g., "#xxxxxx").
  #
  # Returns: A [paint] object.
  if objc != 2:
    Tcl.WrongNumArgs(interp, 1, objv, "#xxxxxx")
    return Tcl.ERROR

  let scolor = strip($objv[1])

  if not (isHexHtmlFormat(scolor) and isValidHex(scolor[1..^1])):
    return errorMSG(interp,
      "pix(error): '" & scolor & "' is not a valid hex html color."
    )

  let 
    ptable = cast[PixTable](clientData)
    color = chroma.parseHtmlHex(scolor)
    paint = toSolidPaint(color)
    paintKey = paint.toHexPtr()
  
  ptable.add(paintKey, paint)

  Tcl.SetObjResult(interp, Tcl.NewStringObj(
    paintKey.cstring, -1
  ))

  return Tcl.OK

proc pix_paint_hsl*(clientData: Tcl.TClientData, interp: Tcl.PInterp, objc: cint, objv: Tcl.PPObj): cint {.cdecl.} =
  # Sets a new hsl color object.
  #
  # h - hue        (0-360)
  # s - saturation (0-100)
  # l - lightness  (0-100)
  #
  # Returns: A [paint] object.
  if objc != 4:
    Tcl.WrongNumArgs(interp, 1, objv, "h s l")
    return Tcl.ERROR

  let 
    h = objv[1].getFloat()
    s = objv[2].getFloat()
    l = objv[3].getFloat()

  if h notin (0'f32..360'f32):
    return errorMSG(interp,
      "pix(error): 'hue' value must be between 0 and 360."
    )

  if s notin (0'f32..100'f32):
    return errorMSG(interp,
      "pix(error): 'saturation' value must be between 0 and 100."
    )

  if l notin (0'f32..100'f32):
    return errorMSG(interp,
      "pix(error): 'lightness' value must be between 0 and 100."
    )

  let 
    ptable = cast[PixTable](clientData)
    hslColor = hsl(h, s, l)
    paint = toSolidPaint(hslColor.color)
    paintKey = paint.toHexPtr()

  ptable.add(paintKey, paint)

  Tcl.SetObjResult(interp, Tcl.NewStringObj(
    paintKey.cstring, -1
  ))

  return Tcl.OK

proc pix_paint_nameColor*(clientData: Tcl.TClientData, interp: Tcl.PInterp, objc: cint, objv: Tcl.PPObj): cint {.cdecl.} =
  # Sets a new name color object.
  #
  # name  - HTML name
  #
  # Returns: A [paint] object.
  if objc != 2:
    Tcl.WrongNumArgs(interp, 1, objv, "name")
    return Tcl.ERROR

  let color = try:
    chroma.parseHtmlName(strip($objv[1]))
  except InvalidColor as e:
    return errorMSG(interp, "pix(error): " & e.msg)

  let 
    ptable = cast[PixTable](clientData)
    paint = toSolidPaint(color)
    paintKey = paint.toHexPtr()

  ptable.add(paintKey, paint)

  Tcl.SetObjResult(interp, Tcl.NewStringObj(
    paintKey.cstring, -1
  ))

  return Tcl.OK

proc pix_paint_destroy(clientData: Tcl.TClientData, interp: Tcl.PInterp, objc: cint, objv: Tcl.PPObj): cint {.cdecl.} =
  # Destroy the [paint] or all paints if special word `all` is specified.
  #
  # value - [paint] object or string.
  #
  # Returns: Nothing.
  if objc != 2:
    Tcl.WrongNumArgs(interp, 1, objv, "<paint>|string('all')")
    return Tcl.ERROR

  let ptable = cast[PixTable](clientData)
  let key = $objv[1]

  # Paint
  if key == "all":
    ptable.clear(pixie.Paint)
  else:
    ptable.delKey(key, pixie.Paint)

  return Tcl.OK