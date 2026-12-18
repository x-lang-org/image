// Copyright 2016 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

//x:generate go run gen.go
//x:generate asmfmt -w acc_amd64.s

// asmfmt is https://github.com/klauspost/asmfmt

// Package vector provides a rasterizer for 2-D vector graphics.

module vector

import image
import image.color
import image.draw
import math

// floatingPointMathThreshold is the width or height above which the rasterizer
// chooses to used floating point math instead of fixed point math.
//
// Both implementations of line segmentation rasterization (see raster_fixed.go
// and raster_floating.go) implement the same algorithm (in ideal, infinite
// precision math) but they perform differently in practice. The fixed point
// math version is roughly 1.25x faster (on GOARCH=amd64) on the benchmarks,
// but at sufficiently large scales, the computations will overflow and hence
// show rendering artifacts. The floating point math version has more
// consistent quality over larger scales, but it is significantly slower.
//
// This constant determines when to use the faster implementation and when to
// use the better quality implementation.
//
// The rationale for this particular value is that TestRasterizePolygon in
// vector_test.go checks the rendering quality of polygon edges at various
// angles, inscribed in a circle of diameter 512. It may be that a higher value
// would still produce acceptable quality, but 512 seems to work.
const FLOATING_POINT_MATH_THRESHOLD = 512

function lerp(t: float32, px: float32, py: float32, qx: float32, qy: float32) -> (float32, float32) {
    return (px + (t * (qx - px)), py + (t * (qy - py)))
}

function clamp(i: int32, width: int32) -> uint {
    if i < 0 {
        return 0
    }
    if i < width {
        return (i as uint)
    }
    return (width as uint)
}

// NewRasterizer returns a new Rasterizer whose rendered mask image is bounded
// by the given width and height.
export function new_rasterizer(w: integer, h: integer) -> &Rasterizer {
    let z = &Rasterizer {}
    z.reset(w, h)
    return z
}

// Raster is a 2-D vector graphics rasterizer.
//
// The zero value is usable, in that it is a Rasterizer whose rendered mask
// image has zero width and zero height. Call Reset to change its bounds.
export struct Rasterizer {
    buf_f32: [float32],
    buf_u32: [uint32],
    use_floating_point_math: boolean,
    size_field: image::Point,
    first_x: float32,
    first_y: float32,
    pen_x: float32,
    pen_y: float32,
    export draw_op: draw::Op `json:"DrawOp" xml:"DrawOp,xdefault"`,
}

// Reset resets a Rasterizer as if it was just returned by NewRasterizer.
//
// This includes setting z.DrawOp to draw.Over.
export function (mutable z: &Rasterizer).reset(w: integer, h: integer) {
    z.size_field = image::Point { x: w, y: h }
    z.first_x = 0
    z.first_y = 0
    z.pen_x = 0
    z.pen_y = 0
    z.draw_op = draw::OVER
    z.set_use_floating_point_math((w > FLOATING_POINT_MATH_THRESHOLD) or (h > FLOATING_POINT_MATH_THRESHOLD))
}

function (mutable z: &Rasterizer).set_use_floating_point_math(b: boolean) {
    z.use_floating_point_math = b
    if z.use_floating_point_math {
        {
            let n = z.size_field.x * z.size_field.y
            if n > z.buf_f32.capacity() {
                z.buf_f32 = ([float32])::with_length(n)
            } else {
                z.buf_f32 = z.buf_f32[..<n]
                for i in 0..<z.buf_f32.length() {
                    z.buf_f32[i] = 0
                }
            }
        }
    } else {
        {
            let n_1 = z.size_field.x * z.size_field.y
            if n_1 > z.buf_u32.capacity() {
                z.buf_u32 = ([uint32])::with_length(n_1)
            } else {
                z.buf_u32 = z.buf_u32[..<n_1]
                for i_1 in 0..<z.buf_u32.length() {
                    z.buf_u32[i_1] = 0
                }
            }
        }
    }
}

// Size returns the width and height passed to NewRasterizer or Reset.
export function (z: &Rasterizer).size() -> image::Point {
    return z.size_field
}

// Bounds returns the rectangle from (0, 0) to the width and height passed to
// NewRasterizer or Reset.
export function (z: &Rasterizer).bounds() -> image::Rectangle {
    return image::Rectangle { max: z.size_field }
}

// Pen returns the location of the path-drawing pen: the last argument to the
// most recent XxxTo call.
export function (z: &Rasterizer).pen() -> (float32, float32) {
    return (z.pen_x, z.pen_y)
}

// ClosePath closes the current path.
export function (z: &Rasterizer).close_path() {
    z.line_to(z.first_x, z.first_y)
}

