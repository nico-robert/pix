# Copyright (c) 2024-2026 Nicolas ROBERT.
# Distributed under MIT license. Please see LICENSE for details.

proc pix_path(clientData: Tcl.TClientData, interp: Tcl.PInterp, objc: cint, objv: Tcl.PPObj): cint {.cdecl.} =
  # Creates and returns a new path object.
  #
  # Returns: A *new* handle [path] object.
  let ptable = cast[PixTable](clientData)
  let path = newPath()

  let pathKey = path.toHexPtr()
  ptable.add(pathKey, path)

  Tcl.SetObjResult(interp, Tcl.NewStringObj(pathKey.cstring, -1))

  return Tcl.OK

proc pix_path_addPath(clientData: Tcl.TClientData, interp: Tcl.PInterp, objc: cint, objv: Tcl.PPObj): cint {.cdecl.} =
  # Appends the geometry of another path to the current path.
  # 
  # path1 - destination [path] object handle
  # path2 - source [path] object handle
  #
  # Returns: Nothing.
  if objc != 3:
    Tcl.WrongNumArgs(interp, 1, objv, "<path1> <path2>")
    return Tcl.ERROR

  # Path
  let ptable = cast[PixTable](clientData)
  let path = ptable.load(interp, objv[1], pixie.Path)
  if path.isNil: return Tcl.ERROR

  # Path2
  let path2 = ptable.load(interp, objv[2], pixie.Path)
  if path2.isNil: return Tcl.ERROR

  path.addPath(path2)

  return Tcl.OK

proc pix_path_addCopies(clientData: Tcl.TClientData, interp: Tcl.PInterp, objc: cint, objv: Tcl.PPObj): cint {.cdecl.} =
  # Appends one copy of another path per position to the current path.
  # Each copy of path2 is translated by its {x y}
  # (e.g. a marker drawn around {0 0}).
  #
  # path1       - destination [path] object handle
  # path2       - source [path] object handle
  # coordinates - A list of {x y} pairs {{x1 y1} {x2 y2} ...}
  #
  # Returns: Nothing.
  if objc != 4:
    Tcl.WrongNumArgs(interp, 1, objv, "<path1> <path2> coordinates")
    return Tcl.ERROR

  # Path
  let ptable = cast[PixTable](clientData)
  let path = ptable.load(interp, objv[1], pixie.Path)
  if path.isNil: return Tcl.ERROR

  # Path2
  let path2 = ptable.load(interp, objv[2], pixie.Path)
  if path2.isNil: return Tcl.ERROR

  # Coordinates
  var
    count: Tcl.Size
    coords: Tcl.PPObj
    x, y: float32

  if Tcl.ListObjGetElements(interp, objv[3], count, coords) != Tcl.OK:
    return Tcl.ERROR

  if count == 0:
    return Tcl.OK

  for i in 0 ..< count:
    if getListFloat(interp, coords[i], x, y, 
      "wrong # args: each point should be {x y}") != Tcl.OK:
      return Tcl.ERROR
    let copy = path2.copy()
    copy.transform(translate(vec2(x, y)))
    path.addPath(copy)

  return Tcl.OK

proc pix_path_angleToMiterLimit(clientData: Tcl.TClientData, interp: Tcl.PInterp, objc: cint, objv: Tcl.PPObj): cint {.cdecl.} =
  # Converts miter-limit-angle to miter-limit-ratio.
  # 
  # angle - Double value (radians), or a number 
  #         followed by a unit: `deg` or `rad`
  #
  # Returns: A Tcl double value.
  if objc != 2:
    Tcl.WrongNumArgs(interp, 1, objv, "angle")
    return Tcl.ERROR

  Tcl.SetObjResult(interp, Tcl.NewDoubleObj(
    angleToMiterLimit(objv[1].getAngle()))
  )

  return Tcl.OK

proc pix_path_miterLimitToAngle(clientData: Tcl.TClientData, interp: Tcl.PInterp, objc: cint, objv: Tcl.PPObj): cint {.cdecl.} =
  # Converts miter-limit-ratio to miter-limit-angle.
  #
  # limit - Double value (>= 1)
  #
  # Returns: A Tcl double value in radians.
  if objc != 2:
    Tcl.WrongNumArgs(interp, 1, objv, "limit")
    return Tcl.ERROR

  let limit = objv[1].getFloat()

  if limit < 1'f32:
    return pixUtils.errorMSG(interp,
      "pix(error): invalid miter limit '" & $limit & "' (expected a value >= 1)")

  Tcl.SetObjResult(interp, Tcl.NewDoubleObj(miterLimitToAngle(limit)))

  return Tcl.OK

