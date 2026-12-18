// Copyright 2011 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

module vp8

// nPred is the number of predictor modes, not including the Top/Left versions
// of the DC predictor mode.
const N_PRED = 10

const PRED_DC = 0
const PRED_TM = 1
const PRED_VE = 2
const PRED_HE = 3
const PRED_RD = 4
const PRED_VR = 5
const PRED_LD = 6
const PRED_VL = 7
const PRED_HD = 8
const PRED_HU = 9
const PRED_DC_TOP = 10
const PRED_DC_LEFT = 11
const PRED_DC_TOP_LEFT = 12

function check_top_left_pred(mbx: integer, mby: integer, p: uint8) -> uint8 {
    if p != PRED_DC {
        return p
    }
    if mbx == 0 {
        if mby == 0 {
            return PRED_DC_TOP_LEFT
        }
        return PRED_DC_LEFT
    }
    if mby == 0 {
        return PRED_DC_TOP
    }
    return PRED_DC
}

let pred_func4 = ([(&Decoder, integer, integer) -> unit; 13]) { pred_func4_dc, pred_func4_tm, pred_func4_ve, pred_func4_he, pred_func4_rd, pred_func4_vr, pred_func4_ld, pred_func4_vl, pred_func4_hd, pred_func4_hu, nil, nil, nil }

let pred_func8 = ([(&Decoder, integer, integer) -> unit; 13]) { pred_func8_dc, pred_func8_tm, pred_func8_ve, pred_func8_he, nil, nil, nil, nil, nil, nil, pred_func8_dc_top, pred_func8_dc_left, pred_func8_dc_top_left }

let pred_func16 = ([(&Decoder, integer, integer) -> unit; 13]) { pred_func16_dc, pred_func16_tm, pred_func16_ve, pred_func16_he, nil, nil, nil, nil, nil, nil, pred_func16_dc_top, pred_func16_dc_left, pred_func16_dc_top_left }

function pred_func4_dc(mutable z: &Decoder, y: integer, x: integer) {
    let mutable sum = (4 as uint32)
    {
        let mutable i = 0
        while i < 4 {
            sum += (z.ybr[y - 1][x + i] as uint32)
            i += 1
        }
    }
    {
        let mutable j = 0
        while j < 4 {
            sum += (z.ybr[y + j][x - 1] as uint32)
            j += 1
        }
    }
    let avg = ((sum / 8) as uint8)
    {
        let mutable j_1 = 0
        while j_1 < 4 {
            {
                let mutable i_1 = 0
                while i_1 < 4 {
                    z.ybr[y + j_1][x + i_1] = avg
                    i_1 += 1
                }
            }
            j_1 += 1
        }
    }
}

function pred_func4_tm(mutable z: &Decoder, y: integer, x: integer) {
    let delta0 = -(z.ybr[y - 1][x - 1] as int32)
    {
        let mutable j = 0
        while j < 4 {
            let delta1 = delta0 + (z.ybr[y + j][x - 1] as int32)
            {
                let mutable i = 0
                while i < 4 {
                    let delta2 = delta1 + (z.ybr[y - 1][x + i] as int32)
                    z.ybr[y + j][x + i] = (clip(delta2, 0, 255) as uint8)
                    i += 1
                }
            }
            j += 1
        }
    }
}

function pred_func4_ve(mutable z: &Decoder, y: integer, x: integer) {
    let a = (z.ybr[y - 1][x - 1] as int32)
    let b = (z.ybr[y - 1][x + 0] as int32)
    let c = (z.ybr[y - 1][x + 1] as int32)
    let d = (z.ybr[y - 1][x + 2] as int32)
    let e = (z.ybr[y - 1][x + 3] as int32)
    let f = (z.ybr[y - 1][x + 4] as int32)
    let abc = (((a + (2 * b) + c + 2) / 4) as uint8)
    let bcd = (((b + (2 * c) + d + 2) / 4) as uint8)
    let cde = (((c + (2 * d) + e + 2) / 4) as uint8)
    let def = (((d + (2 * e) + f + 2) / 4) as uint8)
    {
        let mutable j = 0
        while j < 4 {
            z.ybr[y + j][x + 0] = abc
            z.ybr[y + j][x + 1] = bcd
            z.ybr[y + j][x + 2] = cde
            z.ybr[y + j][x + 3] = def
            j += 1
        }
    }
}