// MoveTo starts a new path and moves the pen to (ax, ay).
//
// The coordinates are allowed to be out of the Rasterizer's bounds.
export function (mutable z: &Rasterizer).move_to(ax: float32, ay: float32) {
    z.first_x = ax
    z.first_y = ay
    z.pen_x = ax
    z.pen_y = ay
}

// LineTo adds a line segment, from the pen to (bx, by), and moves the pen to
// (bx, by).
//
// The coordinates are allowed to be out of the Rasterizer's bounds.
export function (z: &Rasterizer).line_to(bx: float32, by: float32) {
    if z.use_floating_point_math {
        z.floating_line_to(bx, by)
    } else {
        z.fixed_line_to(bx, by)
    }
}

// QuadTo adds a quadratic Bézier segment, from the pen via (bx, by) to (cx,
// cy), and moves the pen to (cx, cy).
//
// The coordinates are allowed to be out of the Rasterizer's bounds.
export function (z: &Rasterizer).quad_to(bx: float32, by: float32, cx: float32, cy: float32) {
    let (ax, ay) = (z.pen_x, z.pen_y)
    let devsq = dev_squared(ax, ay, bx, by, cx, cy)
    if devsq >= 0.333 {
        const TOL = 3
        let n = 1 + (math::sqrt(math::sqrt(TOL * (devsq as float))) as integer)
        let (mutable t, n_inv) = ((0 as float32), 1 / (n as float32))
        {
            let mutable i = 0
            while i < (n - 1) {
                t += n_inv
                let (abx, aby) = lerp(t, ax, ay, bx, by)
                let (bcx, bcy) = lerp(t, bx, by, cx, cy)
                z.line_to(lerp(t, abx, aby, bcx, bcy))
                i += 1
            }
        }
    }
    z.line_to(cx, cy)
}

// CubeTo adds a cubic Bézier segment, from the pen via (bx, by) and (cx, cy)
// to (dx, dy), and moves the pen to (dx, dy).
//
// The coordinates are allowed to be out of the Rasterizer's bounds.
export function (z: &Rasterizer).cube_to(bx: float32, by: float32, cx: float32, cy: float32, dx: float32, dy: float32) {
    let (ax, ay) = (z.pen_x, z.pen_y)
    let mutable devsq = dev_squared(ax, ay, bx, by, dx, dy)
    {
        let devsq_alt = dev_squared(ax, ay, cx, cy, dx, dy)
        if devsq < devsq_alt {
            devsq = devsq_alt
        }
    }
    if devsq >= 0.333 {
        const TOL = 3
        let n = 1 + (math::sqrt(math::sqrt(TOL * (devsq as float))) as integer)
        let (mutable t, n_inv) = ((0 as float32), 1 / (n as float32))
        {
            let mutable i = 0
            while i < (n - 1) {
                t += n_inv
                let (abx, aby) = lerp(t, ax, ay, bx, by)
                let (bcx, bcy) = lerp(t, bx, by, cx, cy)
                let (cdx, cdy) = lerp(t, cx, cy, dx, dy)
                let (abcx, abcy) = lerp(t, abx, aby, bcx, bcy)
                let (bcdx, bcdy) = lerp(t, bcx, bcy, cdx, cdy)
                z.line_to(lerp(t, abcx, abcy, bcdx, bcdy))
                i += 1
            }
        }
    }
    z.line_to(dx, dy)
}

// devSquared returns a measure of how curvy the sequence (ax, ay) to (bx, by)
// to (cx, cy) is. It determines how many line segments will approximate a
// Bézier curve segment.
//
// http://lists.nongnu.org/archive/html/freetype-devel/2016-08/msg00080.html
// gives the rationale for this evenly spaced heuristic instead of a recursive
// de Casteljau approach:
//
// The reason for the subdivision by n is that I expect the "flatness"
// computation to be semi-expensive (it's done once rather than on each
// potential subdivision) and also because you'll often get fewer subdivisions.
// Taking a circular arc as a simplifying assumption (i.e., a spherical cow),
// where I get n, a recursive approach would get 2^⌈lg n⌉, which, if I haven't
// made any horrible mistakes, is expected to be 33% more in the limit.
function dev_squared(ax: float32, ay: float32, bx: float32, by: float32, cx: float32, cy: float32) -> float32 {
    let devx = (ax - (2 * bx)) + cx
    let devy = (ay - (2 * by)) + cy
    return (devx * devx) + (devy * devy)
}

