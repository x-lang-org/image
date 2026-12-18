// Copyright 2015 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

//x:generate go run gen.go

module draw

import image
import image.color
import math
import sync
import "golang.org/x/image/math/f64"

// Copy copies the part of the source image defined by src and sr and writes
// the result of a Porter-Duff composition to the part of the destination image
// defined by dst and the translation of sr so that sr.Min translates to dp.
export function copy(dst: Image, dp: image::Point, src: image::Image, sr: image::Rectangle, op: Op, opts: &Options) {
    let mutable o: Options = Options {}
    if opts != nil {
        o = *opts
    }
    let dr = sr.add(dp.sub(sr.min))
    if o.dst_mask == nil {
        draw_mask(dst, dr, src, sr.min, o.src_mask, o.src_mask_p.add(sr.min), op)
    } else {
        nearest_neighbor.scale(dst, dr, src, sr, op, opts)
    }
}

// Scaler scales the part of the source image defined by src and sr and writes
// the result of a Porter-Duff composition to the part of the destination image
// defined by dst and dr.
//
// A Scaler is safe to use concurrently.
export interface Scaler {
    function scale(dst: Image, dr: image::Rectangle, src: image::Image, sr: image::Rectangle, op: Op, opts: &Options)
}

// Transformer transforms the part of the source image defined by src and sr
// and writes the result of a Porter-Duff composition to the part of the
// destination image defined by dst and the affine transform m applied to sr.
//
// For example, if m is the matrix
//
//	m00 m01 m02
//	m10 m11 m12
//
// then the src-space point (sx, sy) maps to the dst-space point
// (m00*sx + m01*sy + m02, m10*sx + m11*sy + m12).
//
// A Transformer is safe to use concurrently.
export interface Transformer {
    function transform(dst: Image, m: f64::Aff3, src: image::Image, sr: image::Rectangle, op: Op, opts: &Options)
}

// Options are optional parameters to Copy, Scale and Transform.
//
// A nil *Options means to use the default (zero) values of each field.
export struct Options {
    export dst_mask: image::Image `json:"DstMask" xml:"DstMask,xdefault"`,
    export dst_mask_p: image::Point `json:"DstMaskP" xml:"DstMaskP,xdefault"`,
    export src_mask: image::Image `json:"SrcMask" xml:"SrcMask,xdefault"`,
    export src_mask_p: image::Point `json:"SrcMaskP" xml:"SrcMaskP,xdefault"`,
}

// Interpolator is an interpolation algorithm, when dst and src pixels don't
// have a 1:1 correspondence.
//
// Of the interpolators provided by this package:
//   - NearestNeighbor is fast but usually looks worst.
//   - CatmullRom is slow but usually looks best.
//   - ApproxBiLinear has reasonable speed and quality.
//
// The time taken depends on the size of dr. For kernel interpolators, the
// speed also depends on the size of sr, and so are often slower than
// non-kernel interpolators, especially when scaling down.
export interface Interpolator extends Scaler, Transformer {}

// Kernel is an interpolator that blends source pixels weighted by a symmetric
// kernel function.
export struct Kernel {
    export support: float `json:"Support" xml:"Support,xdefault"`,
    export at: (t: float) -> float `json:"At" xml:"At,xdefault"`,
}

// Scale implements the Scaler interface.
export function (q: &Kernel).scale(dst: Image, dr: image::Rectangle, src: image::Image, sr: image::Rectangle, op: Op, opts: &Options) {
    q.new_scaler_1(dr.dx(), dr.dy(), sr.dx(), sr.dy(), false).scale(dst, dr, src, sr, op, opts)
}

// NewScaler returns a Scaler that is optimized for scaling multiple times with
// the same fixed destination and source width and height.
export function (q: &Kernel).new_scaler(dw: integer, dh: integer, sw: integer, sh: integer) -> Scaler {
    return q.new_scaler_1(dw, dh, sw, sh, true)
}

function (q: &Kernel).new_scaler_1(dw: integer, dh: integer, sw: integer, sh: integer, use_pool: boolean) -> Scaler {
    let mutable z = &KernelScaler { kernel: q, dw: (dw as int32), dh: (dh as int32), sw: (sw as int32), sh: (sh as int32), horizontal: new_distrib(q, (dw as int32), (sw as int32)), vertical: new_distrib(q, (dh as int32), (sh as int32)) }
    if use_pool {
        z.pool.new = function() -> any {
            let tmp = z.make_tmp_buf()
            return &tmp
        }
    }
    return z
}