proc pix_path_arc(clientData: Tcl.TClientData, interp: Tcl.PInterp, objc: cint, objv: Tcl.PPObj): cint {.cdecl.} =
  # Adds a circular arc to the current sub-path.
  # 
  # path         - [path]
  # coordinates  - A list {x y}
  # radius       - Double value
  # angle0       - Double value (radians), or a number 
  #                followed by a unit: `deg` or `rad`
  # angle1       - Double value (radians), or a number 
  #                followed by a unit: `deg` or `rad`
  # ccw          - Boolean value (optional:false)
  #
  # Returns: Nothing.
  if objc notin [6, 7]:
    Tcl.WrongNumArgs(interp, 1, objv,
      "<path> coordinates radius angle0 angle1 ?ccw?"
    )
    return Tcl.ERROR

  var
    x, y: float32
    ccw: bool = false

  # Path
  let ptable = cast[PixTable](clientData)
  let path = ptable.load(interp, objv[1], pixie.Path)
  if path.isNil: return Tcl.ERROR

  # Coordinates
  if getListFloat(interp, objv[2], x, y, 
    "wrong # args: 'coordinates' should be {x y}") != Tcl.OK:
    return Tcl.ERROR

  let 
    r  = objv[3].getFloat()
    a0 = objv[4].getAngle()
    a1 = objv[5].getAngle()

  # CCW
  if objc == 7:
    ccw = objv[6].getBool()

  try:
    path.arc(x, y, r, a0, a1, ccw)
  except PixieError as e:
    return pixUtils.errorMSG(interp, "pix(error): " & e.msg)

  return Tcl.OK

proc pix_path_arcTo(clientData: Tcl.TClientData, interp: Tcl.PInterp, objc: cint, objv: Tcl.PPObj): cint {.cdecl.} =
  # Adds a circular arc using the given control points and radius.
  # 
  # path          - [path]
  # coordinates1  - A list {x1 y1}
  # coordinates2  - A list {x2 y2}
  # radius        - Double value
  #
  # Returns: Nothing.
  if objc != 5:
    Tcl.WrongNumArgs(interp, 1, objv,
      "<path> coordinates1 coordinates2 radius"
    )
    return Tcl.ERROR

  # Path
  let ptable = cast[PixTable](clientData)
  let path = ptable.load(interp, objv[1], pixie.Path)
  if path.isNil: return Tcl.ERROR

  # Coordinates1
  var x1, y1, x2, y2: float32

  if getListFloat(interp, objv[2], x1, y1, 
    "wrong # args: 'coordinates1' should be {x1 y1}") != Tcl.OK:
    return Tcl.ERROR

  # Coordinates2
  if getListFloat(interp, objv[3], x2, y2, 
    "wrong # args: 'coordinates2' should be {x2 y2}") != Tcl.OK:
    return Tcl.ERROR

  try:
    path.arcTo(x1, y1, x2, y2, objv[4].getFloat())
  except PixieError as e:
    return pixUtils.errorMSG(interp, "pix(error): " & e.msg)

  return Tcl.OK

proc pix_path_bezierCurveTo(clientData: Tcl.TClientData, interp: Tcl.PInterp, objc: cint, objv: Tcl.PPObj): cint {.cdecl.} =
  # Adds a cubic Bézier curve to the current sub-path.
  # 
  # path          - [path]
  # coordinates1  - A list {x1 y1}
  # coordinates2  - A list {x2 y2}
  # coordinates3  - A list {x3 y3}
  #
  # It requires three points:<br>
  # the first two are control points and the third one is the end point.
  # The starting point is the latest point in the current path, 
  # which can be changed using `pix::path::moveTo` before creating the Bézier curve.
  #
  # Returns: Nothing.
  if objc != 5:
    Tcl.WrongNumArgs(interp, 1, objv,
      "<path> coordinates1 coordinates2 coordinates3"
    )
    return Tcl.ERROR

  # Path
  let ptable = cast[PixTable](clientData)
  let path = ptable.load(interp, objv[1], pixie.Path)
  if path.isNil: return Tcl.ERROR

  # Coordinates1
  var x1, y1, x2, y2, x3, y3: float32

  if getListFloat(interp, objv[2], x1, y1, 
    "wrong # args: 'coordinates1' should be {x1 y1}") != Tcl.OK:
    return Tcl.ERROR

  # Coordinates2
  if getListFloat(interp, objv[3], x2, y2, 
    "wrong # args: 'coordinates2' should be {x2 y2}") != Tcl.OK:
    return Tcl.ERROR

  # Coordinates3
  if getListFloat(interp, objv[4], x3, y3, 
    "wrong # args: 'coordinates3' should be {x3 y3}") != Tcl.OK:
    return Tcl.ERROR

  path.bezierCurveTo(x1, y1, x2, y2, x3, y3)

  return Tcl.OK

proc pix_path_moveTo(clientData: Tcl.TClientData, interp: Tcl.PInterp, objc: cint, objv: Tcl.PPObj): cint {.cdecl.} =
  # Begins a new sub-path at the point {x y}.
  # 
  # path         - [path]
  # coordinates  - A list {x y}
  #
  # Returns: Nothing.
  if objc != 3:
    Tcl.WrongNumArgs(interp, 1, objv, "<path> coordinates")
    return Tcl.ERROR

  # Path
  let ptable = cast[PixTable](clientData)
  let path = ptable.load(interp, objv[1], pixie.Path)
  if path.isNil: return Tcl.ERROR

  # Coordinates
  var x, y: float32

  if getListFloat(interp, objv[2], x, y, 
    "wrong # args: 'coordinates' should be {x y}") != Tcl.OK:
    return Tcl.ERROR

  path.moveTo(x, y)

  return Tcl.OK

