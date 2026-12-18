// Copyright 2014 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

module vp8l

// nTiles returns the number of tiles needed to cover size pixels, where each
// tile's side is 1<<bits pixels long.
function n_tiles(size: int32, bits: uint32) -> int32 {
    return ((size + (1 << bits)) - 1) >> bits
}

const TRANSFORM_TYPE_PREDICTOR = 0
const TRANSFORM_TYPE_CROSS_COLOR = 1
const TRANSFORM_TYPE_SUBTRACT_GREEN = 2
const TRANSFORM_TYPE_COLOR_INDEXING = 3
const N_TRANSFORM_TYPES = 4

// transform holds the parameters for an invertible transform.
struct Transform {
    transform_type: uint32,
    old_width: int32,
    bits: uint32,
    pix: [byte],
}

let inverse_transforms = ([(&Transform, [byte], int32) -> [byte]; N_TRANSFORM_TYPES]) { TRANSFORM_TYPE_PREDICTOR: inverse_predictor, TRANSFORM_TYPE_CROSS_COLOR: inverse_cross_color, TRANSFORM_TYPE_SUBTRACT_GREEN: inverse_subtract_green, TRANSFORM_TYPE_COLOR_INDEXING: inverse_color_indexing }

function inverse_predictor(t: &Transform, mutable pix: [byte], h: int32) -> [byte] {
    if (t.old_width == 0) or (h == 0) {
        return pix
    }
    pix[3] += 0xff
    let (mutable p, mask) = ((4 as int32), ((1 as int32) << t.bits) - 1)
    {
        let mutable x = (1 as int32)
        while x < t.old_width {
            pix[p + 0] += pix[p - 4]
            pix[p + 1] += pix[p - 3]
            pix[p + 2] += pix[p - 2]
            pix[p + 3] += pix[p - 1]
            p += 4
            x += 1
        }
    }
    let (mutable top, tiles_per_row) = (0, n_tiles(t.old_width, t.bits))
    {
        let mutable y = (1 as int32)
        while y < h {
            pix[p + 0] += pix[top + 0]
            pix[p + 1] += pix[top + 1]
            pix[p + 2] += pix[top + 2]
            pix[p + 3] += pix[top + 3]
            (p, top) = (p + 4, top + 4)
            let mutable q = 4 * (y >> t.bits) * tiles_per_row
            let mutable predictor_mode = t.pix[q + 1] & 0x0f
            q += 4
            {
                let mutable x_1 = (1 as int32)
                while x_1 < t.old_width {
                    if (x_1 & mask) == 0 {
                        predictor_mode = t.pix[q + 1] & 0x0f
                        q += 4
                    }
                    when predictor_mode is {
                        0 => {
                            pix[p + 3] += 0xff
                        }
                        1 => {
                            pix[p + 0] += pix[p - 4]
                            pix[p + 1] += pix[p - 3]
                            pix[p + 2] += pix[p - 2]
                            pix[p + 3] += pix[p - 1]
                        }
                        2 => {
                            pix[p + 0] += pix[top + 0]
                            pix[p + 1] += pix[top + 1]
                            pix[p + 2] += pix[top + 2]
                            pix[p + 3] += pix[top + 3]
                        }
                        3 => {
                            pix[p + 0] += pix[top + 4]
                            pix[p + 1] += pix[top + 5]
                            pix[p + 2] += pix[top + 6]
                            pix[p + 3] += pix[top + 7]
                        }
                        4 => {
                            pix[p + 0] += pix[top - 4]
                            pix[p + 1] += pix[top - 3]
                            pix[p + 2] += pix[top - 2]
                            pix[p + 3] += pix[top - 1]
                        }
                        5 => {
                            pix[p + 0] += avg2(avg2(pix[p - 4], pix[top + 4]), pix[top + 0])
                            pix[p + 1] += avg2(avg2(pix[p - 3], pix[top + 5]), pix[top + 1])
                            pix[p + 2] += avg2(avg2(pix[p - 2], pix[top + 6]), pix[top + 2])
                            pix[p + 3] += avg2(avg2(pix[p - 1], pix[top + 7]), pix[top + 3])
                        }
                        6 => {
                            pix[p + 0] += avg2(pix[p - 4], pix[top - 4])
                            pix[p + 1] += avg2(pix[p - 3], pix[top - 3])
                            pix[p + 2] += avg2(pix[p - 2], pix[top - 2])
                            pix[p + 3] += avg2(pix[p - 1], pix[top - 1])
                        }
                        7 => {
                            pix[p + 0] += avg2(pix[p - 4], pix[top + 0])
                            pix[p + 1] += avg2(pix[p - 3], pix[top + 1])
                            pix[p + 2] += avg2(pix[p - 2], pix[top + 2])
                            pix[p + 3] += avg2(pix[p - 1], pix[top + 3])
                        }
                        8 => {
                            pix[p + 0] += avg2(pix[top - 4], pix[top + 0])
                            pix[p + 1] += avg2(pix[top - 3], pix[top + 1])
                            pix[p + 2] += avg2(pix[top - 2], pix[top + 2])
                            pix[p + 3] += avg2(pix[top - 1], pix[top + 3])
                        }
                        9 => {
                            pix[p + 0] += avg2(pix[top + 0], pix[top + 4])
                            pix[p + 1] += avg2(pix[top + 1], pix[top + 5])
                            pix[p + 2] += avg2(pix[top + 2], pix[top + 6])
                            pix[p + 3] += avg2(pix[top + 3], pix[top + 7])
                        }
                        10 => {
                            pix[p + 0] += avg2(avg2(pix[p - 4], pix[top - 4]), avg2(pix[top + 0], pix[top + 4]))
                            pix[p + 1] += avg2(avg2(pix[p - 3], pix[top - 3]), avg2(pix[top + 1], pix[top + 5]))
                            pix[p + 2] += avg2(avg2(pix[p - 2], pix[top - 2]), avg2(pix[top + 2], pix[top + 6]))
                            pix[p + 3] += avg2(avg2(pix[p - 1], pix[top - 1]), avg2(pix[top + 3], pix[top + 7]))
                        }
                        11 => {
                            let l0 = (pix[p - 4] as int32)
                            let l1 = (pix[p - 3] as int32)
                            let l2 = (pix[p - 2] as int32)
                            let l3 = (pix[p - 1] as int32)
                            let c0 = (pix[top - 4] as int32)
                            let c1 = (pix[top - 3] as int32)
                            let c2 = (pix[top - 2] as int32)
                            let c3 = (pix[top - 1] as int32)
                            let t0 = (pix[top + 0] as int32)
                            let t1 = (pix[top + 1] as int32)
                            let t2 = (pix[top + 2] as int32)
                            let t3 = (pix[top + 3] as int32)
                            let l = abs(c0 - t0) + abs(c1 - t1) + abs(c2 - t2) + abs(c3 - t3)
                            let t_1 = abs(c0 - l0) + abs(c1 - l1) + abs(c2 - l2) + abs(c3 - l3)
                            if l < t_1 {
                                pix[p + 0] += (l0 as uint8)
                                pix[p + 1] += (l1 as uint8)
                                pix[p + 2] += (l2 as uint8)
                                pix[p + 3] += (l3 as uint8)
                            } else {
                                pix[p + 0] += (t0 as uint8)
                                pix[p + 1] += (t1 as uint8)
                                pix[p + 2] += (t2 as uint8)
                                pix[p + 3] += (t3 as uint8)
                            }
                        }
                        12 => {
                            pix[p + 0] += clamp_add_subtract_full(pix[p - 4], pix[top + 0], pix[top - 4])
                            pix[p + 1] += clamp_add_subtract_full(pix[p - 3], pix[top + 1], pix[top - 3])
                            pix[p + 2] += clamp_add_subtract_full(pix[p - 2], pix[top + 2], pix[top - 2])
                            pix[p + 3] += clamp_add_subtract_full(pix[p - 1], pix[top + 3], pix[top - 1])
                        }
                        13 => {
                            pix[p + 0] += clamp_add_subtract_half(avg2(pix[p - 4], pix[top + 0]), pix[top - 4])
                            pix[p + 1] += clamp_add_subtract_half(avg2(pix[p - 3], pix[top + 1]), pix[top - 3])
                            pix[p + 2] += clamp_add_subtract_half(avg2(pix[p - 2], pix[top + 2]), pix[top - 2])
                            pix[p + 3] += clamp_add_subtract_half(avg2(pix[p - 1], pix[top + 3]), pix[top - 1])
                        }
                    }
                    (p, top) = (p + 4, top + 4)
                    x_1 += 1
                }
            }
            y += 1
        }
    }
    return pix
}