// NearestNeighbor is the nearest neighbor interpolator. It is very fast,
// but usually gives very low quality results. When scaling up, the result
// will look 'blocky'.
export let nearest_neighbor = (NnInterpolator {} as Interpolator)
// ApproxBiLinear is a mixture of the nearest neighbor and bi-linear
// interpolators. It is fast, but usually gives medium quality results.
//
// It implements bi-linear interpolation when upscaling and a bi-linear
// blend of the 4 nearest neighbor pixels when downscaling. This yields
// nicer quality than nearest neighbor interpolation when upscaling, but
// the time taken is independent of the number of source pixels, unlike the
// bi-linear interpolator. When downscaling a large image, the performance
// difference can be significant.
export let approx_bi_linear = (AblInterpolator {} as Interpolator)
// BiLinear is the tent kernel. It is slow, but usually gives high quality
// results.
export let bi_linear = &Kernel { support: 1, at: function(t: float) -> float {
    return 1 - t
} }
// CatmullRom is the Catmull-Rom kernel. It is very slow, but usually gives
// very high quality results.
//
// It is an instance of the more general cubic BC-spline kernel with parameters
// B=0 and C=0.5. See Mitchell and Netravali, "Reconstruction Filters in
// Computer Graphics", Computer Graphics, Vol. 22, No. 4, pp. 221-228.
export let catmull_rom = &Kernel { support: 2, at: function(t_1: float) -> float {
    if t_1 < 1 {
        return (((((1.5 * t_1) as float) - 2.5) * t_1 * t_1) as float) + 1
    }
    return (((((((((-0.5 * t_1) as float) + 2.5) as float) * t_1) as float) - 4) * t_1) as float) + 2
} }

struct NnInterpolator {
}

struct AblInterpolator {
}

struct KernelScaler {
    kernel: &Kernel,
    dw: int32,
    dh: int32,
    sw: int32,
    sh: int32,
    horizontal: Distrib,
    vertical: Distrib,
    pool: sync::Pool,
}

function (z: &KernelScaler).make_tmp_buf() -> [[float; 4]] {
    return ([[float; 4]])::with_length(z.dw * z.sh)
}

// source is a range of contribs, their inverse total weight, and that ITW
// divided by 0xffff.
struct Source {
    i: int32,
    j: int32,
    inv_total_weight: float,
    inv_total_weight_ffff: float,
}

// contrib is the weight of a column or row.
struct Contrib {
    coord: int32,
    weight: float,
}

// distrib measures how source pixels are distributed over destination pixels.
struct Distrib {
    sources: [Source],
    contribs: [Contrib],
}

// newDistrib returns a distrib that distributes sw source columns (or rows)
// over dw destination columns (or rows).
function new_distrib(q: &Kernel, dw: int32, sw: int32) -> Distrib {
    let scale = (sw as float) / (dw as float)
    let (mutable half_width, mutable kernel_arg_scale) = (q.support, 1.0)
    if scale > 1 {
        half_width *= scale
        kernel_arg_scale = 1 / scale
    }
    let (mutable n, mutable sources) = ((0 as int32), ([Source])::with_length(dw))
    for x in 0..<sources.length() {
        let center = ((((x as float) + 0.5) * scale) as float) - 0.5
        let mutable i = (math::floor(center - half_width) as int32)
        if i < 0 {
            i = 0
        }
        let mutable j = (math::ceil(center + half_width) as int32)
        if j > sw {
            j = sw
            if j < i {
                j = i
            }
        }
        sources[x] = Source { i: i, j: j, inv_total_weight: center }
        n += j - i
    }
    let mutable contribs = ([Contrib])::with_capacity(n)
    for (k, b) in sources {
        let mutable total_weight = 0.0
        let l = (contribs.length() as int32)
        {
            let mutable coord = b.i
            while coord < b.j {
                let t = abs((b.inv_total_weight - (coord as float)) * kernel_arg_scale)
                if t >= q.support {
                    coord += 1
                    continue
                }
                let weight = q.at(t)
                if weight == 0 {
                    coord += 1
                    continue
                }
                total_weight += weight
                contribs = contribs.appending(Contrib { coord: coord, weight: weight })
                coord += 1
            }
        }
        total_weight = 1 / total_weight
        sources[k] = Source { i: l, j: (contribs.length() as int32), inv_total_weight: total_weight, inv_total_weight_ffff: total_weight / 0xffff }
    }
    return Distrib { sources: sources, contribs: contribs }
}