proc pix_path_lineTo(clientData: Tcl.TClientData, interp: Tcl.PInterp, objc: cint, objv: Tcl.PPObj): cint {.cdecl.} =
  # Adds a straight line to the current sub-path by connecting
  # the sub-path's last point to the specified {x y} coordinates.
  # 
  # path         - [path]
  # coordinates  - A list {x y}
  #
  # Returns: Nothing.
  if objc != 3:
    Tcl.WrongNumArgs(interp, 1, objv, "<path> coordinates")
    return Tcl.ERROR

  # Path
  let ptable = cast[PixTable](clientData)
  let path = ptable.load(interp, objv[1], pixie.Path)
  if path.isNil: return Tcl.ERROR

  # Coordinates
  var x, y: float32

  if getListFloat(interp, objv[2], x, y, 
    "wrong # args: 'coordinates' should be {x y}") != Tcl.OK:
    return Tcl.ERROR

  path.lineTo(x, y)

  return Tcl.OK

proc pix_path_closePath(clientData: Tcl.TClientData, interp: Tcl.PInterp, objc: cint, objv: Tcl.PPObj): cint {.cdecl.} =
  # Attempts to add a straight line from the current point to the start
  # of the current sub-path.
  # 
  # path - [path]
  #
  # If the shape has already been closed or
  # has only one point, this function does nothing.
  #
  # Returns: Nothing.
  if objc != 2:
    Tcl.WrongNumArgs(interp, 1, objv, "<path>")
    return Tcl.ERROR

  # Path
  let ptable = cast[PixTable](clientData)
  let path = ptable.load(interp, objv[1], pixie.Path)
  if path.isNil: return Tcl.ERROR

  path.closePath()

  return Tcl.OK
    
proc pix_path_polygon(clientData: Tcl.TClientData, interp: Tcl.PInterp, objc: cint, objv: Tcl.PPObj): cint {.cdecl.} =
  # Adds an n-sided regular polygon at {x y} with the parameter size.
  # 
  # path         - [path]
  # coordinates  - A list {x y}
  # size         - Double value
  # sides        - Integer value
  #
  # Returns: Nothing.
  if objc != 5:
    Tcl.WrongNumArgs(interp, 1, objv, "<path> coordinates size sides")
    return Tcl.ERROR

  # Path
  let ptable = cast[PixTable](clientData)
  let path = ptable.load(interp, objv[1], pixie.Path)
  if path.isNil: return Tcl.ERROR

  var x, y: float32

  # Coordinates polygon
  if getListFloat(interp, objv[2], x, y, 
    "wrong # args: 'coordinates' should be {x y}") != Tcl.OK:
    return Tcl.ERROR

  # Size + Sides
  let 
    size  = objv[3].getFloat()
    sides = objv[4].getInt()

  try:
    path.polygon(x, y, size, sides)
  except PixieError as e:
    return pixUtils.errorMSG(interp, "pix(error): " & e.msg)

  return Tcl.OK

proc pix_path_rect(clientData: Tcl.TClientData, interp: Tcl.PInterp, objc: cint, objv: Tcl.PPObj): cint {.cdecl.} =
  # Adds a rectangle. Clockwise parameter can be used to subtract
  # a rect from a path when using even-odd winding rule.
  # 
  # path          - [path]
  # coordinates   - A list {x y}
  # size          - A list {width height}
  # ccw           - Boolean value (optional:true)
  #
  # Returns: Nothing.
  if objc notin [4, 5]:
    Tcl.WrongNumArgs(interp, 1, objv,
      "<path> coordinates size ?ccw?"
    )
    return Tcl.ERROR

  # Path
  let ptable = cast[PixTable](clientData)
  let path = ptable.load(interp, objv[1], pixie.Path)
  if path.isNil: return Tcl.ERROR

  var
    x, y, width, height: float32
    ccw: bool = true

  # Coordinates
  if getListFloat(interp, objv[2], x, y, 
    "wrong # args: 'coordinates' should be {x y}") != Tcl.OK:
    return Tcl.ERROR

  # Size
  if getListFloat(interp, objv[3], width, height, 
    "wrong # args: 'size' should be {width height}") != Tcl.OK:
    return Tcl.ERROR

  if objc == 5:
    ccw = objv[4].getBool()

  path.rect(x, y, width, height, ccw)

  return Tcl.OK