function inverse_cross_color(t: &Transform, mutable pix: [byte], h: int32) -> [byte] {
    let mutable green_to_red: int32 = 0
    let mutable green_to_blue: int32 = 0
    let mutable red_to_blue: int32 = 0
    let (mutable p, mask, tiles_per_row) = ((0 as int32), ((1 as int32) << t.bits) - 1, n_tiles(t.old_width, t.bits))
    {
        let mutable y = (0 as int32)
        while y < h {
            let mutable q = 4 * (y >> t.bits) * tiles_per_row
            {
                let mutable x = (0 as int32)
                while x < t.old_width {
                    if (x & mask) == 0 {
                        red_to_blue = ((t.pix[q + 0] as int8) as int32)
                        green_to_blue = ((t.pix[q + 1] as int8) as int32)
                        green_to_red = ((t.pix[q + 2] as int8) as int32)
                        q += 4
                    }
                    let mutable red = pix[p + 0]
                    let green = pix[p + 1]
                    let mutable blue = pix[p + 2]
                    red += ((((green_to_red * ((green as int8) as int32)) as uint32) >> 5) as uint8)
                    blue += ((((green_to_blue * ((green as int8) as int32)) as uint32) >> 5) as uint8)
                    blue += ((((red_to_blue * ((red as int8) as int32)) as uint32) >> 5) as uint8)
                    pix[p + 0] = red
                    pix[p + 2] = blue
                    p += 4
                    x += 1
                }
            }
            y += 1
        }
    }
    return pix
}

