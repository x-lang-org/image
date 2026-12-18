// Copyright 2017 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

module sfnt

import "golang.org/x/image/math/fixed"

// Flags for simple (non-compound) glyphs.
//
// See https://www.microsoft.com/typography/OTSPEC/glyf.htm
const FLAG_ON_CURVE = 1 << 0
const FLAG_X_SHORT_VECTOR = 1 << 1
const FLAG_Y_SHORT_VECTOR = 1 << 2
const FLAG_REPEAT = 1 << 3
// The same flag bits are overloaded to have two meanings, dependent on the
// value of the flag{X,Y}ShortVector bits.
const FLAG_POSITIVE_X_SHORT_VECTOR = 1 << 4
const FLAG_THIS_X_IS_SAME = 1 << 4
const FLAG_POSITIVE_Y_SHORT_VECTOR = 1 << 5
const FLAG_THIS_Y_IS_SAME = 1 << 5

// Flags for compound glyphs.
//
// See https://www.microsoft.com/typography/OTSPEC/glyf.htm
const FLAG_ARG1_AND2_ARE_WORDS = 1 << 0
const FLAG_ARGS_ARE_XY_VALUES = 1 << 1
const FLAG_ROUND_XY_TO_GRID = 1 << 2
const FLAG_WE_HAVE_A_SCALE = 1 << 3
const FLAG_RESERVED4 = 1 << 4
const FLAG_MORE_COMPONENTS = 1 << 5
const FLAG_WE_HAVE_AN_X_AND_Y_SCALE = 1 << 6
const FLAG_WE_HAVE_A_TWO_BY_TWO = 1 << 7
const FLAG_WE_HAVE_INSTRUCTIONS = 1 << 8
const FLAG_USE_MY_METRICS = 1 << 9
const FLAG_OVERLAP_COMPOUND = 1 << 10
const FLAG_SCALED_COMPONENT_OFFSET = 1 << 11
const FLAG_UNSCALED_COMPONENT_OFFSET = 1 << 12

function mid_point(p: fixed::Point26_6, q: fixed::Point26_6) -> fixed::Point26_6 {
    return fixed::Point26_6 { x: (p.x + q.x) / 2, y: (p.y + q.y) / 2 }
}

function parse_loca(src: &Source, loca: Table, glyf_offset: uint32, index_to_loc_format: boolean, num_glyphs: int32) -> ([uint32], Error) {
    let mutable locations: [uint32] = nil
    _ = locations
    let mutable err: Error = nil
    _ = err
    if index_to_loc_format {
        if loca.length != (4 * ((num_glyphs + 1) as uint32)) {
            return (nil, err_invalid_loca_table)
        }
    } else {
        if loca.length != (2 * ((num_glyphs + 1) as uint32)) {
            return (nil, err_invalid_loca_table)
        }
    }
    locations = ([uint32])::with_length(num_glyphs + 1)
    let (buf, _tmp) = src.view(nil, (loca.offset as integer), (loca.length as integer))
    err = _tmp
    if err != nil {
        return (nil, err)
    }
    if index_to_loc_format {
        for i in 0..<locations.length() {
            locations[i] = (1 * (u32(buf[4 * i..]) as uint32)) + glyf_offset
        }
    } else {
        for i_1 in 0..<locations.length() {
            locations[i_1] = (2 * (u16(buf[2 * i_1..]) as uint32)) + glyf_offset
        }
    }
    return (locations, nil)
}

// https://www.microsoft.com/typography/OTSPEC/glyf.htm says that "Each
// glyph begins with the following [10 byte] header".
const GLYF_HEADER_LEN = 10