proc pix_path_circle(clientData: Tcl.TClientData, interp: Tcl.PInterp, objc: cint, objv: Tcl.PPObj): cint {.cdecl.} =
  # Adds a circle.
  # 
  # path          - [path]
  # coordinates   - A list {cx cy}
  # radius        - Double value
  #
  # Returns: Nothing.
  if objc != 4:
    Tcl.WrongNumArgs(interp, 1, objv, "<path> coordinates radius")
    return Tcl.ERROR

  # Path
  let ptable = cast[PixTable](clientData)
  let path = ptable.load(interp, objv[1], pixie.Path)
  if path.isNil: return Tcl.ERROR

  # Coordinates
  var cx, cy: float32

  if getListFloat(interp, objv[2], cx, cy, 
    "wrong # args: 'coordinates' should be {cx cy}") != Tcl.OK:
    return Tcl.ERROR

  path.circle(cx, cy, objv[3].getFloat())

  return Tcl.OK

proc pix_path_fillOverlaps(clientData: Tcl.TClientData, interp: Tcl.PInterp, objc: cint, objv: Tcl.PPObj): cint {.cdecl.} =
  # Checks whether a given point is inside the filled region of the path.
  #
  # path        - [path] object handle
  # coordinates - A Tcl list {x y} (the point to test)
  # windingRule - Optional enum value (WindingRule, defaults to `NonZero`)
  # transform   - An optional 3x3 transformation matrix (optional:identityMatrix)
  #
  # Returns: True if the point overlaps the filled area, false otherwise.
  if objc notin (3..5):
    Tcl.WrongNumArgs(interp, 1, objv, "<path> coordinates ?windingRule? ?transform?")
    return Tcl.ERROR

  # Path
  let ptable = cast[PixTable](clientData)
  let path = ptable.load(interp, objv[1], pixie.Path)
  if path.isNil: return Tcl.ERROR

  # Coordinates
  var x, y: float32

  if getListFloat(interp, objv[2], x, y,
    "wrong # args: 'coordinates' should be {x y}") != Tcl.OK:
    return Tcl.ERROR

  var windingRule = NonZero
  var matrix3 = mat3()

  case objc:
    of 4:
      # Detect if objv[3] is a WindingRule or a transform
      try: 
        windingRule = getEnum[WindingRule](objv[3])
      except ValueError:
        matrix3 = objv[3].getMtx()
    of 5:
      windingRule = try: 
        getEnum[WindingRule](objv[3])
      except ValueError as e:
        return pixUtils.errorMSG(interp, "pix(error): " & e.msg)
      matrix3 = objv[4].getMtx()
    else: 
      discard

  let value = try: 
    path.fillOverlaps(vec2(x, y), matrix3, windingRule)
  except PixieError as e:
    return pixUtils.errorMSG(interp, "pix(error): " & e.msg)

  Tcl.SetObjResult(interp, Tcl.NewIntObj(value.cint))

  return Tcl.OK

proc pix_path_transform(clientData: Tcl.TClientData, interp: Tcl.PInterp, objc: cint, objv: Tcl.PPObj): cint {.cdecl.} =
  # Applies an affine transformation matrix to the path.
  #
  # path      - [path] object handle
  # matrix3x3 - A 3x3 transformation matrix (list of 9 numbers)
  #
  # Returns: Nothing.
  if objc != 3:
    Tcl.WrongNumArgs(interp, 1, objv, "<path> matrix")
    return Tcl.ERROR

  # Path
  let ptable = cast[PixTable](clientData)
  let path = ptable.load(interp, objv[1], pixie.Path)
  if path.isNil: return Tcl.ERROR

  path.transform(objv[2].getMtx())

  return Tcl.OK
  
proc pix_path_computeBounds(clientData: Tcl.TClientData, interp: Tcl.PInterp, objc: cint, objv: Tcl.PPObj): cint {.cdecl.} =
  # Computes the bounding box enclosing the path.
  #
  # path      - [path] object handle
  # transform - An optional 3x3 transformation matrix (optional:identityMatrix)
  #
  # Returns: A Tcl dictionary with keys {x y w h} representing the bounding box.
  if objc notin [2 ,3]:
    Tcl.WrongNumArgs(interp, 1, objv, "<path> ?matrix?")
    return Tcl.ERROR

  # Path
  let ptable = cast[PixTable](clientData)
  let path = ptable.load(interp, objv[1], pixie.Path)
  if path.isNil: return Tcl.ERROR

  let rect = try:
    if objc == 3:
      path.computeBounds(objv[2].getMtx())
    else:
      path.computeBounds()
  except PixieError as e:
    return pixUtils.errorMSG(interp, "pix(error): " & e.msg)

  Tcl.SetObjResult(interp, rect.toDictObj())

  return Tcl.OK

proc pix_path_copy(clientData: Tcl.TClientData, interp: Tcl.PInterp, objc: cint, objv: Tcl.PPObj): cint {.cdecl.} =
  # Copy path.
  #
  # path - [path]
  #
  # Returns: A *new* handle [path] object.
  if objc != 2:
    Tcl.WrongNumArgs(interp, 1, objv, "<path>")
    return Tcl.ERROR

  # Path
  let ptable = cast[PixTable](clientData)
  let path = ptable.load(interp, objv[1], pixie.Path)
  if path.isNil: return Tcl.ERROR

  let pathcopy = path.copy()

  let pathKey = pathcopy.toHexPtr()
  ptable.add(pathKey, pathcopy)

  Tcl.SetObjResult(interp, Tcl.NewStringObj(pathKey.cstring, -1))

  return Tcl.OK