function inverse_subtract_green(t: &Transform, mutable pix: [byte], h: int32) -> [byte] {
    {
        let mutable p = 0
        while p < pix.length() {
            let green = pix[p + 1]
            pix[p + 0] += green
            pix[p + 2] += green
            p += 4
        }
    }
    return pix
}

function inverse_color_indexing(t: &Transform, mutable pix: [byte], h: int32) -> [byte] {
    if t.bits == 0 {
        {
            let mutable p = 0
            while p < pix.length() {
                let i = 4 * (pix[p + 1] as uint32)
                pix[p + 0] = t.pix[i + 0]
                pix[p + 1] = t.pix[i + 1]
                pix[p + 2] = t.pix[i + 2]
                pix[p + 3] = t.pix[i + 3]
                p += 4
            }
        }
        return pix
    }
    let (mutable v_mask, mutable x_mask, bits_per_pixel) = ((0 as uint32), (0 as int32), ((8 >> t.bits) as uint32))
    when t.bits is {
        1 => {
            (v_mask, x_mask) = (0x0f, 0x01)
        }
        2 => {
            (v_mask, x_mask) = (0x03, 0x03)
        }
        3 => {
            (v_mask, x_mask) = (0x01, 0x07)
        }
    }
    let (mutable d, mutable p_1, mutable v, mutable dst) = (0, 0, (0 as uint32), ([byte])::with_length(4 * t.old_width * h))
    {
        let mutable y = (0 as int32)
        while y < h {
            {
                let mutable x = (0 as int32)
                while x < t.old_width {
                    if (x & x_mask) == 0 {
                        v = (pix[p_1 + 1] as uint32)
                        p_1 += 4
                    }
                    let i_1 = 4 * (v & v_mask)
                    dst[d + 0] = t.pix[i_1 + 0]
                    dst[d + 1] = t.pix[i_1 + 1]
                    dst[d + 2] = t.pix[i_1 + 2]
                    dst[d + 3] = t.pix[i_1 + 3]
                    d += 4
                    v >>= bits_per_pixel
                    x += 1
                }
            }
            y += 1
        }
    }
    return dst
}

function abs(x: int32) -> int32 {
    if x < 0 {
        return -x
    }
    return x
}

function avg2(a: uint8, b: uint8) -> uint8 {
    return ((((a as int32) + (b as int32)) / 2) as uint8)
}

function clamp_add_subtract_full(a: uint8, b: uint8, c: uint8) -> uint8 {
    let x = ((a as int32) + (b as int32)) - (c as int32)
    if x < 0 {
        return 0
    }
    if x > 255 {
        return 255
    }
    return (x as uint8)
}

function clamp_add_subtract_half(a: uint8, b: uint8) -> uint8 {
    let x = (a as int32) + (((a as int32) - (b as int32)) / 2)
    if x < 0 {
        return 0
    }
    if x > 255 {
        return 255
    }
    return (x as uint8)
}
