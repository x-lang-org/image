// Copyright 2011 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

module vp8

const B_COEFF_BASE = (1 * 16 * 16) + (0 * 8 * 8)
const R_COEFF_BASE = (1 * 16 * 16) + (1 * 8 * 8)
const WHT_COEFF_BASE = (1 * 16 * 16) + (2 * 8 * 8)

const YBR_YX = 8
const YBR_YY = 1
const YBR_BX = 8
const YBR_BY = 18
const YBR_RX = 24
const YBR_RY = 18

// prepareYBR prepares the {abcdefghij} elements of ybr.
function (mutable d: &Decoder).prepare_ybr(mbx: integer, mby: integer) {
    if mbx == 0 {
        {
            let mutable y = 0
            while y < 17 {
                d.ybr[y][7] = 0x81
                y += 1
            }
        }
        {
            let mutable y_1 = 17
            while y_1 < 26 {
                d.ybr[y_1][7] = 0x81
                d.ybr[y_1][23] = 0x81
                y_1 += 1
            }
        }
    } else {
        {
            let mutable y_2 = 0
            while y_2 < 17 {
                d.ybr[y_2][7] = d.ybr[y_2][7 + 16]
                y_2 += 1
            }
        }
        {
            let mutable y_3 = 17
            while y_3 < 26 {
                d.ybr[y_3][7] = d.ybr[y_3][15]
                d.ybr[y_3][23] = d.ybr[y_3][31]
                y_3 += 1
            }
        }
    }
    if mby == 0 {
        {
            let mutable x = 7
            while x < 28 {
                d.ybr[0][x] = 0x7f
                x += 1
            }
        }
        {
            let mutable x_1 = 7
            while x_1 < 16 {
                d.ybr[17][x_1] = 0x7f
                x_1 += 1
            }
        }
        {
            let mutable x_2 = 23
            while x_2 < 32 {
                d.ybr[17][x_2] = 0x7f
                x_2 += 1
            }
        }
    } else {
        {
            let mutable i = 0
            while i < 16 {
                d.ybr[0][8 + i] = d.img.y[(((16 * mby) - 1) * d.img.y_stride) + (16 * mbx) + i]
                i += 1
            }
        }
        {
            let mutable i_1 = 0
            while i_1 < 8 {
                d.ybr[17][8 + i_1] = d.img.cb[(((8 * mby) - 1) * d.img.c_stride) + (8 * mbx) + i_1]
                i_1 += 1
            }
        }
        {
            let mutable i_2 = 0
            while i_2 < 8 {
                d.ybr[17][24 + i_2] = d.img.cr[(((8 * mby) - 1) * d.img.c_stride) + (8 * mbx) + i_2]
                i_2 += 1
            }
        }
        if mbx == (d.mbw - 1) {
            {
                let mutable i_3 = 16
                while i_3 < 20 {
                    d.ybr[0][8 + i_3] = d.img.y[(((16 * mby) - 1) * d.img.y_stride) + (16 * mbx) + 15]
                    i_3 += 1
                }
            }
        } else {
            {
                let mutable i_4 = 16
                while i_4 < 20 {
                    d.ybr[0][8 + i_4] = d.img.y[(((16 * mby) - 1) * d.img.y_stride) + (16 * mbx) + i_4]
                    i_4 += 1
                }
            }
        }
    }
    {
        let mutable y_4 = 4
        while y_4 < 16 {
            d.ybr[y_4][24] = d.ybr[0][24]
            d.ybr[y_4][25] = d.ybr[0][25]
            d.ybr[y_4][26] = d.ybr[0][26]
            d.ybr[y_4][27] = d.ybr[0][27]
            y_4 += 4
        }
    }
}

// btou converts a bool to a 0/1 value.
function btou(b: boolean) -> uint8 {
    if b {
        return 1
    }
    return 0
}

// pack packs four 0/1 values into four bits of a uint32.
function pack(x: [uint8; 4], shift: integer) -> uint32 {
    let u = ((x[0] as uint32) << 0) | ((x[1] as uint32) << 1) | ((x[2] as uint32) << 2) | ((x[3] as uint32) << 3)
    return u << (shift as uint)
}

