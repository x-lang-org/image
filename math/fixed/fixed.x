// Copyright 2015 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

// Package fixed implements fixed-point integer types.

module fixed

import fmt

// I returns the integer value i as an Int26_6.
//
// For example, passing the integer value 2 yields Int26_6(128).
export function i(i_1: integer) -> Int26_6 {
    return ((i_1 << 6) as Int26_6)
}

// Int26_6 is a signed 26.6 fixed-point number.
//
// The integer part ranges from -33554432 to 33554431, inclusive. The
// fractional part has 6 bits of precision.
//
// For example, the number one-and-a-quarter is Int26_6(1<<6 + 1<<4).
export type Int26_6 = int32

// String returns a human-readable representation of a 26.6 fixed-point number.
//
// For example, the number one-and-a-quarter becomes "1:16".
export function (mutable x: Int26_6).string() -> string {
    const SHIFT = 6
    const MASK = (1 << 6) - 1
    if x >= 0 {
        return fmt::sprintf("%d:%02d", ((x >> SHIFT) as int32), ((x & MASK) as int32))
    }
    x = -x
    if x >= 0 {
        return fmt::sprintf("-%d:%02d", ((x >> SHIFT) as int32), ((x & MASK) as int32))
    }
    return "-33554432:00"
}

// Floor returns the greatest integer value less than or equal to x.
//
// Its return type is int, not Int26_6.
export function (x: Int26_6).floor() -> integer {
    return (((x + 0x00) >> 6) as integer)
}

// Round returns the nearest integer value to x. Ties are rounded up.
//
// Its return type is int, not Int26_6.
export function (x: Int26_6).round() -> integer {
    return (((x + 0x20) >> 6) as integer)
}

// Ceil returns the least integer value greater than or equal to x.
//
// Its return type is int, not Int26_6.
export function (x: Int26_6).ceil() -> integer {
    return (((x + 0x3f) >> 6) as integer)
}

// Mul returns x*y in 26.6 fixed-point arithmetic.
export function (x: Int26_6).mul(y: Int26_6) -> Int26_6 {
    return (((((x as int64) * (y as int64)) + (1 << 5)) >> 6) as Int26_6)
}

// Int52_12 is a signed 52.12 fixed-point number.
//
// The integer part ranges from -2251799813685248 to 2251799813685247,
// inclusive. The fractional part has 12 bits of precision.
//
// For example, the number one-and-a-quarter is Int52_12(1<<12 + 1<<10).
export type Int52_12 = int64

// String returns a human-readable representation of a 52.12 fixed-point
// number.
//
// For example, the number one-and-a-quarter becomes "1:1024".
export function (mutable x: Int52_12).string() -> string {
    const SHIFT = 12
    const MASK = (1 << 12) - 1
    if x >= 0 {
        return fmt::sprintf("%d:%04d", ((x >> SHIFT) as int64), ((x & MASK) as int64))
    }
    x = -x
    if x >= 0 {
        return fmt::sprintf("-%d:%04d", ((x >> SHIFT) as int64), ((x & MASK) as int64))
    }
    return "-2251799813685248:0000"
}

// Floor returns the greatest integer value less than or equal to x.
//
// Its return type is int, not Int52_12.
export function (x: Int52_12).floor() -> integer {
    return (((x + 0x000) >> 12) as integer)
}

// Round returns the nearest integer value to x. Ties are rounded up.
//
// Its return type is int, not Int52_12.
export function (x: Int52_12).round() -> integer {
    return (((x + 0x800) >> 12) as integer)
}

// Ceil returns the least integer value greater than or equal to x.
//
// Its return type is int, not Int52_12.
export function (x: Int52_12).ceil() -> integer {
    return (((x + 0xfff) >> 12) as integer)
}