function pred_func4_he(mutable z: &Decoder, y: integer, x: integer) {
    let s = (z.ybr[y + 3][x - 1] as int32)
    let r = (z.ybr[y + 2][x - 1] as int32)
    let q = (z.ybr[y + 1][x - 1] as int32)
    let p = (z.ybr[y + 0][x - 1] as int32)
    let a = (z.ybr[y - 1][x - 1] as int32)
    let ssr = (((s + (2 * s) + r + 2) / 4) as uint8)
    let srq = (((s + (2 * r) + q + 2) / 4) as uint8)
    let rqp = (((r + (2 * q) + p + 2) / 4) as uint8)
    let apq = (((a + (2 * p) + q + 2) / 4) as uint8)
    {
        let mutable i = 0
        while i < 4 {
            z.ybr[y + 0][x + i] = apq
            z.ybr[y + 1][x + i] = rqp
            z.ybr[y + 2][x + i] = srq
            z.ybr[y + 3][x + i] = ssr
            i += 1
        }
    }
}

function pred_func4_rd(mutable z: &Decoder, y: integer, x: integer) {
    let s = (z.ybr[y + 3][x - 1] as int32)
    let r = (z.ybr[y + 2][x - 1] as int32)
    let q = (z.ybr[y + 1][x - 1] as int32)
    let p = (z.ybr[y + 0][x - 1] as int32)
    let a = (z.ybr[y - 1][x - 1] as int32)
    let b = (z.ybr[y - 1][x + 0] as int32)
    let c = (z.ybr[y - 1][x + 1] as int32)
    let d = (z.ybr[y - 1][x + 2] as int32)
    let e = (z.ybr[y - 1][x + 3] as int32)
    let srq = (((s + (2 * r) + q + 2) / 4) as uint8)
    let rqp = (((r + (2 * q) + p + 2) / 4) as uint8)
    let qpa = (((q + (2 * p) + a + 2) / 4) as uint8)
    let pab = (((p + (2 * a) + b + 2) / 4) as uint8)
    let abc = (((a + (2 * b) + c + 2) / 4) as uint8)
    let bcd = (((b + (2 * c) + d + 2) / 4) as uint8)
    let cde = (((c + (2 * d) + e + 2) / 4) as uint8)
    z.ybr[y + 0][x + 0] = pab
    z.ybr[y + 0][x + 1] = abc
    z.ybr[y + 0][x + 2] = bcd
    z.ybr[y + 0][x + 3] = cde
    z.ybr[y + 1][x + 0] = qpa
    z.ybr[y + 1][x + 1] = pab
    z.ybr[y + 1][x + 2] = abc
    z.ybr[y + 1][x + 3] = bcd
    z.ybr[y + 2][x + 0] = rqp
    z.ybr[y + 2][x + 1] = qpa
    z.ybr[y + 2][x + 2] = pab
    z.ybr[y + 2][x + 3] = abc
    z.ybr[y + 3][x + 0] = srq
    z.ybr[y + 3][x + 1] = rqp
    z.ybr[y + 3][x + 2] = qpa
    z.ybr[y + 3][x + 3] = pab
}

