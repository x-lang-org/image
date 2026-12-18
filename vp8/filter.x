// Copyright 2014 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

module vp8

// filter2 modifies a 2-pixel wide or 2-pixel high band along an edge.
function filter2(mutable pix: [byte], level: integer, mutable index: integer, i_step: integer, j_step: integer) {
    {
        let mutable n = 16
        while n > 0 {
            let p1 = (pix[index - (2 * j_step)] as integer)
            let p0 = (pix[index - (1 * j_step)] as integer)
            let q0 = (pix[index + (0 * j_step)] as integer)
            let q1 = (pix[index + (1 * j_step)] as integer)
            if ((abs(p0 - q0) << 1) + (abs(p1 - q1) >> 1)) > level {
                (n, index) = (n - 1, index + i_step)
                continue
            }
            let a = (3 * (q0 - p0)) + clamp127(p1 - q1)
            let a1 = clamp15((a + 4) >> 3)
            let a2 = clamp15((a + 3) >> 3)
            pix[index - (1 * j_step)] = clamp255(p0 + a2)
            pix[index + (0 * j_step)] = clamp255(q0 - a1)
            (n, index) = (n - 1, index + i_step)
        }
    }
}

// filter246 modifies a 2-, 4- or 6-pixel wide or high band along an edge.
function filter246(mutable pix: [byte], mutable n: integer, level: integer, ilevel: integer, hlevel: integer, mutable index: integer, i_step: integer, j_step: integer, four_not_six: boolean) {
    while n > 0 {
        let p3 = (pix[index - (4 * j_step)] as integer)
        let p2 = (pix[index - (3 * j_step)] as integer)
        let p1 = (pix[index - (2 * j_step)] as integer)
        let p0 = (pix[index - (1 * j_step)] as integer)
        let q0 = (pix[index + (0 * j_step)] as integer)
        let q1 = (pix[index + (1 * j_step)] as integer)
        let q2 = (pix[index + (2 * j_step)] as integer)
        let q3 = (pix[index + (3 * j_step)] as integer)
        if ((abs(p0 - q0) << 1) + (abs(p1 - q1) >> 1)) > level {
            (n, index) = (n - 1, index + i_step)
            continue
        }
        if (abs(p3 - p2) > ilevel) or (abs(p2 - p1) > ilevel) or (abs(p1 - p0) > ilevel) or (abs(q1 - q0) > ilevel) or (abs(q2 - q1) > ilevel) or (abs(q3 - q2) > ilevel) {
            (n, index) = (n - 1, index + i_step)
            continue
        }
        if (abs(p1 - p0) > hlevel) or (abs(q1 - q0) > hlevel) {
            let a = (3 * (q0 - p0)) + clamp127(p1 - q1)
            let a1 = clamp15((a + 4) >> 3)
            let a2 = clamp15((a + 3) >> 3)
            pix[index - (1 * j_step)] = clamp255(p0 + a2)
            pix[index + (0 * j_step)] = clamp255(q0 - a1)
        } else if four_not_six {
            let a_1 = 3 * (q0 - p0)
            let a1_1 = clamp15((a_1 + 4) >> 3)
            let a2_1 = clamp15((a_1 + 3) >> 3)
            let a3 = (a1_1 + 1) >> 1
            pix[index - (2 * j_step)] = clamp255(p1 + a3)
            pix[index - (1 * j_step)] = clamp255(p0 + a2_1)
            pix[index + (0 * j_step)] = clamp255(q0 - a1_1)
            pix[index + (1 * j_step)] = clamp255(q1 - a3)
        } else {
            let a_2 = clamp127((3 * (q0 - p0)) + clamp127(p1 - q1))
            let a1_2 = ((27 * a_2) + 63) >> 7
            let a2_2 = ((18 * a_2) + 63) >> 7
            let a3_1 = ((9 * a_2) + 63) >> 7
            pix[index - (3 * j_step)] = clamp255(p2 + a3_1)
            pix[index - (2 * j_step)] = clamp255(p1 + a2_2)
            pix[index - (1 * j_step)] = clamp255(p0 + a1_2)
            pix[index + (0 * j_step)] = clamp255(q0 - a1_2)
            pix[index + (1 * j_step)] = clamp255(q1 - a2_2)
            pix[index + (2 * j_step)] = clamp255(q2 - a3_1)
        }
        (n, index) = (n - 1, index + i_step)
    }
}

// simpleFilter implements the simple filter, as specified in section 15.2.
function (d: &Decoder).simple_filter() {
    {
        let mutable mby = 0
        while mby < d.mbh {
            {
                let mutable mbx = 0
                while mbx < d.mbw {
                    let f = d.per_mb_filter_params[(d.mbw * mby) + mbx]
                    if f.level == 0 {
                        mbx += 1
                        continue
                    }
                    let l = (f.level as integer)
                    let y_index = ((mby * d.img.y_stride) + mbx) * 16
                    if mbx > 0 {
                        filter2(d.img.y, l + 4, y_index, d.img.y_stride, 1)
                    }
                    if f.inner {
                        filter2(d.img.y, l, y_index + 0x4, d.img.y_stride, 1)
                        filter2(d.img.y, l, y_index + 0x8, d.img.y_stride, 1)
                        filter2(d.img.y, l, y_index + 0xc, d.img.y_stride, 1)
                    }
                    if mby > 0 {
                        filter2(d.img.y, l + 4, y_index, 1, d.img.y_stride)
                    }
                    if f.inner {
                        filter2(d.img.y, l, y_index + (d.img.y_stride * 0x4), 1, d.img.y_stride)
                        filter2(d.img.y, l, y_index + (d.img.y_stride * 0x8), 1, d.img.y_stride)
                        filter2(d.img.y, l, y_index + (d.img.y_stride * 0xc), 1, d.img.y_stride)
                    }
                    mbx += 1
                }
            }
            mby += 1
        }
    }
}