function load_glyf(f: &Font, mutable b: &Buffer, x: GlyphIndex, stack_bottom: uint32, recursion_depth: uint32) -> Error {
    let (data, _, _, err) = f.view_glyph_data(b, x)
    if err != nil {
        return err
    }
    if data.length() == 0 {
        return nil
    }
    if data.length() < GLYF_HEADER_LEN {
        return err_invalid_glyph_data
    }
    let mutable index = GLYF_HEADER_LEN
    let (num_contours, mutable num_points) = ((u16(data) as int16), 0)
    when {
        (num_contours == -1) => {
        }
        (num_contours == 0) => {
            return nil
        }
        (num_contours > 0) => {
            index += 2 * (num_contours as integer)
            if index > data.length() {
                return err_invalid_glyph_data
            }
            num_points = 1 + (u16(data[index - 2..]) as integer)
        }
        _ => {
            return err_invalid_glyph_data
        }
    }
    if num_contours < 0 {
        return load_compound_glyf(f, b, data[GLYF_HEADER_LEN..], stack_bottom, recursion_depth)
    }
    index += 2
    if index > data.length() {
        return err_invalid_glyph_data
    }
    let hints_length = (u16(data[index - 2..]) as integer)
    index += hints_length
    if index > data.length() {
        return err_invalid_glyph_data
    }
    let flag_index = (index as int32)
    let (x_index, y_index, ok) = find_xy_indexes(data, index, num_points)
    if not ok {
        return err_invalid_glyph_data
    }
    let g = GlyfIter { data: data, flag_index: flag_index, x_index: x_index, y_index: y_index, end_index: GLYF_HEADER_LEN, prev_end: -1, final_end: ((num_points - 1) as int32), num_contours: (num_contours as int32) }
    while g.next_contour() {
        while g.next_segment() {
            b.segments = b.segments.appending(g.seg)
        }
    }
    return g.err
}

function find_xy_indexes(data: [byte], mutable index: integer, num_points: integer) -> (int32, int32, boolean) {
    let mutable x_data_len = 0
    let mutable y_data_len = 0
    {
        let mutable i = 0
        loop {
            if i > num_points {
                return (0, 0, false)
            }
            if i == num_points {
                break
            }
            let mutable repeat_count = 1
            if index >= data.length() {
                return (0, 0, false)
            }
            let flag = data[index]
            index += 1
            if (flag & FLAG_REPEAT) != 0 {
                if index >= data.length() {
                    return (0, 0, false)
                }
                repeat_count += (data[index] as integer)
                index += 1
            }
            let mutable x_size = 0
            if (flag & FLAG_X_SHORT_VECTOR) != 0 {
                x_size = 1
            } else if (flag & FLAG_THIS_X_IS_SAME) == 0 {
                x_size = 2
            }
            x_data_len += x_size * repeat_count
            let mutable y_size = 0
            if (flag & FLAG_Y_SHORT_VECTOR) != 0 {
                y_size = 1
            } else if (flag & FLAG_THIS_Y_IS_SAME) == 0 {
                y_size = 2
            }
            y_data_len += y_size * repeat_count
            i += repeat_count
        }
    }
    if (index + x_data_len + y_data_len) > data.length() {
        return (0, 0, false)
    }
    return ((index as int32), ((index + x_data_len) as int32), true)
}