// Mul returns x*y in 52.12 fixed-point arithmetic.
export function (x: Int52_12).mul(y: Int52_12) -> Int52_12 {
    const M = 52
    const N = 12
    let (lo, hi) = muli64((x as int64), (y as int64))
    let mutable ret = (((hi << M) | (lo >> N)) as Int52_12)
    ret += (((lo >> (N - 1)) & 1) as Int52_12)
    return ret
}

// muli64 multiplies two int64 values, returning the 128-bit signed integer
// result as two uint64 values.
//
// This implementation is similar to $GOROOT/src/runtime/softfloat64.go's mullu
// function, which is in turn adapted from Hacker's Delight.
function muli64(u: int64, v: int64) -> (uint64, uint64) {
    const S = 32
    const MASK = (1 << S) - 1
    let u1 = ((u >> S) as uint64)
    let u0 = ((u & MASK) as uint64)
    let v1 = ((v >> S) as uint64)
    let v0 = ((v & MASK) as uint64)
    let w0 = u0 * v0
    let t = (u1 * v0) + (w0 >> S)
    let mutable w1 = t & MASK
    let w2 = (((t as int64) >> S) as uint64)
    w1 += u0 * v1
    return ((u as uint64) * (v as uint64), (u1 * v1) + w2 + (((w1 as int64) >> S) as uint64))
}

// P returns the integer values x and y as a Point26_6.
//
// For example, passing the integer values (2, -3) yields Point26_6{128, -192}.
export function p(x: integer, y: integer) -> Point26_6 {
    return Point26_6 { x: ((x << 6) as Int26_6), y: ((y << 6) as Int26_6) }
}

// Point26_6 is a 26.6 fixed-point coordinate pair.
//
// It is analogous to the image.Point type in the standard library.
export struct Point26_6 {
    export x: Int26_6 `json:"X" xml:"X,xdefault"`,
    export y: Int26_6 `json:"Y" xml:"Y,xdefault"`,
}

// Add returns the vector p+q.
export function (p_1: Point26_6).add(q: Point26_6) -> Point26_6 {
    return Point26_6 { x: p_1.x + q.x, y: p_1.y + q.y }
}

// Sub returns the vector p-q.
export function (p_1: Point26_6).sub(q: Point26_6) -> Point26_6 {
    return Point26_6 { x: p_1.x - q.x, y: p_1.y - q.y }
}

// Mul returns the vector p*k.
export function (p_1: Point26_6).mul(k: Int26_6) -> Point26_6 {
    return Point26_6 { x: (p_1.x * k) / 64, y: (p_1.y * k) / 64 }
}

// Div returns the vector p/k.
export function (p_1: Point26_6).div(k: Int26_6) -> Point26_6 {
    return Point26_6 { x: (p_1.x * 64) / k, y: (p_1.y * 64) / k }
}

// In returns whether p is in r.
export function (p_1: Point26_6).in(r_1: Rectangle26_6) -> boolean {
    return (r_1.min.x <= p_1.x) and (p_1.x < r_1.max.x) and (r_1.min.y <= p_1.y) and (p_1.y < r_1.max.y)
}

// Point52_12 is a 52.12 fixed-point coordinate pair.
//
// It is analogous to the image.Point type in the standard library.
export struct Point52_12 {
    export x: Int52_12 `json:"X" xml:"X,xdefault"`,
    export y: Int52_12 `json:"Y" xml:"Y,xdefault"`,
}

// Add returns the vector p+q.
export function (p_1: Point52_12).add(q: Point52_12) -> Point52_12 {
    return Point52_12 { x: p_1.x + q.x, y: p_1.y + q.y }
}

// Sub returns the vector p-q.
export function (p_1: Point52_12).sub(q: Point52_12) -> Point52_12 {
    return Point52_12 { x: p_1.x - q.x, y: p_1.y - q.y }
}

// Mul returns the vector p*k.
export function (p_1: Point52_12).mul(k: Int52_12) -> Point52_12 {
    return Point52_12 { x: (p_1.x * k) / 4096, y: (p_1.y * k) / 4096 }
}