// abs is like math.Abs, but it doesn't care about negative zero, infinities or
// NaNs.
function abs(mutable f: float) -> float {
    if f < 0 {
        f = -f
    }
    return f
}

// ftou converts the range [0.0, 1.0] to [0, 0xffff].
function ftou(f: float) -> uint16 {
    let i = ((((0xffff * f) as float) + 0.5) as int32)
    if i > 0xffff {
        return 0xffff
    }
    if i > 0 {
        return (i as uint16)
    }
    return 0
}

// fffftou converts the range [0.0, 65535.0] to [0, 0xffff].
function fffftou(f: float) -> uint16 {
    let i = ((f + 0.5) as int32)
    if i > 0xffff {
        return 0xffff
    }
    if i > 0 {
        return (i as uint16)
    }
    return 0
}

// invert returns the inverse of m.
//
// TODO: move this into the f64 package, once we work out the convention for
// matrix methods in that package: do they modify the receiver, take a dst
// pointer argument, or return a new value?
function invert(m: &f64::Aff3) -> f64::Aff3 {
    let m00 = +m[(3 * 1) + 1]
    let m01 = -m[(3 * 0) + 1]
    let m02 = +((m[(3 * 1) + 2] * m[(3 * 0) + 1]) as float) - ((m[(3 * 1) + 1] * m[(3 * 0) + 2]) as float)
    let m10 = -m[(3 * 1) + 0]
    let m11 = +m[(3 * 0) + 0]
    let m12 = +((m[(3 * 1) + 0] * m[(3 * 0) + 2]) as float) - ((m[(3 * 1) + 2] * m[(3 * 0) + 0]) as float)
    let det = ((m00 * m11) as float) - ((m10 * m01) as float)
    return f64::Aff3 { m00 / det, m01 / det, m02 / det, m10 / det, m11 / det, m12 / det }
}

function mat_mul(p: &f64::Aff3, q: &f64::Aff3) -> f64::Aff3 {
    return f64::Aff3 { ((p[(3 * 0) + 0] * q[(3 * 0) + 0]) as float) + ((p[(3 * 0) + 1] * q[(3 * 1) + 0]) as float), ((p[(3 * 0) + 0] * q[(3 * 0) + 1]) as float) + ((p[(3 * 0) + 1] * q[(3 * 1) + 1]) as float), ((p[(3 * 0) + 0] * q[(3 * 0) + 2]) as float) + ((p[(3 * 0) + 1] * q[(3 * 1) + 2]) as float) + p[(3 * 0) + 2], ((p[(3 * 1) + 0] * q[(3 * 0) + 0]) as float) + ((p[(3 * 1) + 1] * q[(3 * 1) + 0]) as float), ((p[(3 * 1) + 0] * q[(3 * 0) + 1]) as float) + ((p[(3 * 1) + 1] * q[(3 * 1) + 1]) as float), ((p[(3 * 1) + 0] * q[(3 * 0) + 2]) as float) + ((p[(3 * 1) + 1] * q[(3 * 1) + 2]) as float) + p[(3 * 1) + 2] }
}

// transformRect returns a rectangle dr that contains sr transformed by s2d.
function transform_rect(s2d: &f64::Aff3, sr: &image::Rectangle) -> image::Rectangle {
    let mutable dr: image::Rectangle = image::Rectangle {}
    _ = dr
    let ps = ([image::Point; 4]) { image::Point { x: sr.min.x, y: sr.min.y }, image::Point { x: sr.max.x, y: sr.min.y }, image::Point { x: sr.min.x, y: sr.max.y }, image::Point { x: sr.max.x, y: sr.max.y } }
    for (i, p) in ps {
        let sxf = (p.x as float)
        let syf = (p.y as float)
        let mutable dx = (math::floor(((s2d[0] * sxf) as float) + ((s2d[1] * syf) as float) + s2d[2]) as integer)
        let mutable dy = (math::floor(((s2d[3] * sxf) as float) + ((s2d[4] * syf) as float) + s2d[5]) as integer)
        if i == 0 {
            dr = image::Rectangle { min: image::Point { x: dx + 0, y: dy + 0 }, max: image::Point { x: dx + 1, y: dy + 1 } }
            continue
        }
        if dr.min.x > dx {
            dr.min.x = dx
        }
        dx += 1
        if dr.max.x < dx {
            dr.max.x = dx
        }
        if dr.min.y > dy {
            dr.min.y = dy
        }
        dy += 1
        if dr.max.y < dy {
            dr.max.y = dy
        }
    }
    return dr
}

