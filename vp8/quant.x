// Copyright 2011 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

module vp8

// quant are DC/AC quantization factors.
struct Quant {
    y1: [uint16; 2],
    y2: [uint16; 2],
    uv: [uint16; 2],
}

// clip clips x to the range [min, max] inclusive.
function clip(x: int32, min_1: int32, max_1: int32) -> int32 {
    if x < min_1 {
        return min_1
    }
    if x > max_1 {
        return max_1
    }
    return x
}

// parseQuant parses the quantization factors, as specified in section 9.6.
function (mutable d: &Decoder).parse_quant() {
    let base_q0 = d.fp.read_uint(UNIFORM_PROB, 7)
    let dqy1_dc = d.fp.read_optional_int(UNIFORM_PROB, 4)
    const DQY1_AC = 0
    let dqy2_dc = d.fp.read_optional_int(UNIFORM_PROB, 4)
    let dqy2_ac = d.fp.read_optional_int(UNIFORM_PROB, 4)
    let dquv_dc = d.fp.read_optional_int(UNIFORM_PROB, 4)
    let dquv_ac = d.fp.read_optional_int(UNIFORM_PROB, 4)
    {
        let mutable i = 0
        while i < N_SEGMENT {
            let mutable q = (base_q0 as int32)
            if d.segment_header.use_segment {
                if d.segment_header.relative_delta {
                    q += (d.segment_header.quantizer[i] as int32)
                } else {
                    q = (d.segment_header.quantizer[i] as int32)
                }
            }
            d.quant[i].y1[0] = dequant_table_dc[clip(q + dqy1_dc, 0, 127)]
            d.quant[i].y1[1] = dequant_table_ac[clip(q + DQY1_AC, 0, 127)]
            d.quant[i].y2[0] = dequant_table_dc[clip(q + dqy2_dc, 0, 127)] * 2
            d.quant[i].y2[1] = (dequant_table_ac[clip(q + dqy2_ac, 0, 127)] * 155) / 100
            if d.quant[i].y2[1] < 8 {
                d.quant[i].y2[1] = 8
            }
            d.quant[i].uv[0] = dequant_table_dc[clip(q + dquv_dc, 0, 117)]
            d.quant[i].uv[1] = dequant_table_ac[clip(q + dquv_ac, 0, 127)]
            i += 1
        }
    }
}

// The dequantization tables are specified in section 14.1.
let dequant_table_dc = ([uint16; 128]) { 4, 5, 6, 7, 8, 9, 10, 10, 11, 12, 13, 14, 15, 16, 17, 17, 18, 19, 20, 20, 21, 21, 22, 22, 23, 23, 24, 25, 25, 26, 27, 28, 29, 30, 31, 32, 33, 34, 35, 36, 37, 37, 38, 39, 40, 41, 42, 43, 44, 45, 46, 46, 47, 48, 49, 50, 51, 52, 53, 54, 55, 56, 57, 58, 59, 60, 61, 62, 63, 64, 65, 66, 67, 68, 69, 70, 71, 72, 73, 74, 75, 76, 76, 77, 78, 79, 80, 81, 82, 83, 84, 85, 86, 87, 88, 89, 91, 93, 95, 96, 98, 100, 101, 102, 104, 106, 108, 110, 112, 114, 116, 118, 122, 124, 126, 128, 130, 132, 134, 136, 138, 140, 143, 145, 148, 151, 154, 157 }
let dequant_table_ac = ([uint16; 128]) { 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32, 33, 34, 35, 36, 37, 38, 39, 40, 41, 42, 43, 44, 45, 46, 47, 48, 49, 50, 51, 52, 53, 54, 55, 56, 57, 58, 60, 62, 64, 66, 68, 70, 72, 74, 76, 78, 80, 82, 84, 86, 88, 90, 92, 94, 96, 98, 100, 102, 104, 106, 108, 110, 112, 114, 116, 119, 122, 125, 128, 131, 134, 137, 140, 143, 146, 149, 152, 155, 158, 161, 164, 167, 170, 173, 177, 181, 185, 189, 193, 197, 201, 205, 209, 213, 217, 221, 225, 229, 234, 239, 245, 249, 254, 259, 264, 269, 274, 279, 284 }
