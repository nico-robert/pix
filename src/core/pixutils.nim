# Copyright (c) 2024-2026 Nicolas ROBERT.
# Distributed under MIT license. Please see LICENSE for details.

import pixie
from pixie/paths {.all.} import commandsToShapes, pixelScale
import pixie/blends
import ./pixtables
import ./pixparses
import std/[strutils, tables]
import ../bindings/tcl/binding as Tcl
import ../bindings/tk/binding as Tk

proc errorMSG*(interp: Tcl.PInterp, errormsg: string): cint =
  # Sets the interpreter result to the error message.
  #
  # interp   - The Tcl interpreter.
  # errormsg - The error message.
  #
  # Returns: Tcl.ERROR on failure.
  Tcl.SetObjResult(interp, Tcl.NewStringObj(errormsg.cstring, -1))

  return Tcl.ERROR

proc setVar*(interp: Tcl.PInterp, name: string, value: int): cint =
  # Sets a global variable in the interpreter.
  #
  # interp  - The Tcl interpreter.
  # name    - The name of the variable.
  # value   - The value of the variable.
  #
  # Returns: Tcl.OK on success, Tcl.ERROR on failure.

  let obj = Tcl.ObjSetVar2(
    interp,
    Tcl.NewStringObj(name.cstring, -1),
    nil,
    Tcl.NewIntObj(value.cint),
    Tcl.GLOBAL_ONLY
  )

  if obj.isNil: 
    return errorMSG(
      interp, "pix(error): " & Tcl.GetStringResult(interp)
    )

  return Tcl.OK

proc addToListObj*(matrix3: vmath.Mat3): Tcl.PObj =
  # Adds a matrix 3x3 to a Tcl list object.
  #
  # matrix3 - matrix.
  #
  # Returns: A Tcl list as object.
  let listMtxobj = Tcl.NewListObj(9, nil)

  for i in 0..2:
    for j in 0..2:
      discard Tcl.ListObjAppendElement(
        nil,
        listMtxobj,
        Tcl.NewDoubleObj(matrix3[i, j])
      )

  return listMtxobj

proc blendAt*(dst, stamp: pixie.Image, ox, oy: int, blendMode = NormalBlend) {.raises: [].} =
  # Draws an image onto another at a whole-pixel offset, clipped to the
  # destination.
  #
  # dst       - The destination image.
  # stamp     - The image drawn onto dst.
  # ox        - The column of dst where the left edge of stamp goes (may be
  #             negative: the part outside dst is skipped).
  # oy        - The row of dst where the top edge of stamp goes (same).
  # blendMode - How stamp combines with dst (optional:NormalBlend). The
  #             pixels stamp leaves transparent are kept.
  #
  # The normal blend is written here with the checks off: pixie's
  # blendNormal computes the same. Other modes use pixie's blender.
  if blendMode != NormalBlend:
    let blend = blender(blendMode)
    {.push checks: off.}
    for sy in max(0, -oy) ..< min(stamp.height, dst.height - oy):
      for sx in max(0, -ox) ..< min(stamp.width, dst.width - ox):
        let s = stamp.unsafe[sx, sy]
        if s.a == 0: continue
        dst.unsafe[ox + sx, oy + sy] = blend(dst.unsafe[ox + sx, oy + sy], s)
    {.pop.}
    return

  {.push checks: off.}
  for sy in max(0, -oy) ..< min(stamp.height, dst.height - oy):
    for sx in max(0, -ox) ..< min(stamp.width, dst.width - ox):
      let s = stamp.unsafe[sx, sy]
      if s.a == 0: continue
      let
        d = dst.unsafe[ox + sx, oy + sy]
        k = 255'u32 - s.a.uint32
      dst.unsafe[ox + sx, oy + sy] = rgbx(
        s.r + ((d.r.uint32 * k) div 255).uint8,
        s.g + ((d.g.uint32 * k) div 255).uint8,
        s.b + ((d.b.uint32 * k) div 255).uint8,
        s.a + ((d.a.uint32 * k) div 255).uint8)
  {.pop.}