function pred_func4_vr(mutable z: &Decoder, y: integer, x: integer) {
    let r = (z.ybr[y + 2][x - 1] as int32)
    let q = (z.ybr[y + 1][x - 1] as int32)
    let p = (z.ybr[y + 0][x - 1] as int32)
    let a = (z.ybr[y - 1][x - 1] as int32)
    let b = (z.ybr[y - 1][x + 0] as int32)
    let c = (z.ybr[y - 1][x + 1] as int32)
    let d = (z.ybr[y - 1][x + 2] as int32)
    let e = (z.ybr[y - 1][x + 3] as int32)
    let ab = (((a + b + 1) / 2) as uint8)
    let bc = (((b + c + 1) / 2) as uint8)
    let cd = (((c + d + 1) / 2) as uint8)
    let de = (((d + e + 1) / 2) as uint8)
    let rqp = (((r + (2 * q) + p + 2) / 4) as uint8)
    let qpa = (((q + (2 * p) + a + 2) / 4) as uint8)
    let pab = (((p + (2 * a) + b + 2) / 4) as uint8)
    let abc = (((a + (2 * b) + c + 2) / 4) as uint8)
    let bcd = (((b + (2 * c) + d + 2) / 4) as uint8)
    let cde = (((c + (2 * d) + e + 2) / 4) as uint8)
    z.ybr[y + 0][x + 0] = ab
    z.ybr[y + 0][x + 1] = bc
    z.ybr[y + 0][x + 2] = cd
    z.ybr[y + 0][x + 3] = de
    z.ybr[y + 1][x + 0] = pab
    z.ybr[y + 1][x + 1] = abc
    z.ybr[y + 1][x + 2] = bcd
    z.ybr[y + 1][x + 3] = cde
    z.ybr[y + 2][x + 0] = qpa
    z.ybr[y + 2][x + 1] = ab
    z.ybr[y + 2][x + 2] = bc
    z.ybr[y + 2][x + 3] = cd
    z.ybr[y + 3][x + 0] = rqp
    z.ybr[y + 3][x + 1] = pab
    z.ybr[y + 3][x + 2] = abc
    z.ybr[y + 3][x + 3] = bcd
}

function pred_func4_ld(mutable z: &Decoder, y: integer, x: integer) {
    let a = (z.ybr[y - 1][x + 0] as int32)
    let b = (z.ybr[y - 1][x + 1] as int32)
    let c = (z.ybr[y - 1][x + 2] as int32)
    let d = (z.ybr[y - 1][x + 3] as int32)
    let e = (z.ybr[y - 1][x + 4] as int32)
    let f = (z.ybr[y - 1][x + 5] as int32)
    let g = (z.ybr[y - 1][x + 6] as int32)
    let h = (z.ybr[y - 1][x + 7] as int32)
    let abc = (((a + (2 * b) + c + 2) / 4) as uint8)
    let bcd = (((b + (2 * c) + d + 2) / 4) as uint8)
    let cde = (((c + (2 * d) + e + 2) / 4) as uint8)
    let def = (((d + (2 * e) + f + 2) / 4) as uint8)
    let efg = (((e + (2 * f) + g + 2) / 4) as uint8)
    let fgh = (((f + (2 * g) + h + 2) / 4) as uint8)
    let ghh = (((g + (2 * h) + h + 2) / 4) as uint8)
    z.ybr[y + 0][x + 0] = abc
    z.ybr[y + 0][x + 1] = bcd
    z.ybr[y + 0][x + 2] = cde
    z.ybr[y + 0][x + 3] = def
    z.ybr[y + 1][x + 0] = bcd
    z.ybr[y + 1][x + 1] = cde
    z.ybr[y + 1][x + 2] = def
    z.ybr[y + 1][x + 3] = efg
    z.ybr[y + 2][x + 0] = cde
    z.ybr[y + 2][x + 1] = def
    z.ybr[y + 2][x + 2] = efg
    z.ybr[y + 2][x + 3] = fgh
    z.ybr[y + 3][x + 0] = def
    z.ybr[y + 3][x + 1] = efg
    z.ybr[y + 3][x + 2] = fgh
    z.ybr[y + 3][x + 3] = ghh
}