proc pix_path_ellipse(clientData: Tcl.TClientData, interp: Tcl.PInterp, objc: cint, objv: Tcl.PPObj): cint {.cdecl.} =
  # Adds a ellipse.
  # 
  # path         - [path]
  # coordinates  - A list {x y}
  # rx           - Double value
  # ry           - Double value
  #
  # Returns: Nothing.
  if objc != 5:
    Tcl.WrongNumArgs(interp, 1, objv, "<path> coordinates rx ry")
    return Tcl.ERROR

  # Path
  let ptable = cast[PixTable](clientData)
  let path = ptable.load(interp, objv[1], pixie.Path)
  if path.isNil: return Tcl.ERROR

  # Coordinates
  var x, y: float32

  if getListFloat(interp, objv[2], x, y, 
    "wrong # args: 'coordinates' should be {x y}") != Tcl.OK:
    return Tcl.ERROR

  # Radius
  let
    rx = objv[3].getFloat()
    ry = objv[4].getFloat()

  path.ellipse(x, y, rx, ry)

  return Tcl.OK

proc pix_path_ellipticalArcTo(clientData: Tcl.TClientData, interp: Tcl.PInterp, objc: cint, objv: Tcl.PPObj): cint {.cdecl.} =
  # Adds an elliptical arc to the current sub-path, 
  # using the given radius ratios, sweep flags, and end position. 
  # 
  # path           - [path]
  # coordinates    - A list {rx ry}
  # xAxisRotation  - Double value
  # largeArcFlag   - Boolean value
  # sweepFlag      - Boolean value
  # coordinates    - A list {x y} 
  #
  # Returns: Nothing.
  if objc != 7:
    Tcl.WrongNumArgs(interp, 1, objv,
      "<path> coordinates xAxisRotation largeArcFlag sweepFlag {x y}"
    )
    return Tcl.ERROR

  # Path
  let ptable = cast[PixTable](clientData)
  let path = ptable.load(interp, objv[1], pixie.Path)
  if path.isNil: return Tcl.ERROR

  var x, y, rx, ry: float32

  # Coordinates radius
  if getListFloat(interp, objv[2], rx, ry, 
    "wrong # args: 'radius coordinates' should be {rx ry}") != Tcl.OK:
    return Tcl.ERROR

  # Radius
  let 
    xAxisRotation = objv[3].getFloat()
    largeA = objv[4].getBool()
    sweepF = objv[5].getBool()

  # Coordinates
  if getListFloat(interp, objv[6], x, y, 
    "wrong # args: 'coordinates' should be {x y}") != Tcl.OK:
    return Tcl.ERROR

  path.ellipticalArcTo(rx, ry, xAxisRotation, largeA, sweepF, x, y)

  return Tcl.OK

proc pix_path_quadraticCurveTo(clientData: Tcl.TClientData, interp: Tcl.PInterp, objc: cint, objv: Tcl.PPObj): cint {.cdecl.} =
  # Adds a quadratic Bézier curve to the current sub-path.
  # 
  # path         - [path]
  # coordinates1 - A list {x1 y1}
  # coordinates2 - A list {x2 y2}
  #
  # It requires two points:<br>
  # The first one is a control point and the second one is the end point.
  # The starting point is the latest point in the current path, which can be changed
  # using `pix::path::moveTo` before creating the quadratic Bézier curve.
  #
  # Returns: Nothing.
  if objc != 4:
    Tcl.WrongNumArgs(interp, 1, objv, "<path> coordinates1 coordinates2")
    return Tcl.ERROR

  # Path
  let ptable = cast[PixTable](clientData)
  let path = ptable.load(interp, objv[1], pixie.Path)
  if path.isNil: return Tcl.ERROR

  # Coordinates1
  var x1, y1, x2, y2: float32

  if getListFloat(interp, objv[2], x1, y1,
    "wrong # args: 'coordinates1' should be {x1 y1}") != Tcl.OK:
    return Tcl.ERROR

  # Coordinates2
  if getListFloat(interp, objv[3], x2, y2,
    "wrong # args: 'coordinates2' should be {x2 y2}") != Tcl.OK:
    return Tcl.ERROR

  path.quadraticCurveTo(x1, y1, x2, y2)

  return Tcl.OK