// unpack unpacks four 0/1 values from a four-bit value.
let unpack = ([[uint8; 4]; 16]) { ([uint8; 4]) { 0, 0, 0, 0 }, ([uint8; 4]) { 1, 0, 0, 0 }, ([uint8; 4]) { 0, 1, 0, 0 }, ([uint8; 4]) { 1, 1, 0, 0 }, ([uint8; 4]) { 0, 0, 1, 0 }, ([uint8; 4]) { 1, 0, 1, 0 }, ([uint8; 4]) { 0, 1, 1, 0 }, ([uint8; 4]) { 1, 1, 1, 0 }, ([uint8; 4]) { 0, 0, 0, 1 }, ([uint8; 4]) { 1, 0, 0, 1 }, ([uint8; 4]) { 0, 1, 0, 1 }, ([uint8; 4]) { 1, 1, 0, 1 }, ([uint8; 4]) { 0, 0, 1, 1 }, ([uint8; 4]) { 1, 0, 1, 1 }, ([uint8; 4]) { 0, 1, 1, 1 }, ([uint8; 4]) { 1, 1, 1, 1 } }

// The mapping from 4x4 region position to band is specified in section 13.3.
let bands = ([uint8; 17]) { 0, 1, 2, 3, 6, 4, 5, 6, 6, 6, 6, 6, 6, 6, 6, 7, 0 }
// Category probabilities are specified in section 13.2.
// Decoding categories 1 and 2 are done inline.
let mutable cat3456 = ([[uint8; 12]; 4]) { ([uint8; 12]) { 173, 148, 140, 0, 0, 0, 0, 0, 0, 0, 0, 0 }, ([uint8; 12]) { 176, 155, 140, 135, 0, 0, 0, 0, 0, 0, 0, 0 }, ([uint8; 12]) { 180, 157, 141, 134, 130, 0, 0, 0, 0, 0, 0, 0 }, ([uint8; 12]) { 254, 254, 243, 230, 196, 177, 153, 140, 133, 130, 129, 0 } }
// The zigzag order is:
//	0  1  5  6
//	2  4  7 12
//	3  8 11 13
//	9 10 14 15
let zigzag = ([uint8; 16]) { 0, 1, 4, 8, 5, 2, 3, 6, 9, 12, 13, 10, 7, 11, 14, 15 }

// parseResiduals4 parses a 4x4 region of residual coefficients, as specified
// in section 13.3, and returns a 0/1 value indicating whether there was at
// least one non-zero coefficient.
// r is the partition to read bits from.
// plane and context describe which token probability table to use. context is
// either 0, 1 or 2, and equals how many of the macroblock left and macroblock
// above have non-zero coefficients.
// quant are the DC/AC quantization factors.
// skipFirstCoeff is whether the DC coefficient has already been parsed.
// coeffBase is the base index of d.coeff to write to.
function (mutable d: &Decoder).parse_residuals4(r: &Partition, plane: integer, context: uint8, quant: [uint16; 2], skip_first_coeff: boolean, coeff_base: integer) -> uint8 {
    let (prob, mutable n) = (&d.token_prob[plane], 0)
    if skip_first_coeff {
        n = 1
    }
    let mutable p = prob[bands[n]][context]
    if not r.read_bit(p[0]) {
        return 0
    }
    while n != 16 {
        n += 1
        if not r.read_bit(p[1]) {
            p = prob[bands[n]][0]
            continue
        }
        let mutable v: uint32 = 0
        if not r.read_bit(p[2]) {
            v = 1
            p = prob[bands[n]][1]
        } else {
            if not r.read_bit(p[3]) {
                if not r.read_bit(p[4]) {
                    v = 2
                } else {
                    v = 3 + r.read_uint(p[5], 1)
                }
            } else if not r.read_bit(p[6]) {
                if not r.read_bit(p[7]) {
                    v = 5 + r.read_uint(159, 1)
                } else {
                    v = 7 + (2 * r.read_uint(165, 1)) + r.read_uint(145, 1)
                }
            } else {
                let b1 = r.read_uint(p[8], 1)
                let b0 = r.read_uint(p[9 + b1], 1)
                let cat = (2 * b1) + b0
                let tab = &cat3456[cat]
                v = 0
                {
                    let mutable i = 0
                    while tab[i] != 0 {
                        v *= 2
                        v += r.read_uint(tab[i], 1)
                        i += 1
                    }
                }
                v += 3 + (8 << cat)
            }
            p = prob[bands[n]][2]
        }
        let z = zigzag[n - 1]
        let mutable c = (v as int32) * (quant[btou(z > 0)] as int32)
        if r.read_bit(UNIFORM_PROB) {
            c = -c
        }
        d.coeff[coeff_base + (z as integer)] = (c as int16)
        if (n == 16) or not r.read_bit(p[0]) {
            return 1
        }
    }
    return 1
}