function pred_func4_vl(mutable z: &Decoder, y: integer, x: integer) {
    let a = (z.ybr[y - 1][x + 0] as int32)
    let b = (z.ybr[y - 1][x + 1] as int32)
    let c = (z.ybr[y - 1][x + 2] as int32)
    let d = (z.ybr[y - 1][x + 3] as int32)
    let e = (z.ybr[y - 1][x + 4] as int32)
    let f = (z.ybr[y - 1][x + 5] as int32)
    let g = (z.ybr[y - 1][x + 6] as int32)
    let h = (z.ybr[y - 1][x + 7] as int32)
    let ab = (((a + b + 1) / 2) as uint8)
    let bc = (((b + c + 1) / 2) as uint8)
    let cd = (((c + d + 1) / 2) as uint8)
    let de = (((d + e + 1) / 2) as uint8)
    let abc = (((a + (2 * b) + c + 2) / 4) as uint8)
    let bcd = (((b + (2 * c) + d + 2) / 4) as uint8)
    let cde = (((c + (2 * d) + e + 2) / 4) as uint8)
    let def = (((d + (2 * e) + f + 2) / 4) as uint8)
    let efg = (((e + (2 * f) + g + 2) / 4) as uint8)
    let fgh = (((f + (2 * g) + h + 2) / 4) as uint8)
    z.ybr[y + 0][x + 0] = ab
    z.ybr[y + 0][x + 1] = bc
    z.ybr[y + 0][x + 2] = cd
    z.ybr[y + 0][x + 3] = de
    z.ybr[y + 1][x + 0] = abc
    z.ybr[y + 1][x + 1] = bcd
    z.ybr[y + 1][x + 2] = cde
    z.ybr[y + 1][x + 3] = def
    z.ybr[y + 2][x + 0] = bc
    z.ybr[y + 2][x + 1] = cd
    z.ybr[y + 2][x + 2] = de
    z.ybr[y + 2][x + 3] = efg
    z.ybr[y + 3][x + 0] = bcd
    z.ybr[y + 3][x + 1] = cde
    z.ybr[y + 3][x + 2] = def
    z.ybr[y + 3][x + 3] = fgh
}

function pred_func4_hd(mutable z: &Decoder, y: integer, x: integer) {
    let s = (z.ybr[y + 3][x - 1] as int32)
    let r = (z.ybr[y + 2][x - 1] as int32)
    let q = (z.ybr[y + 1][x - 1] as int32)
    let p = (z.ybr[y + 0][x - 1] as int32)
    let a = (z.ybr[y - 1][x - 1] as int32)
    let b = (z.ybr[y - 1][x + 0] as int32)
    let c = (z.ybr[y - 1][x + 1] as int32)
    let d = (z.ybr[y - 1][x + 2] as int32)
    let sr = (((s + r + 1) / 2) as uint8)
    let rq = (((r + q + 1) / 2) as uint8)
    let qp = (((q + p + 1) / 2) as uint8)
    let pa = (((p + a + 1) / 2) as uint8)
    let srq = (((s + (2 * r) + q + 2) / 4) as uint8)
    let rqp = (((r + (2 * q) + p + 2) / 4) as uint8)
    let qpa = (((q + (2 * p) + a + 2) / 4) as uint8)
    let pab = (((p + (2 * a) + b + 2) / 4) as uint8)
    let abc = (((a + (2 * b) + c + 2) / 4) as uint8)
    let bcd = (((b + (2 * c) + d + 2) / 4) as uint8)
    z.ybr[y + 0][x + 0] = pa
    z.ybr[y + 0][x + 1] = pab
    z.ybr[y + 0][x + 2] = abc
    z.ybr[y + 0][x + 3] = bcd
    z.ybr[y + 1][x + 0] = qp
    z.ybr[y + 1][x + 1] = qpa
    z.ybr[y + 1][x + 2] = pa
    z.ybr[y + 1][x + 3] = pab
    z.ybr[y + 2][x + 0] = rq
    z.ybr[y + 2][x + 1] = rqp
    z.ybr[y + 2][x + 2] = qp
    z.ybr[y + 2][x + 3] = qpa
    z.ybr[y + 3][x + 0] = sr
    z.ybr[y + 3][x + 1] = srq
    z.ybr[y + 3][x + 2] = rq
    z.ybr[y + 3][x + 3] = rqp
}

