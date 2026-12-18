// Copyright 2016 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

module vector

// ϕ is the number of binary digits after the fixed point.
//
// For example, if ϕ == 10 (and int1ϕ is based on the int32 type) then we
// are using 22.10 fixed point math.
//
// When changing this number, also change the assembly code (search for ϕ
// in the .s files).
const Φ = 9
const FX_ONE: Int1ϕ = 1 << Φ
const FX_ONE_AND_A_HALF: Int1ϕ = (1 << Φ) + (1 << (Φ - 1))
const FX_ONE_MINUS_IOTA: Int1ϕ = (1 << Φ) - 1

// int1ϕ is a signed fixed-point number with 1*ϕ binary digits after the fixed
// point.
type Int1ϕ = int32

// int2ϕ is a signed fixed-point number with 2*ϕ binary digits after the fixed
// point.
//
// The Rasterizer's bufU32 field, nominally of type []uint32 (since that slice
// is also used by other code), can be thought of as a []int2ϕ during the
// fixedLineTo method. Lines of code that are actually like:
//
//	buf[i] += uint32(etc) // buf has type []uint32.
//
// can be thought of as
//
//	buf[i] += int2ϕ(etc)  // buf has type []int2ϕ.
type Int2ϕ = int32

function fixed_floor(x: Int1ϕ) -> int32 {
    return ((x >> Φ) as int32)
}

function fixed_ceil(x: Int1ϕ) -> int32 {
    return (((x + FX_ONE_MINUS_IOTA) >> Φ) as int32)
}

function (mutable z: &Rasterizer).fixed_line_to(mutable bx: float32, mutable by: float32) {
    let (mutable ax, mutable ay) = (z.pen_x, z.pen_y)
    (z.pen_x, z.pen_y) = (bx, by)
    let mutable dir = (1 as Int1ϕ)
    if ay > by {
        (dir, ax, ay, bx, by) = (-1, bx, by, ax, ay)
    }
    if (by - ay) <= 0.000001 {
        return
    }
    let dxdy = (bx - ax) / (by - ay)
    let ay_ϕ = ((ay * (FX_ONE as float32)) as Int1ϕ)
    let by_ϕ = ((by * (FX_ONE as float32)) as Int1ϕ)
    let mutable x = ((ax * (FX_ONE as float32)) as Int1ϕ)
    let mutable y = fixed_floor(ay_ϕ)
    let mutable y_max = fixed_ceil(by_ϕ)
    if y_max > (z.size_field.y as int32) {
        y_max = (z.size_field.y as int32)
    }
    let width = (z.size_field.x as int32)
    while y < y_max {
        let dy = min(((y + 1) as Int1ϕ) << Φ, by_ϕ) - max((y as Int1ϕ) << Φ, ay_ϕ)
        let x_next = x + (((dy as float32) * dxdy) as Int1ϕ)
        if y < 0 {
            x = x_next
            y += 1
            continue
        }
        let mutable buf = z.buf_u32[y * width..]
        let d = dy * dir
        let (mutable x0, mutable x1) = (x, x_next)
        if x > x_next {
            (x0, x1) = (x1, x0)
        }
        let x0i = fixed_floor(x0)
        let x0_floor = (x0i as Int1ϕ) << Φ
        let x1i = fixed_ceil(x1)
        let x1_ceil = (x1i as Int1ϕ) << Φ
        if x1i <= (x0i + 1) {
            let xmf = ((x + x_next) >> 1) - x0_floor
            {
                let i = clamp(x0i + 0, width)
                if i < (buf.length() as uint) {
                    buf[i] += ((d * (FX_ONE - xmf)) as uint32)
                }
            }
            {
                let i_1 = clamp(x0i + 1, width)
                if i_1 < (buf.length() as uint) {
                    buf[i_1] += ((d * xmf) as uint32)
                }
            }
        } else {
            let one_over_s = x1 - x0
            let two_over_s = 2 * one_over_s
            let x0f = x0 - x0_floor
            let one_minus_x0f = FX_ONE - x0f
            let one_minus_x0f_squared = one_minus_x0f * one_minus_x0f
            let x1f = (x1 - x1_ceil) + FX_ONE
            let x1f_squared = x1f * x1f
            {
                let i_2 = clamp(x0i, width)
                if i_2 < (buf.length() as uint) {
                    let mutable d_1 = one_minus_x0f_squared
                    d_1 *= d
                    d_1 /= two_over_s
                    buf[i_2] += (d_1 as uint32)
                }
            }
            if x1i == (x0i + 2) {
                {
                    let i_3 = clamp(x0i + 1, width)
                    if i_3 < (buf.length() as uint) {
                        let mutable d_2 = (two_over_s << Φ) - one_minus_x0f_squared - x1f_squared
                        d_2 *= d
                        d_2 /= two_over_s
                        buf[i_3] += (d_2 as uint32)
                    }
                }
            } else {
                {
                    let i_4 = clamp(x0i + 1, width)
                    if i_4 < (buf.length() as uint) {
                        let mutable d_3 = ((FX_ONE_AND_A_HALF - x0f) << (Φ + 1)) - one_minus_x0f_squared
                        d_3 *= d
                        d_3 /= two_over_s
                        buf[i_4] += (d_3 as uint32)
                    }
                }
                let d_times_s = (((d << (2 * Φ)) / one_over_s) as uint32)
                {
                    let mutable xi = x0i + 2
                    while xi < (x1i - 1) {
                        {
                            let i_5 = clamp(xi, width)
                            if i_5 < (buf.length() as uint) {
                                buf[i_5] += d_times_s
                            }
                        }
                        xi += 1
                    }
                }
                {
                    let i_6 = clamp(x1i - 1, width)
                    if i_6 < (buf.length() as uint) {
                        const C = (1 << (Φ + 2)) - (FX_ONE_AND_A_HALF << 1)
                        let mutable d_4 = (x1f << 1) + C
                        d_4 <<= Φ
                        d_4 -= x1f_squared
                        d_4 *= d
                        d_4 /= two_over_s
                        buf[i_6] += (d_4 as uint32)
                    }
                }
            }
            {
                let i_7 = clamp(x1i, width)
                if i_7 < (buf.length() as uint) {
                    let mutable d_5 = x1f_squared
                    d_5 *= d
                    d_5 /= two_over_s
                    buf[i_7] += (d_5 as uint32)
                }
            }
        }
        x = x_next
        y += 1
    }
}