proc pix_path_roundedRect(clientData: Tcl.TClientData, interp: Tcl.PInterp, objc: cint, objv: Tcl.PPObj): cint {.cdecl.} =
  # Adds a rectangle. Clockwise parameter can be used to subtract a 
  # rect from a path when using even-odd winding rule. 
  # 
  # path         - [path]
  # coordinates  - A list {x y}
  # size         - A list {width height}
  # radius       - Double value or list radius {nw ne se sw}
  # ccw          - Boolean value (optional:true)
  #
  # Returns: Nothing.
  if objc notin [5, 6]:
    Tcl.WrongNumArgs(interp, 1, objv,
      "<path> coordinates size radius ?ccw?"
    )
    return Tcl.ERROR

  # Path
  let ptable = cast[PixTable](clientData)
  let path = ptable.load(interp, objv[1], pixie.Path)
  if path.isNil: return Tcl.ERROR

  var
    x, y, width, height: float32
    count: Tcl.Size
    ccw: bool = true
    radius: Tcl.PPObj

  # Coordinates
  if getListFloat(interp, objv[2], x, y,
    "wrong # args: 'coordinates' should be {x y}") != Tcl.OK:
    return Tcl.ERROR

  # Size
  if getListFloat(interp, objv[3], width, height,
    "wrong # args: 'size' should be {width height}") != Tcl.OK:
    return Tcl.ERROR

  # Radius
  if Tcl.ListObjGetElements(interp, objv[4], count, radius) != Tcl.OK:
    return Tcl.ERROR

  let (nw, ne, se, sw) =
    case count:
      of 1:
        let r = radius[0].getFloat()
        (r, r, r, r)
      of 4:
          (radius[0].getFloat(), radius[1].getFloat(),
           radius[2].getFloat(), radius[3].getFloat())
      else:
        return pixUtils.errorMSG(interp,
          "wrong # args: 'radius' should be a single " & 
          "value or a list of 4 values {nw ne se sw}"
        )

  if objc == 6:
    ccw = objv[5].getBool()

  path.roundedRect(x, y, width, height, nw, ne, se, sw, ccw)

  return Tcl.OK

proc pix_path_strokeOverlaps(clientData: Tcl.TClientData, interp: Tcl.PInterp, objc: cint, objv: Tcl.PPObj): cint {.cdecl.} =
  # Checks whether a given point intersects the stroked outline of the path.
  #
  # path        - [path] object handle
  # coordinates - A Tcl list {x y} (the point to test)
  # options     - An optional dictionary of stroke rendering settings (optional).
  # 
  # If the dictionary is present it should contain the following keys:<br>
  # #Begintable
  # **transform**   : The transformation matrix to apply before stroking the path.
  # **strokeWidth** : The width of the stroke.
  # **lineCap**     : The line cap style (Enum).
  # **lineJoin**    : The line join style (Enum).
  # **miterLimit**  : The miter limit for the line join.
  # **dashes**      : The dashes to apply to the stroke.
  # #EndTable
  #
  # Returns: True if the point overlaps the stroke outline, false otherwise.
  if objc notin [3, 4]:
    Tcl.WrongNumArgs(interp, 1, objv,
      "<path> coordinates {?key value key value ...?}"
    )
    return Tcl.ERROR

  # Path
  let ptable = cast[PixTable](clientData)
  let path = ptable.load(interp, objv[1], pixie.Path)
  if path.isNil: return Tcl.ERROR

  # Coordinates
  var x, y: float32
  if getListFloat(interp, objv[2], x, y,
    "wrong # args: 'coordinates' should be {x y}") != Tcl.OK:
    return Tcl.ERROR

  let inside = try:
    if objc == 4:
      var opts = pixParses.RenderOptions()
      pixParses.dictOptions(interp, objv[3], opts)

      path.strokeOverlaps(
        vec2(x, y),
        transform   = opts.transform,
        strokeWidth = opts.strokeWidth,
        lineCap     = opts.lineCap,
        lineJoin    = opts.lineJoin,
        miterLimit  = opts.miterLimit,
        dashes      = opts.dashes
      )
    else:
      path.strokeOverlaps(vec2(x, y))
  except CatchableError as e:
    return pixUtils.errorMSG(interp, "pix(error): " & e.msg)

  Tcl.SetObjResult(interp, Tcl.NewIntObj(inside.cint))

  return Tcl.OK

proc pix_path_polyPath(clientData: Tcl.TClientData, interp: Tcl.PInterp, objc: cint, objv: Tcl.PPObj): cint {.cdecl.} =
  # Adds a closed polygon sub-path from a list of {x y} points.
  # The first point opens a new sub-path (moveTo), each following point is
  # connected with a straight line (lineTo), then the sub-path is closed.
  #
  # path         - [path]
  # coordinates  - A list of points, each a list {x y}
  #
  # Returns: Nothing.
  if objc != 3:
    Tcl.WrongNumArgs(interp, 1, objv, "<path> {{x0 y0} {x1 y1} ...}")
    return Tcl.ERROR

  # Path
  let ptable = cast[PixTable](clientData)
  let path = ptable.load(interp, objv[1], pixie.Path)
  if path.isNil: return Tcl.ERROR

  var
    count: Tcl.Size
    elements: Tcl.PPObj

  if Tcl.ListObjGetElements(interp, objv[2], count, elements) != Tcl.OK:
    return Tcl.ERROR

  if count == 0:
    return Tcl.OK

  var x, y: float32

  if getListFloat(interp, elements[0], x, y, 
    "wrong # args: each point should be {x y}") != Tcl.OK:
    return Tcl.ERROR
  
  path.moveTo(x, y)

  for i in 1 ..< count:
    if getListFloat(interp, elements[i], x, y, 
      "wrong # args: each point should be {x y}") != Tcl.OK:
      return Tcl.ERROR
    path.lineTo(x, y)

  path.closePath()

  return Tcl.OK