// Draw implements the Drawer interface from the standard library's image/draw
// package.
//
// The vector paths previously added via the XxxTo calls become the mask for
// drawing src onto dst.
export function (z: &Rasterizer).draw(dst: draw::Image, r: image::Rectangle, src: image::Image, sp: image::Point) {
    {
        let (src_1, ok) = try_as<&image::Uniform>(src)
        if ok {
            let (src_r, src_g, src_b, src_a) = src_1.rgba()
            when dst is {
                &image::Alpha as dst_1 => {
                    if src_a == 0xffff {
                        if z.draw_op == draw::OVER {
                            z.rasterize_dst_alpha_src_opaque_op_over(dst_1, r)
                        } else {
                            z.rasterize_dst_alpha_src_opaque_op_src(dst_1, r)
                        }
                        return
                    }
                }
                &image::RGBA as dst_1 => {
                    if z.draw_op == draw::OVER {
                        z.rasterize_dst_rgba_src_uniform_op_over(dst_1, r, src_r, src_g, src_b, src_a)
                    } else {
                        z.rasterize_dst_rgba_src_uniform_op_src(dst_1, r, src_r, src_g, src_b, src_a)
                    }
                    return
                }
            }
        }
    }
    if z.draw_op == draw::OVER {
        z.rasterize_op_over(dst, r, src, sp)
    } else {
        z.rasterize_op_src(dst, r, src, sp)
    }
}

function (mutable z: &Rasterizer).accumulate_mask() {
    if z.use_floating_point_math {
        {
            let n = z.size_field.x * z.size_field.y
            if n > z.buf_u32.capacity() {
                z.buf_u32 = ([uint32])::with_length(n)
            } else {
                z.buf_u32 = z.buf_u32[..<n]
            }
        }
        if HAVE_ACCUMULATE_SIMD {
            floating_accumulate_mask_simd(z.buf_u32, z.buf_f32)
        } else {
            floating_accumulate_mask(z.buf_u32, z.buf_f32)
        }
    } else {
        if HAVE_ACCUMULATE_SIMD {
            fixed_accumulate_mask_simd(z.buf_u32)
        } else {
            fixed_accumulate_mask(z.buf_u32)
        }
    }
}

function (z: &Rasterizer).rasterize_dst_alpha_src_opaque_op_over(dst: &image::Alpha, r: image::Rectangle) {
    if (r == dst.bounds()) and (r == z.bounds()) {
        if z.use_floating_point_math {
            if HAVE_ACCUMULATE_SIMD {
                floating_accumulate_op_over_simd(dst.pix, z.buf_f32)
            } else {
                floating_accumulate_op_over(dst.pix, z.buf_f32)
            }
        } else {
            if HAVE_ACCUMULATE_SIMD {
                fixed_accumulate_op_over_simd(dst.pix, z.buf_u32)
            } else {
                fixed_accumulate_op_over(dst.pix, z.buf_u32)
            }
        }
        return
    }
    z.accumulate_mask()
    let mutable pix = dst.pix[dst.pix_offset(r.min.x, r.min.y)..]
    {
        let (mutable y, y1) = (0, r.max.y - r.min.y)
        while y < y1 {
            {
                let (mutable x, x1) = (0, r.max.x - r.min.x)
                while x < x1 {
                    let ma = z.buf_u32[(y * z.size_field.x) + x]
                    let i = (y * dst.stride) + x
                    let a = 0xffff - ma
                    pix[i] = ((((((pix[i] as uint32) * 0x101 * a) / 0xffff) + ma) >> 8) as uint8)
                    x += 1
                }
            }
            y += 1
        }
    }
}

function (z: &Rasterizer).rasterize_dst_alpha_src_opaque_op_src(dst: &image::Alpha, r: image::Rectangle) {
    if (r == dst.bounds()) and (r == z.bounds()) {
        if z.use_floating_point_math {
            if HAVE_ACCUMULATE_SIMD {
                floating_accumulate_op_src_simd(dst.pix, z.buf_f32)
            } else {
                floating_accumulate_op_src(dst.pix, z.buf_f32)
            }
        } else {
            if HAVE_ACCUMULATE_SIMD {
                fixed_accumulate_op_src_simd(dst.pix, z.buf_u32)
            } else {
                fixed_accumulate_op_src(dst.pix, z.buf_u32)
            }
        }
        return
    }
    z.accumulate_mask()
    let mutable pix = dst.pix[dst.pix_offset(r.min.x, r.min.y)..]
    {
        let (mutable y, y1) = (0, r.max.y - r.min.y)
        while y < y1 {
            {
                let (mutable x, x1) = (0, r.max.x - r.min.x)
                while x < x1 {
                    let ma = z.buf_u32[(y * z.size_field.x) + x]
                    pix[(y * dst.stride) + x] = ((ma >> 8) as uint8)
                    x += 1
                }
            }
            y += 1
        }
    }
}

