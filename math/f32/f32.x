// Copyright 2015 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

// Package f32 implements float32 vector and matrix types.

module f32

// Vec2 is a 2-element vector.
export type Vec2 = [float32; 2]

// Vec3 is a 3-element vector.
export type Vec3 = [float32; 3]

// Vec4 is a 4-element vector.
export type Vec4 = [float32; 4]

// Mat3 is a 3x3 matrix in row major order.
//
// m[3*r + c] is the element in the r'th row and c'th column.
export type Mat3 = [float32; 9]

// Mat4 is a 4x4 matrix in row major order.
//
// m[4*r + c] is the element in the r'th row and c'th column.
export type Mat4 = [float32; 16]

// Aff3 is a 3x3 affine transformation matrix in row major order, where the
// bottom row is implicitly [0 0 1].
//
// m[3*r + c] is the element in the r'th row and c'th column.
export type Aff3 = [float32; 6]

// Aff4 is a 4x4 affine transformation matrix in row major order, where the
// bottom row is implicitly [0 0 0 1].
//
// m[4*r + c] is the element in the r'th row and c'th column.
export type Aff4 = [float32; 12]