proc pix_path_polyLine(clientData: Tcl.TClientData, interp: Tcl.PInterp, objc: cint, objv: Tcl.PPObj): cint {.cdecl.} =
  # Adds an open polyline sub-path from a list of {x y} points.
  # The first point opens a new sub-path (moveTo), each following point is
  # connected with a straight line (lineTo). The sub-path is **NOT** closed.
  #
  # path        - [path]
  # coordinates - A list of points, each a list {x y}
  #
  # Returns: Nothing.
  if objc != 3:
    Tcl.WrongNumArgs(interp, 1, objv, "<path> {{x0 y0} {x1 y1} ...}")
    return Tcl.ERROR

  let ptable = cast[PixTable](clientData)
  let path = ptable.load(interp, objv[1], pixie.Path)
  if path.isNil: return Tcl.ERROR

  var
    count: Tcl.Size
    elements: Tcl.PPObj

  if Tcl.ListObjGetElements(interp, objv[2], count, elements) != Tcl.OK:
    return Tcl.ERROR

  if count == 0:
    return Tcl.OK

  var x, y: float32

  if getListFloat(interp, elements[0], x, y, 
    "wrong # args: each point should be {x y}") != Tcl.OK:
    return Tcl.ERROR
  
  path.moveTo(x, y)

  for i in 1 ..< count:
    if getListFloat(interp, elements[i], x, y, 
      "wrong # args: each point should be {x y}") != Tcl.OK:
      return Tcl.ERROR
    path.lineTo(x, y)

  return Tcl.OK

proc pix_path_toString*(clientData: Tcl.TClientData, interp: Tcl.PInterp, objc: cint, objv: Tcl.PPObj): cint {.cdecl.} =
  # Parses a [path] object and returns its SVG path string representation.
  #
  # path - [path] object handle
  #
  # Returns: The parsed [path] as an SVG-style string.
  if objc != 2:
    Tcl.WrongNumArgs(interp, 1, objv, "<path>")
    return Tcl.ERROR

  # Path
  let ptable = cast[PixTable](clientData)
  let path = ptable.load(interp, objv[1], pixie.Path)
  if path.isNil: return Tcl.ERROR

  Tcl.SetObjResult(
    interp, 
    Tcl.NewStringObj(cstring($path), -1)
  )

  return Tcl.OK

proc pix_path_len(clientData: Tcl.TClientData, interp: Tcl.PInterp, objc: cint, objv: Tcl.PPObj): cint {.cdecl.} =
  # Computes the total length of the path, all sub-paths included.
  # Curves and arcs are flattened into line segments before measuring,
  # so their length is approximate. The gap between two sub-paths (moveTo) is not counted,
  # the closing segment of a closePath is.
  #
  # path      - [path] object handle
  # transform - An optional 3x3 transformation matrix (optional:identityMatrix)
  #
  # Returns: A Tcl double value.
  if objc notin [2, 3]:
    Tcl.WrongNumArgs(interp, 1, objv, "<path> ?matrix?")
    return Tcl.ERROR

  # Path
  let ptable = cast[PixTable](clientData)
  let path = ptable.load(interp, objv[1], pixie.Path)
  if path.isNil: return Tcl.ERROR

  let mtx = if objc == 3: 
      objv[2].getMtx() 
    else: 
      mat3()

  let shapes = try:
    pixUtils.flattenPath(path, mtx)
  except PixieError as e:
    return pixUtils.errorMSG(interp, "pix(error): " & e.msg)

  var length = 0.0
  for shape in shapes:
    for i in 1 ..< shape.len:
      let (a, b) = (shape[i - 1], shape[i])
      length += hypot(b.x.float - a.x.float, b.y.float - a.y.float)

  Tcl.SetObjResult(interp, Tcl.NewDoubleObj(length))

  return Tcl.OK