// Div returns the vector p/k.
export function (p_1: Point52_12).div(k: Int52_12) -> Point52_12 {
    return Point52_12 { x: (p_1.x * 4096) / k, y: (p_1.y * 4096) / k }
}

// In returns whether p is in r.
export function (p_1: Point52_12).in(r_1: Rectangle52_12) -> boolean {
    return (r_1.min.x <= p_1.x) and (p_1.x < r_1.max.x) and (r_1.min.y <= p_1.y) and (p_1.y < r_1.max.y)
}

// R returns the integer values minX, minY, maxX, maxY as a Rectangle26_6.
//
// For example, passing the integer values (0, 1, 2, 3) yields
// Rectangle26_6{Point26_6{0, 64}, Point26_6{128, 192}}.
//
// Like the image.Rect function in the standard library, the returned rectangle
// has minimum and maximum coordinates swapped if necessary so that it is
// well-formed.
export function r(mutable min_x: integer, mutable min_y: integer, mutable max_x: integer, mutable max_y: integer) -> Rectangle26_6 {
    if min_x > max_x {
        (min_x, max_x) = (max_x, min_x)
    }
    if min_y > max_y {
        (min_y, max_y) = (max_y, min_y)
    }
    return Rectangle26_6 { min: Point26_6 { x: ((min_x << 6) as Int26_6), y: ((min_y << 6) as Int26_6) }, max: Point26_6 { x: ((max_x << 6) as Int26_6), y: ((max_y << 6) as Int26_6) } }
}

// Rectangle26_6 is a 26.6 fixed-point coordinate rectangle. The Min bound is
// inclusive and the Max bound is exclusive. It is well-formed if Min.X <=
// Max.X and likewise for Y.
//
// It is analogous to the image.Rectangle type in the standard library.
export struct Rectangle26_6 {
    export min: Point26_6 `json:"Min" xml:"Min,xdefault"`,
    export max: Point26_6 `json:"Max" xml:"Max,xdefault"`,
}

// Add returns the rectangle r translated by p.
export function (r_1: Rectangle26_6).add(p_1: Point26_6) -> Rectangle26_6 {
    return Rectangle26_6 { min: Point26_6 { x: r_1.min.x + p_1.x, y: r_1.min.y + p_1.y }, max: Point26_6 { x: r_1.max.x + p_1.x, y: r_1.max.y + p_1.y } }
}

// Sub returns the rectangle r translated by -p.
export function (r_1: Rectangle26_6).sub(p_1: Point26_6) -> Rectangle26_6 {
    return Rectangle26_6 { min: Point26_6 { x: r_1.min.x - p_1.x, y: r_1.min.y - p_1.y }, max: Point26_6 { x: r_1.max.x - p_1.x, y: r_1.max.y - p_1.y } }
}

// Intersect returns the largest rectangle contained by both r and s. If the
// two rectangles do not overlap then the zero rectangle will be returned.
export function (mutable r_1: Rectangle26_6).intersect(s: Rectangle26_6) -> Rectangle26_6 {
    if r_1.min.x < s.min.x {
        r_1.min.x = s.min.x
    }
    if r_1.min.y < s.min.y {
        r_1.min.y = s.min.y
    }
    if r_1.max.x > s.max.x {
        r_1.max.x = s.max.x
    }
    if r_1.max.y > s.max.y {
        r_1.max.y = s.max.y
    }
    if r_1.empty() {
        return Rectangle26_6 {}
    }
    return r_1
}

// Union returns the smallest rectangle that contains both r and s.
export function (mutable r_1: Rectangle26_6).union(s: Rectangle26_6) -> Rectangle26_6 {
    if r_1.empty() {
        return s
    }
    if s.empty() {
        return r_1
    }
    if r_1.min.x > s.min.x {
        r_1.min.x = s.min.x
    }
    if r_1.min.y > s.min.y {
        r_1.min.y = s.min.y
    }
    if r_1.max.x < s.max.x {
        r_1.max.x = s.max.x
    }
    if r_1.max.y < s.max.y {
        r_1.max.y = s.max.y
    }
    return r_1
}