function fixed_accumulate_op_over(mutable dst: [uint8], src: [uint32]) {
    if dst.length() < src.length() {
        return
    }
    let mutable acc = (0 as Int2ϕ)
    for (i, v) in src {
        acc += (v as Int2ϕ)
        let mutable a = acc
        if a < 0 {
            a = -a
        }
        a >>= (2 * Φ) - 16
        if a > 0xffff {
            a = 0xffff
        }
        let dst_a = (dst[i] as uint32) * 0x101
        let mask_a = (a as uint32)
        let out_a = ((dst_a * (0xffff - mask_a)) / 0xffff) + mask_a
        dst[i] = ((out_a >> 8) as uint8)
    }
}

function fixed_accumulate_op_src(mutable dst: [uint8], src: [uint32]) {
    if dst.length() < src.length() {
        return
    }
    let mutable acc = (0 as Int2ϕ)
    for (i, v) in src {
        acc += (v as Int2ϕ)
        let mutable a = acc
        if a < 0 {
            a = -a
        }
        a >>= (2 * Φ) - 8
        if a > 0xff {
            a = 0xff
        }
        dst[i] = (a as uint8)
    }
}

function fixed_accumulate_mask(mutable buf: [uint32]) {
    let mutable acc = (0 as Int2ϕ)
    for (i, v) in buf {
        acc += (v as Int2ϕ)
        let mutable a = acc
        if a < 0 {
            a = -a
        }
        a >>= (2 * Φ) - 16
        if a > 0xffff {
            a = 0xffff
        }
        buf[i] = (a as uint32)
    }
}