function pred_func4_hu(mutable z: &Decoder, y: integer, x: integer) {
    let s = (z.ybr[y + 3][x - 1] as int32)
    let r = (z.ybr[y + 2][x - 1] as int32)
    let q = (z.ybr[y + 1][x - 1] as int32)
    let p = (z.ybr[y + 0][x - 1] as int32)
    let pq = (((p + q + 1) / 2) as uint8)
    let qr = (((q + r + 1) / 2) as uint8)
    let rs = (((r + s + 1) / 2) as uint8)
    let pqr = (((p + (2 * q) + r + 2) / 4) as uint8)
    let qrs = (((q + (2 * r) + s + 2) / 4) as uint8)
    let rss = (((r + (2 * s) + s + 2) / 4) as uint8)
    let sss = (s as uint8)
    z.ybr[y + 0][x + 0] = pq
    z.ybr[y + 0][x + 1] = pqr
    z.ybr[y + 0][x + 2] = qr
    z.ybr[y + 0][x + 3] = qrs
    z.ybr[y + 1][x + 0] = qr
    z.ybr[y + 1][x + 1] = qrs
    z.ybr[y + 1][x + 2] = rs
    z.ybr[y + 1][x + 3] = rss
    z.ybr[y + 2][x + 0] = rs
    z.ybr[y + 2][x + 1] = rss
    z.ybr[y + 2][x + 2] = sss
    z.ybr[y + 2][x + 3] = sss
    z.ybr[y + 3][x + 0] = sss
    z.ybr[y + 3][x + 1] = sss
    z.ybr[y + 3][x + 2] = sss
    z.ybr[y + 3][x + 3] = sss
}

function pred_func8_dc(mutable z: &Decoder, y: integer, x: integer) {
    let mutable sum = (8 as uint32)
    {
        let mutable i = 0
        while i < 8 {
            sum += (z.ybr[y - 1][x + i] as uint32)
            i += 1
        }
    }
    {
        let mutable j = 0
        while j < 8 {
            sum += (z.ybr[y + j][x - 1] as uint32)
            j += 1
        }
    }
    let avg = ((sum / 16) as uint8)
    {
        let mutable j_1 = 0
        while j_1 < 8 {
            {
                let mutable i_1 = 0
                while i_1 < 8 {
                    z.ybr[y + j_1][x + i_1] = avg
                    i_1 += 1
                }
            }
            j_1 += 1
        }
    }
}

function pred_func8_tm(mutable z: &Decoder, y: integer, x: integer) {
    let delta0 = -(z.ybr[y - 1][x - 1] as int32)
    {
        let mutable j = 0
        while j < 8 {
            let delta1 = delta0 + (z.ybr[y + j][x - 1] as int32)
            {
                let mutable i = 0
                while i < 8 {
                    let delta2 = delta1 + (z.ybr[y - 1][x + i] as int32)
                    z.ybr[y + j][x + i] = (clip(delta2, 0, 255) as uint8)
                    i += 1
                }
            }
            j += 1
        }
    }
}

function pred_func8_ve(mutable z: &Decoder, y: integer, x: integer) {
    {
        let mutable j = 0
        while j < 8 {
            {
                let mutable i = 0
                while i < 8 {
                    z.ybr[y + j][x + i] = z.ybr[y - 1][x + i]
                    i += 1
                }
            }
            j += 1
        }
    }
}

function pred_func8_he(mutable z: &Decoder, y: integer, x: integer) {
    {
        let mutable j = 0
        while j < 8 {
            {
                let mutable i = 0
                while i < 8 {
                    z.ybr[y + j][x + i] = z.ybr[y + j][x - 1]
                    i += 1
                }
            }
            j += 1
        }
    }
}

function pred_func8_dc_top(mutable z: &Decoder, y: integer, x: integer) {
    let mutable sum = (4 as uint32)
    {
        let mutable j = 0
        while j < 8 {
            sum += (z.ybr[y + j][x - 1] as uint32)
            j += 1
        }
    }
    let avg = ((sum / 8) as uint8)
    {
        let mutable j_1 = 0
        while j_1 < 8 {
            {
                let mutable i = 0
                while i < 8 {
                    z.ybr[y + j_1][x + i] = avg
                    i += 1
                }
            }
            j_1 += 1
        }
    }
}

function pred_func8_dc_left(mutable z: &Decoder, y: integer, x: integer) {
    let mutable sum = (4 as uint32)
    {
        let mutable i = 0
        while i < 8 {
            sum += (z.ybr[y - 1][x + i] as uint32)
            i += 1
        }
    }
    let avg = ((sum / 8) as uint8)
    {
        let mutable j = 0
        while j < 8 {
            {
                let mutable i_1 = 0
                while i_1 < 8 {
                    z.ybr[y + j][x + i_1] = avg
                    i_1 += 1
                }
            }
            j += 1
        }
    }
}

