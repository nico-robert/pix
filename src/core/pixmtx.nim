# Copyright (c) 2026 Nicolas ROBERT.
# Distributed under MIT license. Please see LICENSE for details

import vmath
import ./[pixutils, pixparses]
import std/sequtils
import ../bindings/tcl/binding as Tcl

proc pix_matrix_rot*(clientData: Tcl.TClientData, interp: Tcl.PInterp, objc: cint, objv: Tcl.PPObj): cint {.cdecl.} =
  # Creates a transformation rotation matrix or multiplies an existing one.
  #
  # angle  - Double value (radians), or a number 
  #          followed by a unit: `deg` or `rad`
  # matrix - Optional Tcl list of 9 numbers representing an input 3x3 matrix (optional:identityMatrix).
  #
  # Returns: The rotated 3x3 matrix as a Tcl list of 9 elements.
  if objc notin [2, 3]:
    Tcl.WrongNumArgs(interp, 1, objv, "angle ?matrix?")
    return Tcl.ERROR

  var matrix3: vmath.Mat3

  let angle = objv[1].getAngle()

  if objc == 3:
    matrix3 = objv[2].getMtx()
  else:
    matrix3 = vmath.mat3()

  matrix3 = matrix3 * vmath.rotate(-angle)

  Tcl.SetObjResult(interp, matrix3.addToListObj())

  return Tcl.OK

proc pix_matrix_inv*(clientData: Tcl.TClientData, interp: Tcl.PInterp, objc: cint, objv: Tcl.PPObj): cint {.cdecl.} =
  # Inverts the specified 3x3 transformation matrix.
  #
  # matrix - Optional Tcl list of 9 numbers representing an input 3x3 matrix (optional:identityMatrix).
  #
  # Returns: The inverted 3x3 matrix as a Tcl list of 9 elements.
  if objc > 2:
    Tcl.WrongNumArgs(interp, 1, objv, "?matrix?")
    return Tcl.ERROR

  var matrix3: vmath.Mat3

  if objc == 2:
    matrix3 = objv[1].getMtx()
  else:
    matrix3 = vmath.mat3()

  let det = matrix3.determinant()
  if abs(det) < 1e-10:
    return errorMSG(interp, "matrix is singular, cannot invert.")

  matrix3 = matrix3.inverse()

  Tcl.SetObjResult(interp, matrix3.addToListObj())

  return Tcl.OK

proc pix_matrix_determinant*(clientData: Tcl.TClientData, interp: Tcl.PInterp, objc: cint, objv: Tcl.PPObj): cint {.cdecl.} =
  # Computes the determinant of a 3x3 matrix.
  #
  # matrix - A Tcl list of 9 numbers representing the 3x3 matrix.
  #
  # Returns: The matrix determinant as a double.
  if objc != 2:
    Tcl.WrongNumArgs(interp, 1, objv, "matrix")
    return Tcl.ERROR

  let matrix3 = objv[1].getMtx()

  Tcl.SetObjResult(
    interp,
    Tcl.NewDoubleObj(matrix3.determinant())
  )

  return Tcl.OK

proc pix_matrix_transformPoint*(clientData: Tcl.TClientData, interp: Tcl.PInterp, objc: cint, objv: Tcl.PPObj): cint {.cdecl.} =
  # Transforms a 2D point using a 3x3 transformation matrix.
  #
  # point  - A Tcl list {x y} representing the point coordinates.
  # matrix - A Tcl list of 9 numbers representing the 3x3 matrix.
  #
  # Returns: A Tcl list {x y} containing the transformed coordinates.
  if objc != 3:
    Tcl.WrongNumArgs(interp, 1, objv, "{x y} matrix")
    return Tcl.ERROR

  # Point
  var x, y: float32

  if getListFloat(interp, objv[1], x, y, 
    "wrong # args: 'point' should be {x y}") != Tcl.OK:
    return Tcl.ERROR

  let transformed = objv[2].getMtx() * vec3(x, y, 1.0)

  let lptT = Tcl.NewListObj(2, nil)

  discard Tcl.ListObjAppendElement(interp, lptT, Tcl.NewDoubleObj(transformed.x))
  discard Tcl.ListObjAppendElement(interp, lptT, Tcl.NewDoubleObj(transformed.y))

  Tcl.SetObjResult(interp, lptT)

  return Tcl.OK