// parseResiduals parses the residuals and returns whether inner loop filtering
// should be skipped for this macroblock.
function (mutable d: &Decoder).parse_residuals(mbx: integer, mby: integer) -> boolean {
    let partition = &d.op[mby & (d.n_op - 1)]
    let mutable plane = PLANE_Y1_SANS_Y2
    let quant = &d.quant[d.segment]
    if d.use_pred_y16 {
        let mutable nz = d.parse_residuals4(partition, PLANE_Y2, d.left_mb.nz_y16 + d.up_mb[mbx].nz_y16, quant.y2, false, WHT_COEFF_BASE)
        d.left_mb.nz_y16 = nz
        d.up_mb[mbx].nz_y16 = nz
        d.inverse_wht16()
        plane = PLANE_Y1_WITH_Y2
    }
    let mutable nz_dc: [uint8; 4] = ([uint8; 4])::zero()
    let mutable nz_ac: [uint8; 4] = ([uint8; 4])::zero()
    let mutable nz_dc_mask: uint32 = 0
    let mutable nz_ac_mask: uint32 = 0
    let mutable coeff_base: integer = 0
    let mutable lnz = unpack[d.left_mb.nz_mask & 0x0f]
    let mutable unz = unpack[d.up_mb[mbx].nz_mask & 0x0f]
    {
        let mutable y = 0
        while y < 4 {
            let mutable nz_1 = lnz[y]
            {
                let mutable x = 0
                while x < 4 {
                    nz_1 = d.parse_residuals4(partition, plane, nz_1 + unz[x], quant.y1, d.use_pred_y16, coeff_base)
                    unz[x] = nz_1
                    nz_ac[x] = nz_1
                    nz_dc[x] = btou(d.coeff[coeff_base] != 0)
                    coeff_base += 16
                    x += 1
                }
            }
            lnz[y] = nz_1
            nz_dc_mask |= pack(nz_dc, y * 4)
            nz_ac_mask |= pack(nz_ac, y * 4)
            y += 1
        }
    }
    let mutable lnz_mask = pack(lnz, 0)
    let mutable unz_mask = pack(unz, 0)
    lnz = unpack[d.left_mb.nz_mask >> 4]
    unz = unpack[d.up_mb[mbx].nz_mask >> 4]
    {
        let mutable c = 0
        while c < 4 {
            {
                let mutable y_1 = 0
                while y_1 < 2 {
                    let mutable nz_2 = lnz[y_1 + c]
                    {
                        let mutable x_1 = 0
                        while x_1 < 2 {
                            nz_2 = d.parse_residuals4(partition, PLANE_UV, nz_2 + unz[x_1 + c], quant.uv, false, coeff_base)
                            unz[x_1 + c] = nz_2
                            nz_ac[(y_1 * 2) + x_1] = nz_2
                            nz_dc[(y_1 * 2) + x_1] = btou(d.coeff[coeff_base] != 0)
                            coeff_base += 16
                            x_1 += 1
                        }
                    }
                    lnz[y_1 + c] = nz_2
                    y_1 += 1
                }
            }
            nz_dc_mask |= pack(nz_dc, 16 + (c * 2))
            nz_ac_mask |= pack(nz_ac, 16 + (c * 2))
            c += 2
        }
    }
    lnz_mask |= pack(lnz, 4)
    unz_mask |= pack(unz, 4)
    d.left_mb.nz_mask = (lnz_mask as uint8)
    d.up_mb[mbx].nz_mask = (unz_mask as uint8)
    d.nz_dc_mask = nz_dc_mask
    d.nz_ac_mask = nz_ac_mask
    return (nz_dc_mask == 0) and (nz_ac_mask == 0)
}