proc pix_path_pointAt(clientData: Tcl.TClientData, interp: Tcl.PInterp, objc: cint, objv: Tcl.PPObj): cint {.cdecl.} =
  # Computes the point and the direction of the path at a given distance
  # from its start. The distance is clamped between 0 and the path length.
  # Sub-paths are walked one after the other, the gap between them is not counted.
  #
  # path      - [path] object handle
  # distance  - Double value
  # transform - An optional 3x3 transformation matrix (optional:identityMatrix)
  #
  # Returns: A Tcl dictionary with keys {x y angle}, angle is the direction
  # of the path in radians.
  if objc notin [3, 4]:
    Tcl.WrongNumArgs(interp, 1, objv, "<path> distance ?matrix?")
    return Tcl.ERROR

  # Path
  let ptable = cast[PixTable](clientData)
  let path = ptable.load(interp, objv[1], pixie.Path)
  if path.isNil: return Tcl.ERROR

  let 
    distance = objv[2].getFloat()
    mtx = if objc == 4: 
      objv[3].getMtx() 
    else: 
      mat3()

  let shapes = try:
    pixUtils.flattenPath(path, mtx)
  except PixieError as e:
    return pixUtils.errorMSG(interp, "pix(error): " & e.msg)

  let target = max(distance, 0.0)
  var
    walked, x, y, angle: float
    found = false

  block search:
    for shape in shapes:
      for i in 1 ..< shape.len:
        let
          (a, b)   = (shape[i - 1], shape[i])
          (dx, dy) = (b.x.float - a.x.float, b.y.float - a.y.float)
          segLen   = hypot(dx, dy)

        if segLen == 0: continue

        # If target is beyond the path, t stays at 1 on the last segment.
        let t = min((target - walked) / segLen, 1.0)
        x = a.x.float + dx * t
        y = a.y.float + dy * t
        angle = arctan2(dy, dx)
        found = true

        if walked + segLen >= target: break search
        walked += segLen

  if not found:
    return pixUtils.errorMSG(interp, "pix(error): path has no length")

  let dict = Tcl.NewDictObj()
  for (key, value) in {"x": x, "y": y, "angle": angle}:
    discard Tcl.DictObjPut(
      nil, dict, Tcl.NewStringObj(key.cstring, -1), Tcl.NewDoubleObj(value)
    )

  Tcl.SetObjResult(interp, dict)

  return Tcl.OK

proc pix_path_trim(clientData: Tcl.TClientData, interp: Tcl.PInterp, objc: cint, objv: Tcl.PPObj): cint {.cdecl.} =
  # Extracts the part of a path located between two distances from its start.
  # Distances are clamped to the path length. If start >= end,
  # the returned path is empty.
  #
  # path      - [path] object handle
  # start     - Double value
  # end       - Double value
  # transform - An optional 3x3 transformation matrix (optional:identityMatrix)
  #
  # Returns: A *new* handle [path] object, made of line segments.
  if objc notin [4, 5]:
    Tcl.WrongNumArgs(interp, 1, objv, "<path> start end ?matrix?")
    return Tcl.ERROR

  # Path
  let ptable = cast[PixTable](clientData)
  let path = ptable.load(interp, objv[1], pixie.Path)
  if path.isNil: return Tcl.ERROR

  # Distances
  let 
    start = objv[2].getFloat()
    stop  = objv[3].getFloat()
    mtx = if objc == 5: 
      objv[4].getMtx() 
    else: 
      mat3()

  let shapes = try:
    path.flattenPath(mtx)
  except PixieError as e:
    return pixUtils.errorMSG(interp, "pix(error): " & e.msg)

  let
    (first, last) = (max(start, 0.0), stop)
    trimmed = newPath()

  if first < last:
    var walked = 0.0

    for shape in shapes:
      let shapeStart = walked
      var drawing = false

      for i in 1 ..< shape.len:
        let
          (ax, ay) = (shape[i - 1].x.float, shape[i - 1].y.float)
          (dx, dy) = (shape[i].x.float - ax, shape[i].y.float - ay)
          segLen   = hypot(dx, dy)

        if segLen == 0: continue

        let segEnd = walked + segLen
        if segEnd > first and walked < last:
          let
            t0 = max((first - walked) / segLen, 0.0)
            t1 = min((last  - walked) / segLen, 1.0)
          if not drawing:
            trimmed.moveTo(float32(ax + dx * t0), float32(ay + dy * t0))
            drawing = true
          trimmed.lineTo(float32(ax + dx * t1), float32(ay + dy * t1))

        walked = segEnd

      # A closed sub-path kept entirely stays closed (proper line join).
      if drawing and shape.len > 2 and shape[0] == shape[^1] and
         first <= shapeStart and last >= walked - 1e-6:
        trimmed.closePath()

  let key = trimmed.toHexPtr()
  ptable.add(key, trimmed)

  Tcl.SetObjResult(interp, Tcl.NewStringObj(key.cstring, -1))

  return Tcl.OK

proc pix_path_destroy(clientData: Tcl.TClientData, interp: Tcl.PInterp, objc: cint, objv: Tcl.PPObj): cint {.cdecl.} =
  # Destroy the [path] or all paths if special word `all` is specified.
  # 
  # value - [path] object or string.
  #
  # Returns: Nothing.
  if objc != 2:
    Tcl.WrongNumArgs(interp, 1, objv, "<path>|string('all')")
    return Tcl.ERROR

  let ptable = cast[PixTable](clientData)
  let key = $objv[1]

  # Path
  if key == "all":
    ptable.clear(pixie.Path)
  else:
    ptable.delKey(key, pixie.Path)

  return Tcl.OK