proc pix_matrix_identity*(clientData: Tcl.TClientData, interp: Tcl.PInterp, objc: cint, objv: Tcl.PPObj): cint {.cdecl.} =
  # Creates a 3x3 identity matrix.
  #
  # Returns: The identity matrix as a Tcl list of 9 elements.
  if objc != 1:
    Tcl.WrongNumArgs(interp, 1, objv, "")
    return Tcl.ERROR

  Tcl.SetObjResult(interp, vmath.mat3().addToListObj())

  return Tcl.OK

proc pix_matrix_scale*(clientData: Tcl.TClientData, interp: Tcl.PInterp, objc: cint, objv: Tcl.PPObj): cint {.cdecl.} =
  # Creates a scaling matrix or multiplies an existing one.
  #
  # scale  - A Tcl list {x y} representing scale factor coordinates.
  # matrix - Optional Tcl list of 9 numbers representing an input 3x3 matrix (optional:identityMatrix).
  #
  # Returns: The scaled 3x3 matrix as a Tcl list of 9 elements.
  if objc notin [2, 3]:
    Tcl.WrongNumArgs(interp, 1, objv, "{x y} ?matrix?")
    return Tcl.ERROR

  var
    x, y: float32
    matrix3: vmath.Mat3

  if getListFloat(interp, objv[1], x, y, 
    "wrong # args: 'scale' should be {x y}") != Tcl.OK:
    return Tcl.ERROR

  if objc == 3:
    matrix3 = objv[2].getMtx()
  else:
    matrix3 = vmath.mat3()

  matrix3 = matrix3 * vmath.scale(vec2(x, y))

  Tcl.SetObjResult(interp, matrix3.addToListObj())

  return Tcl.OK

proc pix_matrix_trans*(clientData: Tcl.TClientData, interp: Tcl.PInterp, objc: cint, objv: Tcl.PPObj): cint {.cdecl.} =
  # Creates a translation matrix or multiplies an existing one.
  #
  # trans  - A Tcl list {x y} representing translation distance coordinates.
  # matrix - Optional Tcl list of 9 numbers representing an input 3x3 matrix (optional:identityMatrix).
  #
  # Returns: The translated 3x3 matrix as a Tcl list of 9 elements.
  if objc notin [2, 3]:
    Tcl.WrongNumArgs(interp, 1, objv, "{x y} ?matrix?")
    return Tcl.ERROR

  var
    x, y: float32
    matrix3: vmath.Mat3

  if getListFloat(interp, objv[1], x, y, 
    "wrong # args: 'translation' should be {x y}") != Tcl.OK:
    return Tcl.ERROR

  if objc == 3:
    matrix3 = objv[2].getMtx()
  else:
    matrix3 = vmath.mat3()

  matrix3 = matrix3 * vmath.translate(vec2(x, y))

  Tcl.SetObjResult(interp, matrix3.addToListObj())

  return Tcl.OK

proc pix_matrix_nearlyEqual*(clientData: Tcl.TClientData, interp: Tcl.PInterp, objc: cint, objv: Tcl.PPObj): cint {.cdecl.} =
  # Checks whether two matrices are approximately equal.
  #
  # matrix1 - A Tcl list of 9 numbers representing an input 3x3 matrix
  # matrix2 - A Tcl list of 9 numbers representing an input 3x3 matrix
  #
  # Returns: 1 if the matrices are approximately equal, 0 otherwise.
  if objc != 3:
    Tcl.WrongNumArgs(interp, 1, objv, "matrix1 matrix2")
    return Tcl.ERROR

  Tcl.SetObjResult(interp, Tcl.NewIntObj(
    (objv[1].getMtx() ~= objv[2].getMtx()).cint
  ))

  return Tcl.OK

proc pix_matrix_mul*(clientData: Tcl.TClientData, interp: Tcl.PInterp, objc: cint, objv: Tcl.PPObj): cint {.cdecl.} =
  # Multiplies a sequence of 3x3 matrices together.
  #
  # args - A variable list of matrices, where each matrix is a Tcl list of 9 numbers.
  #
  # Returns: The resulting multiplied matrix as a Tcl list of 9 elements.
  if objc < 3:
    Tcl.WrongNumArgs(interp, 1, objv, "matrix1 matrix2 ?matrix ...?")
    return Tcl.ERROR

  var lm: seq[vmath.Mat3]

  for c in 1..objc-1:
    lm.add(objv[c].getMtx())

  let matrix3 = lm.foldl(a * b)

  Tcl.SetObjResult(interp, matrix3.addToListObj())

  return Tcl.OK