function load_compound_glyf(f: &Font, b: &Buffer, mutable data: [byte], stack_bottom: uint32, mutable recursion_depth: uint32) -> Error {
    {
        recursion_depth += 1
        if recursion_depth == MAX_COMPOUND_RECURSION_DEPTH {
            return err_unsupported_compound_glyph
        }
    }
    let mutable stack_top = stack_bottom
    loop {
        if stack_top >= MAX_COMPOUND_STACK_SIZE {
            return err_unsupported_compound_glyph
        }
        let mutable elem = &b.compound_stack[stack_top]
        stack_top += 1
        if data.length() < 4 {
            return err_invalid_glyph_data
        }
        let flags = u16(data)
        elem.glyph_index = (u16(data[2..]) as GlyphIndex)
        if (flags & FLAG_ARG1_AND2_ARE_WORDS) == 0 {
            if data.length() < 6 {
                return err_invalid_glyph_data
            }
            elem.dx = ((data[4] as int8) as int16)
            elem.dy = ((data[5] as int8) as int16)
            data = data[6..]
        } else {
            if data.length() < 8 {
                return err_invalid_glyph_data
            }
            elem.dx = (u16(data[4..]) as int16)
            elem.dy = (u16(data[6..]) as int16)
            data = data[8..]
        }
        if (flags & FLAG_ARGS_ARE_XY_VALUES) == 0 {
            return err_unsupported_compound_glyph
        }
        elem.has_transform = (flags & (FLAG_WE_HAVE_A_SCALE | FLAG_WE_HAVE_AN_X_AND_Y_SCALE | FLAG_WE_HAVE_A_TWO_BY_TWO)) != 0
        if elem.has_transform {
            when {
                ((flags & FLAG_WE_HAVE_A_SCALE) != 0) => {
                    if data.length() < 2 {
                        return err_invalid_glyph_data
                    }
                    elem.transform_xx = (u16(data) as int16)
                    elem.transform_xy = 0
                    elem.transform_yx = 0
                    elem.transform_yy = elem.transform_xx
                    data = data[2..]
                }
                ((flags & FLAG_WE_HAVE_AN_X_AND_Y_SCALE) != 0) => {
                    if data.length() < 4 {
                        return err_invalid_glyph_data
                    }
                    elem.transform_xx = (u16(data[0..]) as int16)
                    elem.transform_xy = 0
                    elem.transform_yx = 0
                    elem.transform_yy = (u16(data[2..]) as int16)
                    data = data[4..]
                }
                ((flags & FLAG_WE_HAVE_A_TWO_BY_TWO) != 0) => {
                    if data.length() < 8 {
                        return err_invalid_glyph_data
                    }
                    elem.transform_xx = (u16(data[0..]) as int16)
                    elem.transform_xy = (u16(data[2..]) as int16)
                    elem.transform_yx = (u16(data[4..]) as int16)
                    elem.transform_yy = (u16(data[6..]) as int16)
                    data = data[8..]
                }
            }
        }
        if (flags & FLAG_MORE_COMPONENTS) == 0 {
            break
        }
    }
    {
        let mutable i = stack_bottom
        while i < stack_top {
            let mutable elem_1 = &b.compound_stack[i]
            let base = b.segments.length()
            {
                let err = load_glyf(f, b, elem_1.glyph_index, stack_top, recursion_depth)
                if err != nil {
                    return err
                }
            }
            let (dx, dy) = ((elem_1.dx as fixed::Int26_6), (elem_1.dy as fixed::Int26_6))
            let segments = b.segments[base..]
            if elem_1.has_transform {
                let txx = elem_1.transform_xx
                let txy = elem_1.transform_xy
                let tyx = elem_1.transform_yx
                let tyy = elem_1.transform_yy
                for j in 0..<segments.length() {
                    transform_args(&segments[j].args, txx, txy, tyx, tyy, dx, dy)
                }
            } else {
                for j_1 in 0..<segments.length() {
                    translate_args(&segments[j_1].args, dx, dy)
                }
            }
            i += 1
        }
    }
    return nil
}

struct GlyfIter {
    data: [byte],
    err: Error,
    flag_index: int32,
    x_index: int32,
    y_index: int32,
    end_index: int32,
    prev_end: int32,
    final_end: int32,
    c: int32,
    num_contours: int32,
    p: int32,
    n_points: int32,
    x: int16,
    y: int16,
    on: boolean,
    flag: uint8,
    repeats: uint8,
    closing: boolean,
    closed: boolean,
    first_on_curve_valid: boolean,
    first_off_curve_valid: boolean,
    last_off_curve_valid: boolean,
    first_on_curve: fixed::Point26_6,
    first_off_curve: fixed::Point26_6,
    last_off_curve: fixed::Point26_6,
    seg: Segment,
}

function (mutable g: &GlyfIter).next_contour() -> boolean {
    if g.c == g.num_contours {
        if g.prev_end != g.final_end {
            g.err = err_invalid_glyph_data
        }
        return false
    }
    g.c += 1
    let end = (u16(g.data[g.end_index..]) as int32)
    g.end_index += 2
    if (end <= g.prev_end) or (g.final_end < end) {
        g.err = err_invalid_glyph_data
        return false
    }
    g.n_points = end - g.prev_end
    g.p = 0
    g.prev_end = end
    g.closing = false
    g.closed = false
    g.first_on_curve_valid = false
    g.first_off_curve_valid = false
    g.last_off_curve_valid = false
    return true
}