// reconstructMacroblock applies the predictor functions and adds the inverse-
// DCT transformed residuals to recover the YCbCr data.
function (d: &Decoder).reconstruct_macroblock(mbx: integer, mby: integer) {
    if d.use_pred_y16 {
        let p = check_top_left_pred(mbx, mby, d.pred_y16)
        pred_func16[p](d, 1, 8)
        {
            let mutable j = 0
            while j < 4 {
                {
                    let mutable i = 0
                    while i < 4 {
                        let n = (4 * j) + i
                        let y = (4 * j) + 1
                        let x = (4 * i) + 8
                        let mask = (1 as uint32) << (n as uint)
                        if (d.nz_ac_mask & mask) != 0 {
                            d.inverse_dct4(y, x, 16 * n)
                        } else if (d.nz_dc_mask & mask) != 0 {
                            d.inverse_dct4_dc_only(y, x, 16 * n)
                        }
                        i += 1
                    }
                }
                j += 1
            }
        }
    } else {
        {
            let mutable j_1 = 0
            while j_1 < 4 {
                {
                    let mutable i_1 = 0
                    while i_1 < 4 {
                        let n_1 = (4 * j_1) + i_1
                        let y_1 = (4 * j_1) + 1
                        let x_1 = (4 * i_1) + 8
                        pred_func4[d.pred_y4[j_1][i_1]](d, y_1, x_1)
                        let mask_1 = (1 as uint32) << (n_1 as uint)
                        if (d.nz_ac_mask & mask_1) != 0 {
                            d.inverse_dct4(y_1, x_1, 16 * n_1)
                        } else if (d.nz_dc_mask & mask_1) != 0 {
                            d.inverse_dct4_dc_only(y_1, x_1, 16 * n_1)
                        }
                        i_1 += 1
                    }
                }
                j_1 += 1
            }
        }
    }
    let p_1 = check_top_left_pred(mbx, mby, d.pred_c8)
    pred_func8[p_1](d, YBR_BY, YBR_BX)
    if (d.nz_ac_mask & 0x0f0000) != 0 {
        d.inverse_dct8(YBR_BY, YBR_BX, B_COEFF_BASE)
    } else if (d.nz_dc_mask & 0x0f0000) != 0 {
        d.inverse_dct8_dc_only(YBR_BY, YBR_BX, B_COEFF_BASE)
    }
    pred_func8[p_1](d, YBR_RY, YBR_RX)
    if (d.nz_ac_mask & 0xf00000) != 0 {
        d.inverse_dct8(YBR_RY, YBR_RX, R_COEFF_BASE)
    } else if (d.nz_dc_mask & 0xf00000) != 0 {
        d.inverse_dct8_dc_only(YBR_RY, YBR_RX, R_COEFF_BASE)
    }
}

// reconstruct reconstructs one macroblock and returns whether inner loop
// filtering should be skipped for it.
function (mutable d: &Decoder).reconstruct(mbx: integer, mby: integer) -> boolean {
    let mutable skip: boolean = false
    _ = skip
    if d.segment_header.update_map {
        if not d.fp.read_bit(d.segment_header.prob[0]) {
            d.segment = (d.fp.read_uint(d.segment_header.prob[1], 1) as integer)
        } else {
            d.segment = (d.fp.read_uint(d.segment_header.prob[2], 1) as integer) + 2
        }
    }
    if d.use_skip_prob {
        skip = d.fp.read_bit(d.skip_prob)
    }
    for i in 0..<d.coeff.length() {
        d.coeff[i] = 0
    }
    d.prepare_ybr(mbx, mby)
    d.use_pred_y16 = d.fp.read_bit(145)
    if d.use_pred_y16 {
        d.parse_pred_mode_y16(mbx)
    } else {
        d.parse_pred_mode_y4(mbx)
    }
    d.parse_pred_mode_c8()
    if not skip {
        skip = d.parse_residuals(mbx, mby)
    } else {
        if d.use_pred_y16 {
            d.left_mb.nz_y16 = 0
            d.up_mb[mbx].nz_y16 = 0
        }
        d.left_mb.nz_mask = 0
        d.up_mb[mbx].nz_mask = 0
        d.nz_dc_mask = 0
        d.nz_ac_mask = 0
    }
    d.reconstruct_macroblock(mbx, mby)
    {
        let (mutable i_1, mutable y) = (((mby * d.img.y_stride) + mbx) * 16, 0)
        while y < 16 {
            d.img.y[i_1..<i_1 + 16].copy_from(d.ybr[YBR_YY + y][YBR_YX..<YBR_YX + 16])
            (i_1, y) = (i_1 + d.img.y_stride, y + 1)
        }
    }
    {
        let (mutable i_2, mutable y_1) = (((mby * d.img.c_stride) + mbx) * 8, 0)
        while y_1 < 8 {
            d.img.cb[i_2..<i_2 + 8].copy_from(d.ybr[YBR_BY + y_1][YBR_BX..<YBR_BX + 8])
            d.img.cr[i_2..<i_2 + 8].copy_from(d.ybr[YBR_RY + y_1][YBR_RX..<YBR_RX + 8])
            (i_2, y_1) = (i_2 + d.img.c_stride, y_1 + 1)
        }
    }
    return skip
}