proc flattenPath*(path: pixie.Path, mat: vmath.Mat3): seq[seq[Vec2]] =
  # Converts a path into polylines (one per sub-path), in transformed coordinates.
  const precision = 16'f32

  let scale = max(pixelScale(mat), 1e-3'f32)
  result = path.commandsToShapes(false, scale * precision)

  for shape in result.mitems:
    for point in shape.mitems:
      point = mat * point

proc pix_color_HTMLtoRGBA*(clientData: Tcl.TClientData, interp: Tcl.PInterp, objc: cint, objv: Tcl.PPObj): cint {.cdecl.} =
  # Converts an HTML color string into an RGBA value and returns it as a Tcl list.
  #
  # HTMLcolor - A color string
  #
  # Returns: A Tcl list {r g b a}.
  if objc != 2:
    Tcl.WrongNumArgs(interp, 1, objv, "color")
    return Tcl.ERROR

  let ptable = cast[PixTable](clientData)

  # Parse
  let color = try:
    getColor(objv[1], ptable).rgba
  except InvalidColor as e:
    return errorMSG(interp, "pix(error): " & e.msg)

  let listColorObj = Tcl.NewListObj(4, nil)

  discard Tcl.ListObjAppendElement(nil, listColorObj, Tcl.NewIntObj(color.r.cint))
  discard Tcl.ListObjAppendElement(nil, listColorObj, Tcl.NewIntObj(color.g.cint))
  discard Tcl.ListObjAppendElement(nil, listColorObj, Tcl.NewIntObj(color.b.cint))
  discard Tcl.ListObjAppendElement(nil, listColorObj, Tcl.NewIntObj(color.a.cint))

  Tcl.SetObjResult(interp, listColorObj)

  return Tcl.OK

proc pix_getKeys*(clientData: Tcl.TClientData, interp: Tcl.PInterp, objc: cint, objv: Tcl.PPObj): cint {.cdecl.} =
  # Retrieves all registered object keys from tables.
  #
  # Returns: A Tcl dictionary containing all object keys:
  # #Begintable
  # **ctx**   : A Tcl list of all [ctx] handles.
  # **img**   : A Tcl list of all [img] handles.
  # **font**  : A Tcl list of all [font] handles.
  # **path**  : A Tcl list of all [path] handles.
  # **paint** : A Tcl list of all [paint] handles.
  # #EndTable
  let
    dictObj      = Tcl.NewDictObj()
    ptable       = cast[PixTable](clientData)
    newListctx   = Tcl.NewListObj(Tcl.Size(ptable.ctxTable.len), nil)
    newListimg   = Tcl.NewListObj(Tcl.Size(ptable.imgTable.len), nil)
    newListfont  = Tcl.NewListObj(Tcl.Size(ptable.fontTable.len), nil)
    newListpath  = Tcl.NewListObj(Tcl.Size(ptable.pathTable.len), nil)
    newListpaint = Tcl.NewListObj(Tcl.Size(ptable.paintTable.len), nil)

  for key in ptable.ctxTable.keys:
    discard Tcl.ListObjAppendElement(
      interp, newListctx,
      Tcl.NewStringObj(key.cstring, -1)
    )

  for key in ptable.imgTable.keys:
    discard Tcl.ListObjAppendElement(
      interp, newListimg,
      Tcl.NewStringObj(key.cstring, -1)
    )

  for key in ptable.fontTable.keys:
    discard Tcl.ListObjAppendElement(
      interp, newListfont,
      Tcl.NewStringObj(key.cstring, -1)
    )

  for key in ptable.pathTable.keys:
    discard Tcl.ListObjAppendElement(
      interp, newListpath,
      Tcl.NewStringObj(key.cstring, -1)
    )

  for key in ptable.paintTable.keys:
    discard Tcl.ListObjAppendElement(
      interp, newListpaint,
      Tcl.NewStringObj(key.cstring, -1)
    )

  discard Tcl.DictObjPut(nil, dictObj, Tcl.NewStringObj("ctx", 3),  newListctx)
  discard Tcl.DictObjPut(nil, dictObj, Tcl.NewStringObj("img", 3),  newListimg)
  discard Tcl.DictObjPut(nil, dictObj, Tcl.NewStringObj("font", 4), newListfont)
  discard Tcl.DictObjPut(nil, dictObj, Tcl.NewStringObj("path", 4), newListpath)
  discard Tcl.DictObjPut(nil, dictObj, Tcl.NewStringObj("paint", 5), newListpaint)

  Tcl.SetObjResult(interp, dictObj)

  return Tcl.OK

proc pix_writeFile*(clientData: Tcl.TClientData, interp: Tcl.PInterp, objc: cint, objv: Tcl.PPObj): cint {.cdecl.} =
  # Saves the image of an <img> or <ctx> handle to a file.
  #
  # handle   - [img] or [ctx]
  # filePath - string (\*.png|\*.bmp|\*.qoi|\*.ppm)
  #
  # Returns: Nothing.
  if objc != 3:
    Tcl.WrongNumArgs(interp, 1, objv, "<img>|<ctx> filePath")
    return Tcl.ERROR

  let ptable = cast[PixTable](clientData)
  let arg1 = $objv[1]

  let img =
    if ptable.has(arg1, pixie.Context):
      ptable.get(arg1, pixie.Context).image
    elif ptable.has(arg1, pixie.Image):
      ptable.get(arg1, pixie.Image)
    else:
      return errorMSG(interp,
        "pix(error): unknown <image> or <ctx> key object found '" & arg1 & "'"
      )

  try:
    img.writeFile($objv[2])
  except CatchableError as e:
    return pixUtils.errorMSG(interp, "pix(error): " & e.msg)

  return Tcl.OK

proc pix_fromTkPhoto*(clientData: Tcl.TClientData, interp: Tcl.PInterp, objc: cint, objv: Tcl.PPObj): cint {.cdecl.} =
  # Creates a new image object from Tk photo.
  #
  # photo  - A Tk photo.
  #
  # Returns: A *new* handle [img] object.
  if objc != 2:
    Tcl.WrongNumArgs(interp, 1, objv, "photo")
    return Tcl.ERROR

  let handle = Tk.FindPhoto(interp, Tcl.GetString(objv[1]))

  if handle == nil:
    return pixUtils.errorMSG(interp, 
      "pix(error): photo not found"
    )

  var blk: Tk.PhotoImageBlock

  discard Tk.PhotoGetImage(handle, blk)

  if blk.pixelSize != 4:
    return errorMSG(
      interp, "pix(error): Unsupported pixelsize in photo image."
    )

  let img =
    try:
      newImage(blk.width.int, blk.height.int)
    except PixieError as e:
      return errorMSG(interp, "pix(error): " & e.msg)

  let
    src = blk.pixelPtr
    ro = blk.offset[0].int
    go = blk.offset[1].int
    bo = blk.offset[2].int
    ao = blk.offset[3].int

  var dst = 0
  for y in 0 ..< blk.height.int:
    var p = y * blk.pitch.int
    for x in 0 ..< blk.width.int:
      img.data[dst] = rgba(
        src[p + ro], src[p + go], src[p + bo], src[p + ao]
      ).rgbx()
      inc dst
      p += blk.pixelSize.int

  let 
    ptable = cast[PixTable](clientData)
    imgKey = img.toHexPtr()

  ptable.add(imgKey, img)

  Tcl.SetObjResult(interp, Tcl.NewStringObj(imgKey.cstring, -1))

  return Tcl.OK

proc pix_toB64*(clientData: Tcl.TClientData, interp: Tcl.PInterp, objc: cint, objv: Tcl.PPObj): cint {.cdecl.} =
  # Converts an [img] or [ctx] object into a base64-encoded string.
  #
  # object - [img] or [ctx] object handle.
  #
  # Note: On the Nim side, the `base64` module is considered unstable.
  # It is recommended to use the [toBinary] command combined with Tcl's
  # native `binary encode base64` command instead.
  #
  # Returns: A base64-encoded string.
  if objc != 2:
    Tcl.WrongNumArgs(interp, 1, objv, "<ctx>|<img>")
    return Tcl.ERROR

  let ptable = cast[PixTable](clientData)
  let arg1 = $objv[1]

  let img =
    if ptable.has(arg1, pixie.Context):
      ptable.get(arg1, pixie.Context).image
    elif ptable.has(arg1, pixie.Image):
      ptable.get(arg1, pixie.Image)
    else:
      return errorMSG(interp,
        "pix(error): unknown <image> or <ctx> key object found '" & arg1 & "'"
      )

  let b64 = try:
    img.encodeBase64()
  except CatchableError as e:
    return errorMSG(interp, "pix(error): " & e.msg)

  Tcl.SetObjResult(interp, Tcl.NewStringObj(b64.cstring, -1))

  return Tcl.OK

proc pix_fromB64*(clientData: Tcl.TClientData, interp: Tcl.PInterp, objc: cint, objv: Tcl.PPObj): cint {.cdecl.} =
  # Converts a base64-encoded string or data URL into an [img] object.
  #
  # string - Base64-encoded image data or a data URL.
  #
  # Returns: An [img] object.
  if objc != 2:
    Tcl.WrongNumArgs(interp, 1, objv, "string")
    return Tcl.ERROR

  let ptable = cast[PixTable](clientData)

  let img = try:
    decodeBase64($objv[1])
  except CatchableError as e:
    return errorMSG(interp, "pix(error): " & e.msg)

  let imgKey = img.toHexPtr()
  ptable.add(imgKey, img)

  Tcl.SetObjResult(interp, Tcl.NewStringObj(imgKey.cstring, -1))

  return Tcl.OK

proc pix_toBinary*(clientData: Tcl.TClientData, interp: Tcl.PInterp, objc: cint, objv: Tcl.PPObj): cint {.cdecl.} =
  # Converts an [img] or [ctx] object into raw binary image data.
  #
  # object - [img] or [ctx] object handle.
  # format - Image format string (png, qoi, bmp, ppm) (optional:png).
  #
  # Returns: A byte array string in binary format.
  if objc notin [2, 3]:
    Tcl.WrongNumArgs(interp, 1, objv, "<ctx>|<img> ?format?")
    return Tcl.ERROR

  let ptable = cast[PixTable](clientData)
  let arg1 = $objv[1]

  let img =
    if ptable.has(arg1, pixie.Context):
      ptable.get(arg1, pixie.Context).image
    elif ptable.has(arg1, pixie.Image):
      ptable.get(arg1, pixie.Image)
    else:
      return errorMSG(interp,
        "pix(error): unknown <image> or <ctx> key object found '" & arg1 & "'"
      )

  var fileFormat: FileFormat = PngFormat

  if objc == 3:
    let format = $objv[2]
    fileFormat = case format.toLowerAscii():
      of "png":  PngFormat
      of "bmp":  BmpFormat
      of "qoi":  QoiFormat
      of "ppm":  PpmFormat
      of "webp": WebpFormat
      else:
        return errorMSG(interp,
          "pix(error): format not supported '" & format & "'."
        )

  let data = try:
    encodeImage(img, fileFormat)
  except PixieError as e:
    return errorMSG(interp, "pix(error): " & e.msg)

  Tcl.SetObjResult(interp, Tcl.NewByteArrayObj(data.cstring, Tcl.Size(data.len)))

  return Tcl.OK

proc pix_deg2Rad*(clientData: Tcl.TClientData, interp: Tcl.PInterp, objc: cint, objv: Tcl.PPObj): cint {.cdecl.} =
  # Converts degrees to radians.
  #
  # angle - A double value (in degrees).
  #
  # Returns: A double value (in radians).
  if objc != 2:
    Tcl.WrongNumArgs(interp, 1, objv, "angle")
    return Tcl.ERROR

  let angle = objv[1].getFloat()

  Tcl.SetObjResult(interp, Tcl.NewDoubleObj(angle.toRadians))

  return Tcl.OK

proc pix_color_darken*(clientData: Tcl.TClientData, interp: Tcl.PInterp, objc: cint, objv: Tcl.PPObj): cint {.cdecl.} =
  # Darkens the color by amount 0-1.
  #
  # color   - A [color] string.
  # amount  - Double value (0-1)
  #
  # Returns: A string representation of the [color].
  if objc != 3:
    Tcl.WrongNumArgs(interp, 1, objv, "<color> amount")
    return Tcl.ERROR

  let ptable = cast[PixTable](clientData)

  let colorObj = try:
    getColor(objv[1], ptable)
  except InvalidColor as e:
    return errorMSG(interp, "pix(error): " & e.msg)

  let amount = objv[2].getFloat()

  if amount notin (0'f32..1'f32):
    return errorMSG(interp,
      "pix(error): 'amount' value must be between 0 and 1."
    )

  let 
    color = darken(colorObj, amount)
    paint = toSolidPaint(color)
    paintKey = paint.toHexPtr()

  ptable.add(paintKey, paint)

  Tcl.SetObjResult(interp, Tcl.NewStringObj(
    cstring(color.toHexAlpha()), -1
  ))

  return Tcl.OK

proc pix_color_lighten*(clientData: Tcl.TClientData, interp: Tcl.PInterp, objc: cint, objv: Tcl.PPObj): cint {.cdecl.} =
  # Lightens the color by amount 0-1.
  #
  # color   - A [color] string.
  # amount  - Double value (0-1)
  #
  # Returns: A string representation of the [color].
  if objc != 3:
    Tcl.WrongNumArgs(interp, 1, objv, "<color> amount")
    return Tcl.ERROR

  let ptable = cast[PixTable](clientData)

  let colorObj = try:
    getColor(objv[1], ptable)
  except InvalidColor as e:
    return errorMSG(interp, "pix(error): " & e.msg)

  let amount = objv[2].getFloat()

  if amount notin (0'f32..1'f32):
    return errorMSG(interp,
      "pix(error): 'amount' value must be between 0 and 1."
    )

  let 
    color = lighten(colorObj, amount)
    paint = toSolidPaint(color)
    paintKey = paint.toHexPtr()

  ptable.add(paintKey, paint)

  Tcl.SetObjResult(interp, Tcl.NewStringObj(
    cstring(color.toHexAlpha()), -1
  ))

  return Tcl.OK

proc pix_color_desaturate*(clientData: Tcl.TClientData, interp: Tcl.PInterp, objc: cint, objv: Tcl.PPObj): cint {.cdecl.} =
  # Desaturate (makes grayer) the color by amount 0-1.
  #
  # color   - A [color] string.
  # amount  - Double value (0-1)
  #
  # Returns: A string representation of the [color].
  if objc != 3:
    Tcl.WrongNumArgs(interp, 1, objv, "<color> amount")
    return Tcl.ERROR

  let ptable = cast[PixTable](clientData)

  let colorObj = try:
    getColor(objv[1], ptable)
  except InvalidColor as e:
    return errorMSG(interp, "pix(error): " & e.msg)

  let amount = objv[2].getFloat()

  if amount notin (0'f32..1'f32):
    return errorMSG(interp,
      "pix(error): 'amount' value must be between 0 and 1."
    )

  let 
    color = desaturate(colorObj, amount)
    paint = toSolidPaint(color)
    paintKey = paint.toHexPtr()

  ptable.add(paintKey, paint)

  Tcl.SetObjResult(interp, Tcl.NewStringObj(
    cstring(color.toHexAlpha()), -1
  ))

  return Tcl.OK

proc pix_color_saturate*(clientData: Tcl.TClientData, interp: Tcl.PInterp, objc: cint, objv: Tcl.PPObj): cint {.cdecl.} =
  # Saturates (makes brighter) the color by amount 0-1.
  #
  # color   - A [color] string.
  # amount  - Double value (0-1)
  #
  # Returns: A string representation of the [color].
  if objc != 3:
    Tcl.WrongNumArgs(interp, 1, objv, "<color> amount")
    return Tcl.ERROR

  let ptable = cast[PixTable](clientData)

  let colorObj = try:
    getColor(objv[1], ptable)
  except InvalidColor as e:
    return errorMSG(interp, "pix(error): " & e.msg)

  let amount = objv[2].getFloat()

  if amount notin (0'f32..1'f32):
    return errorMSG(interp,
      "pix(error): 'amount' value must be between 0 and 1."
    )

  let 
    color = saturate(colorObj, amount)
    paint = toSolidPaint(color)
    paintKey = paint.toHexPtr()

  ptable.add(paintKey, paint)

  Tcl.SetObjResult(interp, Tcl.NewStringObj(
    cstring(color.toHexAlpha()), -1
  ))

  return Tcl.OK

proc pix_color_spin*(clientData: Tcl.TClientData, interp: Tcl.PInterp, objc: cint, objv: Tcl.PPObj): cint {.cdecl.} =
  # Rotates the hue of the color by degrees (0-360).
  #
  # color   - A [color] string.
  # degrees - Double value (0-360)
  #
  # Returns: Returns: A string representation of the [color].
  if objc != 3:
    Tcl.WrongNumArgs(interp, 1, objv, "<color> degrees")
    return Tcl.ERROR

  let ptable = cast[PixTable](clientData)

  let colorObj = try:
    getColor(objv[1], ptable)
  except InvalidColor as e:
    return errorMSG(interp, "pix(error): " & e.msg)

  let degrees = objv[2].getFloat()

  if degrees notin (0'f32..360'f32):
    return errorMSG(interp,
      "pix(error): 'degrees' value must be between 0 and 360."
    )

  let 
    color = spin(colorObj, degrees)
    paint = toSolidPaint(color)
    paintKey = paint.toHexPtr()

  ptable.add(paintKey, paint)

  Tcl.SetObjResult(interp, Tcl.NewStringObj(
    cstring(color.toHexAlpha()), -1
  ))

  return Tcl.OK

proc pix_color_distance*(clientData: Tcl.TClientData, interp: Tcl.PInterp, objc: cint, objv: Tcl.PPObj): cint {.cdecl.} =
  # A distance function based on CIEDE2000 color difference formula.
  #
  # color1   - A [color] string.
  # color2   - A [color] string.
  #
  # Returns: A distance.
  if objc != 3:
    Tcl.WrongNumArgs(interp, 1, objv, "<color1> <color2>")
    return Tcl.ERROR

  let ptable = cast[PixTable](clientData)

  let color1 = try:
    getColor(objv[1], ptable)
  except InvalidColor as e:
    return errorMSG(interp, "pix(error): " & e.msg)

  let color2 = try:
    getColor(objv[2], ptable)
  except InvalidColor as e:
    return errorMSG(interp, "pix(error): " & e.msg)

  let dist = distance(color1, color2)

  Tcl.SetObjResult(interp, Tcl.NewDoubleObj(dist))

  return Tcl.OK

proc pix_color_almostEqual*(clientData: Tcl.TClientData, interp: Tcl.PInterp, objc: cint, objv: Tcl.PPObj): cint {.cdecl.} =
  # Almost equal colors.
  #
  # color1   - A [color] string.
  # color2   - A [color] string.
  # epsilon  - Double value (optional:0.01)
  #
  # Returns: True if colors are close.
  if objc notin [3, 4]:
    Tcl.WrongNumArgs(interp, 1, objv, "<color1> <color2> ?epsilon?")
    return Tcl.ERROR

  let ptable = cast[PixTable](clientData)

  let color1 = try:
    getColor(objv[1], ptable)
  except InvalidColor as e:
    return errorMSG(interp, "pix(error): " & e.msg)

  let color2 = try:
    getColor(objv[2], ptable)
  except InvalidColor as e:
    return errorMSG(interp, "pix(error): " & e.msg)

  let equal =
    if objc == 4:
      let epsilon = objv[3].getFloat()
      almostEqual(color1, color2, epsilon)
    else:
      almostEqual(color1, color2)

  Tcl.SetObjResult(interp, Tcl.NewIntObj(equal.cint))

  return Tcl.OK

proc pix_color_mix*(clientData: Tcl.TClientData, interp: Tcl.PInterp, objc: cint, objv: Tcl.PPObj): cint {.cdecl.} =
  # Mixes two colours using simple averaging or
  # simple lerp if the 'lerp' argument is specified.
  #
  # color1   - A [color] string.
  # color2   - A [color] string.
  # lerp     - Double value (optional)
  #
  # Returns: A string representation of the [color].
  if objc notin [3, 4]:
    Tcl.WrongNumArgs(interp, 1, objv, "<color1> <color2> ?lerp?")
    return Tcl.ERROR

  let ptable = cast[PixTable](clientData)

  let color1 = try:
    getColor(objv[1], ptable)
  except InvalidColor as e:
    return errorMSG(interp, "pix(error): " & e.msg)

  let color2 = try:
    getColor(objv[2], ptable)
  except InvalidColor as e:
    return errorMSG(interp, "pix(error): " & e.msg)

  let color =
    if objc == 4:
      let lerp = objv[3].getFloat()
      mix(color1, color2, lerp)
    else:
      mix(color1, color2)

  let
    paint = toSolidPaint(color)
    paintKey = paint.toHexPtr()

  ptable.add(paintKey, paint)

  Tcl.SetObjResult(interp, Tcl.NewStringObj(
    cstring(color.toHexAlpha()), -1
  ))

  return Tcl.OK