function (z: &Rasterizer).rasterize_dst_rgba_src_uniform_op_over(dst: &image::RGBA, r: image::Rectangle, sr: uint32, sg: uint32, sb: uint32, sa: uint32) {
    z.accumulate_mask()
    let mutable pix = dst.pix[dst.pix_offset(r.min.x, r.min.y)..]
    {
        let (mutable y, y1) = (0, r.max.y - r.min.y)
        while y < y1 {
            {
                let (mutable x, x1) = (0, r.max.x - r.min.x)
                while x < x1 {
                    let ma = z.buf_u32[(y * z.size_field.x) + x]
                    let a = 0xffff - ((sa * ma) / 0xffff)
                    let i = (y * dst.stride) + (4 * x)
                    pix[i + 0] = ((((((pix[i + 0] as uint32) * 0x101 * a) + (sr * ma)) / 0xffff) >> 8) as uint8)
                    pix[i + 1] = ((((((pix[i + 1] as uint32) * 0x101 * a) + (sg * ma)) / 0xffff) >> 8) as uint8)
                    pix[i + 2] = ((((((pix[i + 2] as uint32) * 0x101 * a) + (sb * ma)) / 0xffff) >> 8) as uint8)
                    pix[i + 3] = ((((((pix[i + 3] as uint32) * 0x101 * a) + (sa * ma)) / 0xffff) >> 8) as uint8)
                    x += 1
                }
            }
            y += 1
        }
    }
}

function (z: &Rasterizer).rasterize_dst_rgba_src_uniform_op_src(dst: &image::RGBA, r: image::Rectangle, sr: uint32, sg: uint32, sb: uint32, sa: uint32) {
    z.accumulate_mask()
    let mutable pix = dst.pix[dst.pix_offset(r.min.x, r.min.y)..]
    {
        let (mutable y, y1) = (0, r.max.y - r.min.y)
        while y < y1 {
            {
                let (mutable x, x1) = (0, r.max.x - r.min.x)
                while x < x1 {
                    let ma = z.buf_u32[(y * z.size_field.x) + x]
                    let i = (y * dst.stride) + (4 * x)
                    pix[i + 0] = ((((sr * ma) / 0xffff) >> 8) as uint8)
                    pix[i + 1] = ((((sg * ma) / 0xffff) >> 8) as uint8)
                    pix[i + 2] = ((((sb * ma) / 0xffff) >> 8) as uint8)
                    pix[i + 3] = ((((sa * ma) / 0xffff) >> 8) as uint8)
                    x += 1
                }
            }
            y += 1
        }
    }
}

function (z: &Rasterizer).rasterize_op_over(dst: draw::Image, r: image::Rectangle, src: image::Image, sp: image::Point) {
    z.accumulate_mask()
    let mutable out = color::RGBA64 {}
    let outc = ((&out) as color::Color)
    {
        let (mutable y, y1) = (0, r.max.y - r.min.y)
        while y < y1 {
            {
                let (mutable x, x1) = (0, r.max.x - r.min.x)
                while x < x1 {
                    let (sr, sg, sb, sa) = src.at(sp.x + x, sp.y + y).rgba()
                    let ma = z.buf_u32[(y * z.size_field.x) + x]
                    let (dr, dg, db, da) = dst.at(r.min.x + x, r.min.y + y).rgba()
                    let a = 0xffff - ((sa * ma) / 0xffff)
                    out.r = ((((dr * a) + (sr * ma)) / 0xffff) as uint16)
                    out.g = ((((dg * a) + (sg * ma)) / 0xffff) as uint16)
                    out.b = ((((db * a) + (sb * ma)) / 0xffff) as uint16)
                    out.a = ((((da * a) + (sa * ma)) / 0xffff) as uint16)
                    dst.set(r.min.x + x, r.min.y + y, outc)
                    x += 1
                }
            }
            y += 1
        }
    }
}

function (z: &Rasterizer).rasterize_op_src(dst: draw::Image, r: image::Rectangle, src: image::Image, sp: image::Point) {
    z.accumulate_mask()
    let mutable out = color::RGBA64 {}
    let outc = ((&out) as color::Color)
    {
        let (mutable y, y1) = (0, r.max.y - r.min.y)
        while y < y1 {
            {
                let (mutable x, x1) = (0, r.max.x - r.min.x)
                while x < x1 {
                    let (sr, sg, sb, sa) = src.at(sp.x + x, sp.y + y).rgba()
                    let ma = z.buf_u32[(y * z.size_field.x) + x]
                    out.r = (((sr * ma) / 0xffff) as uint16)
                    out.g = (((sg * ma) / 0xffff) as uint16)
                    out.b = (((sb * ma) / 0xffff) as uint16)
                    out.a = (((sa * ma) / 0xffff) as uint16)
                    dst.set(r.min.x + x, r.min.y + y, outc)
                    x += 1
                }
            }
            y += 1
        }
    }
}