function (mutable g: &GlyfIter).close() {
    when {
        (not g.first_off_curve_valid and not g.last_off_curve_valid) => {
            g.closed = true
            g.seg = Segment { op: SEGMENT_OP_LINE_TO, args: ([fixed::Point26_6; 3]) { g.first_on_curve } }
        }
        (not g.first_off_curve_valid and g.last_off_curve_valid) => {
            g.closed = true
            g.seg = Segment { op: SEGMENT_OP_QUAD_TO, args: ([fixed::Point26_6; 3]) { g.last_off_curve, g.first_on_curve } }
        }
        (g.first_off_curve_valid and not g.last_off_curve_valid) => {
            g.closed = true
            g.seg = Segment { op: SEGMENT_OP_QUAD_TO, args: ([fixed::Point26_6; 3]) { g.first_off_curve, g.first_on_curve } }
        }
        (g.first_off_curve_valid and g.last_off_curve_valid) => {
            g.last_off_curve_valid = false
            g.seg = Segment { op: SEGMENT_OP_QUAD_TO, args: ([fixed::Point26_6; 3]) { g.last_off_curve, mid_point(g.last_off_curve, g.first_off_curve) } }
        }
    }
}

function (mutable g: &GlyfIter).next_segment() -> boolean {
    while not g.closed {
        if g.closing or not g.next_point() {
            g.closing = true
            g.close()
            return true
        }
        let p = fixed::Point26_6 { x: (g.x as fixed::Int26_6), y: (g.y as fixed::Int26_6) }
        if not g.first_on_curve_valid {
            if g.on {
                g.first_on_curve = p
                g.first_on_curve_valid = true
                g.seg = Segment { op: SEGMENT_OP_MOVE_TO, args: ([fixed::Point26_6; 3]) { p } }
                return true
            } else if not g.first_off_curve_valid {
                g.first_off_curve = p
                g.first_off_curve_valid = true
                continue
            } else {
                g.first_on_curve = mid_point(g.first_off_curve, p)
                g.first_on_curve_valid = true
                g.last_off_curve = p
                g.last_off_curve_valid = true
                g.seg = Segment { op: SEGMENT_OP_MOVE_TO, args: ([fixed::Point26_6; 3]) { g.first_on_curve } }
                return true
            }
        } else if not g.last_off_curve_valid {
            if not g.on {
                g.last_off_curve = p
                g.last_off_curve_valid = true
                continue
            } else {
                g.seg = Segment { op: SEGMENT_OP_LINE_TO, args: ([fixed::Point26_6; 3]) { p } }
                return true
            }
        } else {
            if not g.on {
                g.seg = Segment { op: SEGMENT_OP_QUAD_TO, args: ([fixed::Point26_6; 3]) { g.last_off_curve, mid_point(g.last_off_curve, p) } }
                g.last_off_curve = p
                g.last_off_curve_valid = true
                return true
            } else {
                g.seg = Segment { op: SEGMENT_OP_QUAD_TO, args: ([fixed::Point26_6; 3]) { g.last_off_curve, p } }
                g.last_off_curve_valid = false
                return true
            }
        }
    }
    return false
}

function (mutable g: &GlyfIter).next_point() -> boolean {
    if g.p == g.n_points {
        return false
    }
    g.p += 1
    if g.repeats > 0 {
        g.repeats -= 1
    } else {
        g.flag = g.data[g.flag_index]
        g.flag_index += 1
        if (g.flag & FLAG_REPEAT) != 0 {
            g.repeats = g.data[g.flag_index]
            g.flag_index += 1
        }
    }
    if (g.flag & FLAG_X_SHORT_VECTOR) != 0 {
        if (g.flag & FLAG_POSITIVE_X_SHORT_VECTOR) != 0 {
            g.x += (g.data[g.x_index] as int16)
        } else {
            g.x -= (g.data[g.x_index] as int16)
        }
        g.x_index += 1
    } else if (g.flag & FLAG_THIS_X_IS_SAME) == 0 {
        g.x += (u16(g.data[g.x_index..]) as int16)
        g.x_index += 2
    }
    if (g.flag & FLAG_Y_SHORT_VECTOR) != 0 {
        if (g.flag & FLAG_POSITIVE_Y_SHORT_VECTOR) != 0 {
            g.y += (g.data[g.y_index] as int16)
        } else {
            g.y -= (g.data[g.y_index] as int16)
        }
        g.y_index += 1
    } else if (g.flag & FLAG_THIS_Y_IS_SAME) == 0 {
        g.y += (u16(g.data[g.y_index..]) as int16)
        g.y_index += 2
    }
    g.on = (g.flag & FLAG_ON_CURVE) != 0
    return true
}