function clip_affected_dest_rect(adr: image::Rectangle, dst_mask: image::Image, dst_mask_p: image::Point) -> (image::Rectangle, image::Image) {
    if dst_mask == nil {
        return (adr, nil)
    }
    {
        let (r, ok) = try_as<image::Rectangle>(dst_mask)
        if ok {
            return (adr.intersect(r.sub(dst_mask_p)), nil)
        }
    }
    return (adr, dst_mask)
}

function transform_uniform(mutable dst: Image, dr: image::Rectangle, adr: image::Rectangle, d2s: &f64::Aff3, src: &image::Uniform, sr: image::Rectangle, bias: image::Point, op: Op) {
    when op is {
        OVER => {
            when dst is {
                &image::RGBA as dst_1 => {
                    let (pr, pg, pb, pa) = src.c.rgba()
                    let pa1 = (0xffff - pa) * 0x101
                    {
                        let mutable dy = (adr.min.y as int32)
                        while dy < (adr.max.y as int32) {
                            let dyf = ((dr.min.y + (dy as integer)) as float) + 0.5
                            let mutable d = dst_1.pix_offset(dr.min.x + adr.min.x, dr.min.y + (dy as integer))
                            {
                                let mutable dx = (adr.min.x as int32)
                                while dx < (adr.max.x as int32) {
                                    let dxf = ((dr.min.x + (dx as integer)) as float) + 0.5
                                    let sx0 = ((((d2s[0] * dxf) as float) + ((d2s[1] * dyf) as float) + d2s[2]) as integer) + bias.x
                                    let sy0 = ((((d2s[3] * dxf) as float) + ((d2s[4] * dyf) as float) + d2s[5]) as integer) + bias.y
                                    if not (image::Point { x: sx0, y: sy0 }).in(sr) {
                                        (dx, d) = (dx + 1, d + 4)
                                        continue
                                    }
                                    dst_1.pix[d + 0] = ((((((dst_1.pix[d + 0] as uint32) * pa1) / 0xffff) + pr) >> 8) as uint8)
                                    dst_1.pix[d + 1] = ((((((dst_1.pix[d + 1] as uint32) * pa1) / 0xffff) + pg) >> 8) as uint8)
                                    dst_1.pix[d + 2] = ((((((dst_1.pix[d + 2] as uint32) * pa1) / 0xffff) + pb) >> 8) as uint8)
                                    dst_1.pix[d + 3] = ((((((dst_1.pix[d + 3] as uint32) * pa1) / 0xffff) + pa) >> 8) as uint8)
                                    (dx, d) = (dx + 1, d + 4)
                                }
                            }
                            dy += 1
                        }
                    }
                }
                _ => {
                    let mutable dst_1 = dst
                    let (pr_1, pg_1, pb_1, pa_1) = src.c.rgba()
                    let pa1_1 = 0xffff - pa_1
                    let mutable dst_color_rgba64 = &color::RGBA64 {}
                    let dst_color = (dst_color_rgba64 as color::Color)
                    {
                        let mutable dy_1 = (adr.min.y as int32)
                        while dy_1 < (adr.max.y as int32) {
                            let dyf_1 = ((dr.min.y + (dy_1 as integer)) as float) + 0.5
                            {
                                let mutable dx_1 = (adr.min.x as int32)
                                while dx_1 < (adr.max.x as int32) {
                                    let dxf_1 = ((dr.min.x + (dx_1 as integer)) as float) + 0.5
                                    let sx0_1 = ((((d2s[0] * dxf_1) as float) + ((d2s[1] * dyf_1) as float) + d2s[2]) as integer) + bias.x
                                    let sy0_1 = ((((d2s[3] * dxf_1) as float) + ((d2s[4] * dyf_1) as float) + d2s[5]) as integer) + bias.y
                                    if not (image::Point { x: sx0_1, y: sy0_1 }).in(sr) {
                                        dx_1 += 1
                                        continue
                                    }
                                    let (qr, qg, qb, qa) = dst_1.at(dr.min.x + (dx_1 as integer), dr.min.y + (dy_1 as integer)).rgba()
                                    dst_color_rgba64.r = ((((qr * pa1_1) / 0xffff) + pr_1) as uint16)
                                    dst_color_rgba64.g = ((((qg * pa1_1) / 0xffff) + pg_1) as uint16)
                                    dst_color_rgba64.b = ((((qb * pa1_1) / 0xffff) + pb_1) as uint16)
                                    dst_color_rgba64.a = ((((qa * pa1_1) / 0xffff) + pa_1) as uint16)
                                    dst_1.set(dr.min.x + (dx_1 as integer), dr.min.y + (dy_1 as integer), dst_color)
                                    dx_1 += 1
                                }
                            }
                            dy_1 += 1
                        }
                    }
                }
            }
        }
        SRC => {
            when dst is {
                &image::RGBA as dst_2 => {
                    let (pr_2, pg_2, pb_2, pa_2) = src.c.rgba()
                    let pr8 = ((pr_2 >> 8) as uint8)
                    let pg8 = ((pg_2 >> 8) as uint8)
                    let pb8 = ((pb_2 >> 8) as uint8)
                    let pa8 = ((pa_2 >> 8) as uint8)
                    {
                        let mutable dy_2 = (adr.min.y as int32)
                        while dy_2 < (adr.max.y as int32) {
                            let dyf_2 = ((dr.min.y + (dy_2 as integer)) as float) + 0.5
                            let mutable d_1 = dst_2.pix_offset(dr.min.x + adr.min.x, dr.min.y + (dy_2 as integer))
                            {
                                let mutable dx_2 = (adr.min.x as int32)
                                while dx_2 < (adr.max.x as int32) {
                                    let dxf_2 = ((dr.min.x + (dx_2 as integer)) as float) + 0.5
                                    let sx0_2 = ((((d2s[0] * dxf_2) as float) + ((d2s[1] * dyf_2) as float) + d2s[2]) as integer) + bias.x
                                    let sy0_2 = ((((d2s[3] * dxf_2) as float) + ((d2s[4] * dyf_2) as float) + d2s[5]) as integer) + bias.y
                                    if not (image::Point { x: sx0_2, y: sy0_2 }).in(sr) {
                                        (dx_2, d_1) = (dx_2 + 1, d_1 + 4)
                                        continue
                                    }
                                    dst_2.pix[d_1 + 0] = pr8
                                    dst_2.pix[d_1 + 1] = pg8
                                    dst_2.pix[d_1 + 2] = pb8
                                    dst_2.pix[d_1 + 3] = pa8
                                    (dx_2, d_1) = (dx_2 + 1, d_1 + 4)
                                }
                            }
                            dy_2 += 1
                        }
                    }
                }
                _ => {
                    let mutable dst_2 = dst
                    let (pr_3, pg_3, pb_3, pa_3) = src.c.rgba()
                    let mutable dst_color_rgba64_1 = &color::RGBA64 { r: (pr_3 as uint16), g: (pg_3 as uint16), b: (pb_3 as uint16), a: (pa_3 as uint16) }
                    let dst_color_1 = (dst_color_rgba64_1 as color::Color)
                    {
                        let mutable dy_3 = (adr.min.y as int32)
                        while dy_3 < (adr.max.y as int32) {
                            let dyf_3 = ((dr.min.y + (dy_3 as integer)) as float) + 0.5
                            {
                                let mutable dx_3 = (adr.min.x as int32)
                                while dx_3 < (adr.max.x as int32) {
                                    let dxf_3 = ((dr.min.x + (dx_3 as integer)) as float) + 0.5
                                    let sx0_3 = ((((d2s[0] * dxf_3) as float) + ((d2s[1] * dyf_3) as float) + d2s[2]) as integer) + bias.x
                                    let sy0_3 = ((((d2s[3] * dxf_3) as float) + ((d2s[4] * dyf_3) as float) + d2s[5]) as integer) + bias.y
                                    if not (image::Point { x: sx0_3, y: sy0_3 }).in(sr) {
                                        dx_3 += 1
                                        continue
                                    }
                                    dst_2.set(dr.min.x + (dx_3 as integer), dr.min.y + (dy_3 as integer), dst_color_1)
                                    dx_3 += 1
                                }
                            }
                            dy_3 += 1
                        }
                    }
                }
            }
        }
    }
}

function opaque(m: image::Image) -> boolean {
    let (o, ok) = try_as<interface { function opaque() -> boolean }>(m)
    return ok and o.opaque()
}
