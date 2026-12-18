// Copyright 2011 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

module vp8

function clip8(i: int32) -> uint8 {
    if i < 0 {
        return 0
    }
    if i > 255 {
        return 255
    }
    return (i as uint8)
}

function (mutable z: &Decoder).inverse_dct4(y: integer, x: integer, mutable coeff_base: integer) {
    const C1 = 85627
    const C2 = 35468
    let mutable m: [[int32; 4]; 4] = ([[int32; 4]; 4])::zero()
    {
        let mutable i = 0
        while i < 4 {
            let a = (z.coeff[coeff_base + 0] as int32) + (z.coeff[coeff_base + 8] as int32)
            let b = (z.coeff[coeff_base + 0] as int32) - (z.coeff[coeff_base + 8] as int32)
            let c = (((z.coeff[coeff_base + 4] as int32) * C2) >> 16) - (((z.coeff[coeff_base + 12] as int32) * C1) >> 16)
            let d = (((z.coeff[coeff_base + 4] as int32) * C1) >> 16) + (((z.coeff[coeff_base + 12] as int32) * C2) >> 16)
            m[i][0] = a + d
            m[i][1] = b + c
            m[i][2] = b - c
            m[i][3] = a - d
            coeff_base += 1
            i += 1
        }
    }
    {
        let mutable j = 0
        while j < 4 {
            let dc = m[0][j] + 4
            let a_1 = dc + m[2][j]
            let b_1 = dc - m[2][j]
            let c_1 = ((m[1][j] * C2) >> 16) - ((m[3][j] * C1) >> 16)
            let d_1 = ((m[1][j] * C1) >> 16) + ((m[3][j] * C2) >> 16)
            z.ybr[y + j][x + 0] = clip8((z.ybr[y + j][x + 0] as int32) + ((a_1 + d_1) >> 3))
            z.ybr[y + j][x + 1] = clip8((z.ybr[y + j][x + 1] as int32) + ((b_1 + c_1) >> 3))
            z.ybr[y + j][x + 2] = clip8((z.ybr[y + j][x + 2] as int32) + ((b_1 - c_1) >> 3))
            z.ybr[y + j][x + 3] = clip8((z.ybr[y + j][x + 3] as int32) + ((a_1 - d_1) >> 3))
            j += 1
        }
    }
}

function (mutable z: &Decoder).inverse_dct4_dc_only(y: integer, x: integer, coeff_base: integer) {
    let dc = ((z.coeff[coeff_base + 0] as int32) + 4) >> 3
    {
        let mutable j = 0
        while j < 4 {
            {
                let mutable i = 0
                while i < 4 {
                    z.ybr[y + j][x + i] = clip8((z.ybr[y + j][x + i] as int32) + dc)
                    i += 1
                }
            }
            j += 1
        }
    }
}

function (z: &Decoder).inverse_dct8(y: integer, x: integer, coeff_base: integer) {
    z.inverse_dct4(y + 0, x + 0, coeff_base + (0 * 16))
    z.inverse_dct4(y + 0, x + 4, coeff_base + (1 * 16))
    z.inverse_dct4(y + 4, x + 0, coeff_base + (2 * 16))
    z.inverse_dct4(y + 4, x + 4, coeff_base + (3 * 16))
}

function (z: &Decoder).inverse_dct8_dc_only(y: integer, x: integer, coeff_base: integer) {
    z.inverse_dct4_dc_only(y + 0, x + 0, coeff_base + (0 * 16))
    z.inverse_dct4_dc_only(y + 0, x + 4, coeff_base + (1 * 16))
    z.inverse_dct4_dc_only(y + 4, x + 0, coeff_base + (2 * 16))
    z.inverse_dct4_dc_only(y + 4, x + 4, coeff_base + (3 * 16))
}

function (mutable d: &Decoder).inverse_wht16() {
    let mutable m: [int32; 16] = ([int32; 16])::zero()
    {
        let mutable i = 0
        while i < 4 {
            let a0 = (d.coeff[384 + 0 + i] as int32) + (d.coeff[384 + 12 + i] as int32)
            let a1 = (d.coeff[384 + 4 + i] as int32) + (d.coeff[384 + 8 + i] as int32)
            let a2 = (d.coeff[384 + 4 + i] as int32) - (d.coeff[384 + 8 + i] as int32)
            let a3 = (d.coeff[384 + 0 + i] as int32) - (d.coeff[384 + 12 + i] as int32)
            m[0 + i] = a0 + a1
            m[8 + i] = a0 - a1
            m[4 + i] = a3 + a2
            m[12 + i] = a3 - a2
            i += 1
        }
    }
    let mutable out = 0
    {
        let mutable i_1 = 0
        while i_1 < 4 {
            let dc = m[0 + (i_1 * 4)] + 3
            let a0_1 = dc + m[3 + (i_1 * 4)]
            let a1_1 = m[1 + (i_1 * 4)] + m[2 + (i_1 * 4)]
            let a2_1 = m[1 + (i_1 * 4)] - m[2 + (i_1 * 4)]
            let a3_1 = dc - m[3 + (i_1 * 4)]
            d.coeff[out + 0] = (((a0_1 + a1_1) >> 3) as int16)
            d.coeff[out + 16] = (((a3_1 + a2_1) >> 3) as int16)
            d.coeff[out + 32] = (((a0_1 - a1_1) >> 3) as int16)
            d.coeff[out + 48] = (((a3_1 - a2_1) >> 3) as int16)
            out += 64
            i_1 += 1
        }
    }
}