// Empty returns whether the rectangle contains no points.
export function (r_1: Rectangle26_6).empty() -> boolean {
    return (r_1.min.x >= r_1.max.x) or (r_1.min.y >= r_1.max.y)
}

// In returns whether every point in r is in s.
export function (r_1: Rectangle26_6).in(s: Rectangle26_6) -> boolean {
    if r_1.empty() {
        return true
    }
    return (s.min.x <= r_1.min.x) and (r_1.max.x <= s.max.x) and (s.min.y <= r_1.min.y) and (r_1.max.y <= s.max.y)
}

// Rectangle52_12 is a 52.12 fixed-point coordinate rectangle. The Min bound is
// inclusive and the Max bound is exclusive. It is well-formed if Min.X <=
// Max.X and likewise for Y.
//
// It is analogous to the image.Rectangle type in the standard library.
export struct Rectangle52_12 {
    export min: Point52_12 `json:"Min" xml:"Min,xdefault"`,
    export max: Point52_12 `json:"Max" xml:"Max,xdefault"`,
}

// Add returns the rectangle r translated by p.
export function (r_1: Rectangle52_12).add(p_1: Point52_12) -> Rectangle52_12 {
    return Rectangle52_12 { min: Point52_12 { x: r_1.min.x + p_1.x, y: r_1.min.y + p_1.y }, max: Point52_12 { x: r_1.max.x + p_1.x, y: r_1.max.y + p_1.y } }
}

// Sub returns the rectangle r translated by -p.
export function (r_1: Rectangle52_12).sub(p_1: Point52_12) -> Rectangle52_12 {
    return Rectangle52_12 { min: Point52_12 { x: r_1.min.x - p_1.x, y: r_1.min.y - p_1.y }, max: Point52_12 { x: r_1.max.x - p_1.x, y: r_1.max.y - p_1.y } }
}

// Intersect returns the largest rectangle contained by both r and s. If the
// two rectangles do not overlap then the zero rectangle will be returned.
export function (mutable r_1: Rectangle52_12).intersect(s: Rectangle52_12) -> Rectangle52_12 {
    if r_1.min.x < s.min.x {
        r_1.min.x = s.min.x
    }
    if r_1.min.y < s.min.y {
        r_1.min.y = s.min.y
    }
    if r_1.max.x > s.max.x {
        r_1.max.x = s.max.x
    }
    if r_1.max.y > s.max.y {
        r_1.max.y = s.max.y
    }
    if r_1.empty() {
        return Rectangle52_12 {}
    }
    return r_1
}

// Union returns the smallest rectangle that contains both r and s.
export function (mutable r_1: Rectangle52_12).union(s: Rectangle52_12) -> Rectangle52_12 {
    if r_1.empty() {
        return s
    }
    if s.empty() {
        return r_1
    }
    if r_1.min.x > s.min.x {
        r_1.min.x = s.min.x
    }
    if r_1.min.y > s.min.y {
        r_1.min.y = s.min.y
    }
    if r_1.max.x < s.max.x {
        r_1.max.x = s.max.x
    }
    if r_1.max.y < s.max.y {
        r_1.max.y = s.max.y
    }
    return r_1
}

// Empty returns whether the rectangle contains no points.
export function (r_1: Rectangle52_12).empty() -> boolean {
    return (r_1.min.x >= r_1.max.x) or (r_1.min.y >= r_1.max.y)
}

// In returns whether every point in r is in s.
export function (r_1: Rectangle52_12).in(s: Rectangle52_12) -> boolean {
    if r_1.empty() {
        return true
    }
    return (s.min.x <= r_1.min.x) and (r_1.max.x <= s.max.x) and (s.min.y <= r_1.min.y) and (r_1.max.y <= s.max.y)
}
