// Copyright 2016 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

module vector

import math

function floating_floor(x: float32) -> int32 {
    return (math::floor((x as float)) as int32)
}

function floating_ceil(x: float32) -> int32 {
    return (math::ceil((x as float)) as int32)
}

function (mutable z: &Rasterizer).floating_line_to(mutable bx: float32, mutable by: float32) {
    let (mutable ax, mutable ay) = (z.pen_x, z.pen_y)
    (z.pen_x, z.pen_y) = (bx, by)
    let mutable dir = (1 as float32)
    if ay > by {
        (dir, ax, ay, bx, by) = (-1, bx, by, ax, ay)
    }
    if (by - ay) <= 0.000001 {
        return
    }
    let dxdy = (bx - ax) / (by - ay)
    let mutable x = ax
    let mutable y = floating_floor(ay)
    let mutable y_max = floating_ceil(by)
    if y_max > (z.size_field.y as int32) {
        y_max = (z.size_field.y as int32)
    }
    let width = (z.size_field.x as int32)
    while y < y_max {
        let dy = min(((y + 1) as float32), by) - max((y as float32), ay)
        let x_next = x + ((dy * dxdy) as float32)
        if y < 0 {
            x = x_next
            y += 1
            continue
        }
        let mutable buf = z.buf_f32[y * width..]
        let d = ((dy * dir) as float32)
        let (mutable x0, mutable x1) = (x, x_next)
        if x > x_next {
            (x0, x1) = (x1, x0)
        }
        let x0i = floating_floor(x0)
        let x0_floor = (x0i as float32)
        let x1i = floating_ceil(x1)
        let x1_ceil = (x1i as float32)
        if x1i <= (x0i + 1) {
            let xmf = ((0.5 * (x + x_next)) as float32) - x0_floor
            {
                let i = clamp(x0i + 0, width)
                if i < (buf.length() as uint) {
                    buf[i] += d - ((d * xmf) as float32)
                }
            }
            {
                let i_1 = clamp(x0i + 1, width)
                if i_1 < (buf.length() as uint) {
                    buf[i_1] += ((d * xmf) as float32)
                }
            }
        } else {
            let s = 1 / (x1 - x0)
            let x0f = x0 - x0_floor
            let one_minus_x0f = 1 - x0f
            let a0 = ((0.5 * s * one_minus_x0f * one_minus_x0f) as float32)
            let x1f = (x1 - x1_ceil) + 1
            let am = ((0.5 * s * x1f * x1f) as float32)
            {
                let i_2 = clamp(x0i, width)
                if i_2 < (buf.length() as uint) {
                    buf[i_2] += ((d * a0) as float32)
                }
            }
            if x1i == (x0i + 2) {
                {
                    let i_3 = clamp(x0i + 1, width)
                    if i_3 < (buf.length() as uint) {
                        buf[i_3] += ((d * (1 - a0 - am)) as float32)
                    }
                }
            } else {
                let a1 = ((s * (1.5 - x0f)) as float32)
                {
                    let i_4 = clamp(x0i + 1, width)
                    if i_4 < (buf.length() as uint) {
                        buf[i_4] += ((d * (a1 - a0)) as float32)
                    }
                }
                let d_times_s = ((d * s) as float32)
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
                let a2 = a1 + ((s * ((x1i - x0i - 3) as float32)) as float32)
                {
                    let i_6 = clamp(x1i - 1, width)
                    if i_6 < (buf.length() as uint) {
                        buf[i_6] += ((d * (1 - a2 - am)) as float32)
                    }
                }
            }
            {
                let i_7 = clamp(x1i, width)
                if i_7 < (buf.length() as uint) {
                    buf[i_7] += ((d * am) as float32)
                }
            }
        }
        x = x_next
        y += 1
    }
}

// almost256 scales a floating point value in the range [0, 1] to a uint8
// value in the range [0x00, 0xff].
//
// 255 is too small. Floating point math accumulates rounding errors, so a
// fully covered src value that would in ideal math be float32(1) might be
// float32(1-ε), and uint8(255 * (1-ε)) would be 0xfe instead of 0xff. The
// uint8 conversion rounds to zero, not to nearest.
//
// 256 is too big. If we multiplied by 256, below, then a fully covered src
// value of float32(1) would translate to uint8(256 * 1), which can be 0x00
// instead of the maximal value 0xff.
//
// math.Float32bits(almost256) is 0x437fffff.
const ALMOST256 = 255.99998
// almost65536 scales a floating point value in the range [0, 1] to a
// uint16 value in the range [0x0000, 0xffff].
//
// math.Float32bits(almost65536) is 0x477fffff.
const ALMOST65536 = ALMOST256 * 256

function floating_accumulate_op_over(mutable dst: [uint8], src: [float32]) {
    if dst.length() < src.length() {
        return
    }
    let mutable acc = (0 as float32)
    for (i, v) in src {
        acc += v
        let mutable a = acc
        if a < 0 {
            a = -a
        }
        if a > 1 {
            a = 1
        }
        let dst_a = (dst[i] as uint32) * 0x101
        let mask_a = ((ALMOST65536 * a) as uint32)
        let out_a = ((dst_a * (0xffff - mask_a)) / 0xffff) + mask_a
        dst[i] = ((out_a >> 8) as uint8)
    }
}

function floating_accumulate_op_src(mutable dst: [uint8], src: [float32]) {
    if dst.length() < src.length() {
        return
    }
    let mutable acc = (0 as float32)
    for (i, v) in src {
        acc += v
        let mutable a = acc
        if a < 0 {
            a = -a
        }
        if a > 1 {
            a = 1
        }
        dst[i] = ((ALMOST256 * a) as uint8)
    }
}

function floating_accumulate_mask(mutable dst: [uint32], src: [float32]) {
    if dst.length() < src.length() {
        return
    }
    let mutable acc = (0 as float32)
    for (i, v) in src {
        acc += v
        let mutable a = acc
        if a < 0 {
            a = -a
        }
        if a > 1 {
            a = 1
        }
        dst[i] = ((ALMOST65536 * a) as uint32)
    }
}