function pred_func8_dc_top_left(mutable z: &Decoder, y: integer, x: integer) {
    {
        let mutable j = 0
        while j < 8 {
            {
                let mutable i = 0
                while i < 8 {
                    z.ybr[y + j][x + i] = 0x80
                    i += 1
                }
            }
            j += 1
        }
    }
}

function pred_func16_dc(mutable z: &Decoder, y: integer, x: integer) {
    let mutable sum = (16 as uint32)
    {
        let mutable i = 0
        while i < 16 {
            sum += (z.ybr[y - 1][x + i] as uint32)
            i += 1
        }
    }
    {
        let mutable j = 0
        while j < 16 {
            sum += (z.ybr[y + j][x - 1] as uint32)
            j += 1
        }
    }
    let avg = ((sum / 32) as uint8)
    {
        let mutable j_1 = 0
        while j_1 < 16 {
            {
                let mutable i_1 = 0
                while i_1 < 16 {
                    z.ybr[y + j_1][x + i_1] = avg
                    i_1 += 1
                }
            }
            j_1 += 1
        }
    }
}

function pred_func16_tm(mutable z: &Decoder, y: integer, x: integer) {
    let delta0 = -(z.ybr[y - 1][x - 1] as int32)
    {
        let mutable j = 0
        while j < 16 {
            let delta1 = delta0 + (z.ybr[y + j][x - 1] as int32)
            {
                let mutable i = 0
                while i < 16 {
                    let delta2 = delta1 + (z.ybr[y - 1][x + i] as int32)
                    z.ybr[y + j][x + i] = (clip(delta2, 0, 255) as uint8)
                    i += 1
                }
            }
            j += 1
        }
    }
}

function pred_func16_ve(mutable z: &Decoder, y: integer, x: integer) {
    {
        let mutable j = 0
        while j < 16 {
            {
                let mutable i = 0
                while i < 16 {
                    z.ybr[y + j][x + i] = z.ybr[y - 1][x + i]
                    i += 1
                }
            }
            j += 1
        }
    }
}

function pred_func16_he(mutable z: &Decoder, y: integer, x: integer) {
    {
        let mutable j = 0
        while j < 16 {
            {
                let mutable i = 0
                while i < 16 {
                    z.ybr[y + j][x + i] = z.ybr[y + j][x - 1]
                    i += 1
                }
            }
            j += 1
        }
    }
}

function pred_func16_dc_top(mutable z: &Decoder, y: integer, x: integer) {
    let mutable sum = (8 as uint32)
    {
        let mutable j = 0
        while j < 16 {
            sum += (z.ybr[y + j][x - 1] as uint32)
            j += 1
        }
    }
    let avg = ((sum / 16) as uint8)
    {
        let mutable j_1 = 0
        while j_1 < 16 {
            {
                let mutable i = 0
                while i < 16 {
                    z.ybr[y + j_1][x + i] = avg
                    i += 1
                }
            }
            j_1 += 1
        }
    }
}

function pred_func16_dc_left(mutable z: &Decoder, y: integer, x: integer) {
    let mutable sum = (8 as uint32)
    {
        let mutable i = 0
        while i < 16 {
            sum += (z.ybr[y - 1][x + i] as uint32)
            i += 1
        }
    }
    let avg = ((sum / 16) as uint8)
    {
        let mutable j = 0
        while j < 16 {
            {
                let mutable i_1 = 0
                while i_1 < 16 {
                    z.ybr[y + j][x + i_1] = avg
                    i_1 += 1
                }
            }
            j += 1
        }
    }
}

function pred_func16_dc_top_left(mutable z: &Decoder, y: integer, x: integer) {
    {
        let mutable j = 0
        while j < 16 {
            {
                let mutable i = 0
                while i < 16 {
                    z.ybr[y + j][x + i] = 0x80
                    i += 1
                }
            }
            j += 1
        }
    }
}