// normalFilter implements the normal filter, as specified in section 15.3.
function (d: &Decoder).normal_filter() {
    {
        let mutable mby = 0
        while mby < d.mbh {
            {
                let mutable mbx = 0
                while mbx < d.mbw {
                    let f = d.per_mb_filter_params[(d.mbw * mby) + mbx]
                    if f.level == 0 {
                        mbx += 1
                        continue
                    }
                    let (l, il, hl) = ((f.level as integer), (f.ilevel as integer), (f.hlevel as integer))
                    let y_index = ((mby * d.img.y_stride) + mbx) * 16
                    let c_index = ((mby * d.img.c_stride) + mbx) * 8
                    if mbx > 0 {
                        filter246(d.img.y, 16, l + 4, il, hl, y_index, d.img.y_stride, 1, false)
                        filter246(d.img.cb, 8, l + 4, il, hl, c_index, d.img.c_stride, 1, false)
                        filter246(d.img.cr, 8, l + 4, il, hl, c_index, d.img.c_stride, 1, false)
                    }
                    if f.inner {
                        filter246(d.img.y, 16, l, il, hl, y_index + 0x4, d.img.y_stride, 1, true)
                        filter246(d.img.y, 16, l, il, hl, y_index + 0x8, d.img.y_stride, 1, true)
                        filter246(d.img.y, 16, l, il, hl, y_index + 0xc, d.img.y_stride, 1, true)
                        filter246(d.img.cb, 8, l, il, hl, c_index + 0x4, d.img.c_stride, 1, true)
                        filter246(d.img.cr, 8, l, il, hl, c_index + 0x4, d.img.c_stride, 1, true)
                    }
                    if mby > 0 {
                        filter246(d.img.y, 16, l + 4, il, hl, y_index, 1, d.img.y_stride, false)
                        filter246(d.img.cb, 8, l + 4, il, hl, c_index, 1, d.img.c_stride, false)
                        filter246(d.img.cr, 8, l + 4, il, hl, c_index, 1, d.img.c_stride, false)
                    }
                    if f.inner {
                        filter246(d.img.y, 16, l, il, hl, y_index + (d.img.y_stride * 0x4), 1, d.img.y_stride, true)
                        filter246(d.img.y, 16, l, il, hl, y_index + (d.img.y_stride * 0x8), 1, d.img.y_stride, true)
                        filter246(d.img.y, 16, l, il, hl, y_index + (d.img.y_stride * 0xc), 1, d.img.y_stride, true)
                        filter246(d.img.cb, 8, l, il, hl, c_index + (d.img.c_stride * 0x4), 1, d.img.c_stride, true)
                        filter246(d.img.cr, 8, l, il, hl, c_index + (d.img.c_stride * 0x4), 1, d.img.c_stride, true)
                    }
                    mbx += 1
                }
            }
            mby += 1
        }
    }
}

// filterParam holds the loop filter parameters for a macroblock.
struct FilterParam {
    level: uint8,
    ilevel: uint8,
    hlevel: uint8,
    inner: boolean,
}

// computeFilterParams computes the loop filter parameters, as specified in
// section 15.4.
function (d: &Decoder).compute_filter_params() {
    for i in 0..<d.filter_params.length() {
        let mutable base_level = d.filter_header.level
        if d.segment_header.use_segment {
            base_level = d.segment_header.filter_strength[i]
            if d.segment_header.relative_delta {
                base_level += d.filter_header.level
            }
        }
        for j in 0..<d.filter_params[i].length() {
            let mutable p = &d.filter_params[i][j]
            p.inner = j != 0
            let mutable level = base_level
            if d.filter_header.use_lf_delta {
                level += d.filter_header.ref_lf_delta[0]
                if j != 0 {
                    level += d.filter_header.mode_lf_delta[0]
                }
            }
            if level <= 0 {
                p.level = 0
                continue
            }
            if level > 63 {
                level = 63
            }
            let mutable ilevel = level
            if d.filter_header.sharpness > 0 {
                if d.filter_header.sharpness > 4 {
                    ilevel >>= 2
                } else {
                    ilevel >>= 1
                }
                {
                    let x = ((9 - d.filter_header.sharpness) as int8)
                    if ilevel > x {
                        ilevel = x
                    }
                }
            }
            if ilevel < 1 {
                ilevel = 1
            }
            p.ilevel = (ilevel as uint8)
            p.level = (((2 * level) + ilevel) as uint8)
            if d.frame_header.key_frame {
                if level < 15 {
                    p.hlevel = 0
                } else if level < 40 {
                    p.hlevel = 1
                } else {
                    p.hlevel = 2
                }
            } else {
                if level < 15 {
                    p.hlevel = 0
                } else if level < 20 {
                    p.hlevel = 1
                } else if level < 40 {
                    p.hlevel = 2
                } else {
                    p.hlevel = 3
                }
            }
        }
    }
}

// intSize is either 32 or 64.
const INT_SIZE = 32 << (~(0 as uint) >> 63)

function abs(x: integer) -> integer {
    let m = x >> (INT_SIZE - 1)
    return (x ^ m) - m
}

function clamp15(x: integer) -> integer {
    if x < -16 {
        return -16
    }
    if x > 15 {
        return 15
    }
    return x
}

function clamp127(x: integer) -> integer {
    if x < -128 {
        return -128
    }
    if x > 127 {
        return 127
    }
    return x
}

function clamp255(x: integer) -> uint8 {
    if x < 0 {
        return 0
    }
    if x > 255 {
        return 255
    }
    return (x as uint8)
}
