// Copyright 2016 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

module sfnt

import fmt
import math
import strconv
import "golang.org/x/image/math/fixed"

// psArgStackSize is the argument stack size for a PostScript interpreter.
// 5176.CFF.pdf section 4 "DICT Data" says that "An operator may be
// preceded by up to a maximum of 48 operands". 5177.Type2.pdf Appendix B
// "Type 2 Charstring Implementation Limits" says that "Argument stack 48".
const PS_ARG_STACK_SIZE = 48
// Similarly, Appendix B says "Subr nesting, stack limit 10".
const PS_CALL_STACK_SIZE = 10

function big_endian(b: [byte]) -> uint32 {
    when b.length() is {
        1 => {
            return (b[0] as uint32)
        }
        2 => {
            return ((b[0] as uint32) << 8) | (b[1] as uint32)
        }
        3 => {
            return ((b[0] as uint32) << 16) | ((b[1] as uint32) << 8) | (b[2] as uint32)
        }
        4 => {
            return ((b[0] as uint32) << 24) | ((b[1] as uint32) << 16) | ((b[2] as uint32) << 8) | (b[3] as uint32)
        }
    }
    panic("unreachable")
}

// fdSelect holds a CFF font's Font Dict Select data.
struct FdSelect {
    format: uint8,
    num_ranges: uint16,
    offset: int32,
}

function (t: &FdSelect).lookup(f: &Font, b: &Buffer, x: GlyphIndex) -> (integer, Error) {
    when t.format is {
        0 => {
            let (buf, err) = b.view(&f.src, (t.offset as integer) + (x as integer), 1)
            if err != nil {
                return (0, err)
            }
            return ((buf[0] as integer), nil)
        }
        3 => {
            let (mutable lo, mutable hi) = (0, (t.num_ranges as integer))
            while lo < hi {
                let i = (lo + hi) / 2
                let (buf_1, err_1) = b.view(&f.src, (t.offset as integer) + (3 * i), 3 + 2)
                if err_1 != nil {
                    return (0, err_1)
                }
                {
                    let xlo = (u16(buf_1[0..]) as GlyphIndex)
                    if x < xlo {
                        hi = i
                        continue
                    }
                }
                {
                    let xhi = (u16(buf_1[3..]) as GlyphIndex)
                    if xhi <= x {
                        lo = i + 1
                        continue
                    }
                }
                return ((buf_1[2] as integer), nil)
            }
        }
    }
    return (0, err_not_found)
}

// cffParser parses the CFF table from an SFNT font.
struct CffParser {
    src: &Source,
    base: integer,
    offset: integer,
    end: integer,
    err: Error,
    buf: [byte],
    loc_buf: [uint32; 2],
    psi: PsInterpreter,
}

function (mutable p: &CffParser).parse(num_glyphs: int32) -> (GlyphData, Error) {
    let mutable ret: GlyphData = GlyphData {}
    _ = ret
    let mutable err: Error = nil
    _ = err
    {
        if not p.read(4) {
            return (GlyphData {}, p.err)
        }
        if (p.buf[0] != 1) or (p.buf[1] != 0) or (p.buf[2] != 4) {
            return (GlyphData {}, err_unsupported_cff_version)
        }
    }
    {
        let (count, off_size, ok) = p.parse_index_header()
        if not ok {
            return (GlyphData {}, p.err)
        }
        if count != 1 {
            return (GlyphData {}, err_invalid_cff_table)
        }
        if not p.parse_index_locations(p.loc_buf[..<2], count, off_size) {
            return (GlyphData {}, p.err)
        }
        p.offset = (p.loc_buf[1] as integer)
    }
    p.psi.top_dict.initialize()
    {
        let (count_1, off_size_1, ok_1) = p.parse_index_header()
        if not ok_1 {
            return (GlyphData {}, p.err)
        }
        if count_1 != 1 {
            return (GlyphData {}, err_invalid_cff_table)
        }
        if not p.parse_index_locations(p.loc_buf[..<2], count_1, off_size_1) {
            return (GlyphData {}, p.err)
        }
        if not p.read(((p.loc_buf[1] - p.loc_buf[0]) as integer)) {
            return (GlyphData {}, p.err)
        }
        {
            p.err = p.psi.run(PS_CONTEXT_TOP_DICT, p.buf, 0, 0)
            if p.err != nil {
                return (GlyphData {}, p.err)
            }
        }
    }
    {
        let (count_2, off_size_2, ok_2) = p.parse_index_header()
        if not ok_2 {
            return (GlyphData {}, p.err)
        }
        if count_2 != 0 {
            if not p.skip(((count_2 * off_size_2) as integer)) {
                return (GlyphData {}, p.err)
            }
            if not p.read((off_size_2 as integer)) {
                return (GlyphData {}, p.err)
            }
            let loc = big_endian(p.buf) - 1
            if ((p.end - p.offset) as uint32) < loc {
                return (GlyphData {}, err_invalid_cff_table)
            }
            if not p.skip((loc as integer)) {
                return (GlyphData {}, p.err)
            }
        }
    }
    {
        let (count_3, off_size_3, ok_3) = p.parse_index_header()
        if not ok_3 {
            return (GlyphData {}, p.err)
        }
        if count_3 != 0 {
            if count_3 > MAX_NUM_SUBROUTINES {
                return (GlyphData {}, err_unsupported_number_of_subroutines)
            }
            ret.gsubrs = ([uint32])::with_length(count_3 + 1)
            if not p.parse_index_locations(ret.gsubrs, count_3, off_size_3) {
                return (GlyphData {}, p.err)
            }
        }
    }
    {
        if not p.seek_from_base(p.psi.top_dict.char_strings_offset) {
            return (GlyphData {}, err_invalid_cff_table)
        }
        let (count_4, off_size_4, ok_4) = p.parse_index_header()
        if not ok_4 {
            return (GlyphData {}, p.err)
        }
        if (count_4 == 0) or ((count_4 as int32) != num_glyphs) {
            return (GlyphData {}, err_invalid_cff_table)
        }
        ret.locations = ([uint32])::with_length(count_4 + 1)
        if not p.parse_index_locations(ret.locations, count_4, off_size_4) {
            return (GlyphData {}, p.err)
        }
    }
    if not p.psi.top_dict.is_cid_font {
        (ret.single_subrs, err) = p.parse_private_dict(p.psi.top_dict.private_dict_offset, p.psi.top_dict.private_dict_length)
        if err != nil {
            return (GlyphData {}, err)
        }
    } else {
        (ret.fd_select, err) = p.parse_fd_select(p.psi.top_dict.fd_select, num_glyphs)
        if err != nil {
            return (GlyphData {}, err)
        }
        if not p.seek_from_base(p.psi.top_dict.fd_array) {
            return (GlyphData {}, err_invalid_cff_table)
        }
        let (count_5, off_size_5, ok_5) = p.parse_index_header()
        if not ok_5 {
            return (GlyphData {}, p.err)
        }
        if count_5 > MAX_NUM_FONT_DICTS {
            return (GlyphData {}, err_unsupported_number_of_font_dicts)
        }
        let fd_locations = ([uint32])::with_length(count_5 + 1)
        if not p.parse_index_locations(fd_locations, count_5, off_size_5) {
            return (GlyphData {}, p.err)
        }
        let mutable private_dicts = ([struct { offset: int32, length: int32 }])::with_length(count_5)
        for i in 0..<private_dicts.length() {
            let length = fd_locations[i + 1] - fd_locations[i]
            if not p.read((length as integer)) {
                return (GlyphData {}, err_invalid_cff_table)
            }
            p.psi.top_dict.initialize()
            {
                p.err = p.psi.run(PS_CONTEXT_TOP_DICT, p.buf, 0, 0)
                if p.err != nil {
                    return (GlyphData {}, p.err)
                }
            }
            private_dicts[i].offset = p.psi.top_dict.private_dict_offset
            private_dicts[i].length = p.psi.top_dict.private_dict_length
        }
        ret.multi_subrs = ([[uint32]])::with_length(count_5)
        for (i_1, pd) in private_dicts {
            (ret.multi_subrs[i_1], err) = p.parse_private_dict(pd.offset, pd.length)
            if err != nil {
                return (GlyphData {}, err)
            }
        }
    }
    return (ret, err)
}

// parseFDSelect parses the Font Dict Select data as per 5176.CFF.pdf section
// 19 "FDSelect".
function (p: &CffParser).parse_fd_select(offset: int32, num_glyphs: int32) -> (FdSelect, Error) {
    let mutable ret: FdSelect = FdSelect {}
    _ = ret
    if not p.seek_from_base(p.psi.top_dict.fd_select) {
        return (FdSelect {}, err_invalid_cff_table)
    }
    if not p.read(1) {
        return (FdSelect {}, p.err)
    }
    ret.format = p.buf[0]
    when ret.format is {
        0 => {
            if (p.end - p.offset) < (num_glyphs as integer) {
                return (FdSelect {}, err_invalid_cff_table)
            }
            ret.offset = (p.offset as int32)
            return (ret, nil)
        }
        3 => {
            if not p.read(2) {
                return (FdSelect {}, p.err)
            }
            ret.num_ranges = u16(p.buf)
            if (p.end - p.offset) < ((3 * (ret.num_ranges as integer)) + 2) {
                return (FdSelect {}, err_invalid_cff_table)
            }
            ret.offset = (p.offset as int32)
            return (ret, nil)
        }
    }
    return (FdSelect {}, err_unsupported_cfffd_select_table)
}

function (mutable p: &CffParser).parse_private_dict(offset: int32, length: int32) -> ([uint32], Error) {
    let mutable subrs: [uint32] = nil
    _ = subrs
    let mutable err: Error = nil
    _ = err
    p.psi.private_dict.initialize()
    if length != 0 {
        let full_length = ((p.end - p.base) as int32)
        if (offset <= 0) or (full_length < offset) or ((full_length - offset) < length) or (length < 0) {
            return (nil, err_invalid_cff_table)
        }
        p.offset = p.base + (offset as integer)
        if not p.read((length as integer)) {
            return (nil, p.err)
        }
        {
            p.err = p.psi.run(PS_CONTEXT_PRIVATE_DICT, p.buf, 0, 0)
            if p.err != nil {
                return (nil, p.err)
            }
        }
    }
    if p.psi.private_dict.subrs_offset != 0 {
        if not p.seek_from_base(offset + p.psi.private_dict.subrs_offset) {
            return (nil, err_invalid_cff_table)
        }
        let (count, off_size, ok) = p.parse_index_header()
        if not ok {
            return (nil, p.err)
        }
        if count != 0 {
            if count > MAX_NUM_SUBROUTINES {
                return (nil, err_unsupported_number_of_subroutines)
            }
            subrs = ([uint32])::with_length(count + 1)
            if not p.parse_index_locations(subrs, count, off_size) {
                return (nil, p.err)
            }
        }
    }
    return (subrs, err)
}

// read sets p.buf to view the n bytes from p.offset to p.offset+n. It also
// advances p.offset by n.
//
// As per the source.view method, the caller should not modify the contents of
// p.buf after read returns, other than by calling read again.
//
// The caller should also avoid modifying the pointer / length / capacity of
// the p.buf slice, not just avoid modifying the slice's contents, in order to
// maximize the opportunity to re-use p.buf's allocated memory when viewing the
// underlying source data for subsequent read calls.
function (mutable p: &CffParser).read(n: integer) -> boolean {
    if (n < 0) or ((p.end - p.offset) < n) {
        p.err = err_invalid_cff_table
        return false
    }
    (p.buf, p.err) = p.src.view(p.buf, p.offset, n)
    p.offset += n
    return p.err == nil
}

function (mutable p: &CffParser).skip(n: integer) -> boolean {
    if (p.end - p.offset) < n {
        p.err = err_invalid_cff_table
        return false
    }
    p.offset += n
    return true
}

function (mutable p: &CffParser).seek_from_base(offset: int32) -> boolean {
    if (offset < 0) or (((p.end - p.base) as int32) < offset) {
        return false
    }
    p.offset = p.base + (offset as integer)
    return true
}

function (mutable p: &CffParser).parse_index_header() -> (int32, int32, boolean) {
    let mutable count: int32 = 0
    _ = count
    let mutable off_size: int32 = 0
    _ = off_size
    if not p.read(2) {
        return (0, 0, false)
    }
    count = (u16(p.buf[..<2]) as int32)
    if count == 0 {
        return (count, 0, true)
    }
    if not p.read(1) {
        return (0, 0, false)
    }
    off_size = (p.buf[0] as int32)
    if (off_size < 1) or (4 < off_size) {
        p.err = err_invalid_cff_table
        return (0, 0, false)
    }
    return (count, off_size, true)
}

function (mutable p: &CffParser).parse_index_locations(mutable dst: [uint32], count: int32, off_size: int32) -> boolean {
    if count == 0 {
        return true
    }
    if dst.length() != ((count + 1) as integer) {
        panic("unreachable")
    }
    if not p.read(dst.length() * (off_size as integer)) {
        return false
    }
    let (mutable buf, mutable prev) = (p.buf, (0 as uint32))
    for i in 0..<dst.length() {
        let mutable loc = big_endian(buf[..<off_size])
        buf = buf[off_size..]
        if loc == 0 {
            p.err = err_invalid_cff_table
            return false
        }
        loc -= 1
        if i == 0 {
            if loc != 0 {
                p.err = err_invalid_cff_table
                break
            }
        } else if loc <= prev {
            p.err = err_invalid_cff_table
            break
        }
        if ((p.end - p.offset) as uint32) < loc {
            p.err = err_invalid_cff_table
            break
        }
        dst[i] = (p.offset as uint32) + loc
        prev = loc
    }
    return p.err == nil
}

struct PsCallStackEntry {
    offset: uint32,
    length: uint32,
}

type PsContext = uint32

const PS_CONTEXT_TOP_DICT: PsContext = 0
const PS_CONTEXT_PRIVATE_DICT: PsContext = 1
const PS_CONTEXT_TYPE2_CHARSTRING: PsContext = 2

// psTopDictData contains fields specific to the Top DICT context.
struct PsTopDictData {
    char_strings_offset: int32,
    fd_array: int32,
    fd_select: int32,
    is_cid_font: boolean,
    private_dict_offset: int32,
    private_dict_length: int32,
}

function (d: &PsTopDictData).initialize() {
    *d = PsTopDictData {}
}

// psPrivateDictData contains fields specific to the Private DICT context.
struct PsPrivateDictData {
    subrs_offset: int32,
}

function (d: &PsPrivateDictData).initialize() {
    *d = PsPrivateDictData {}
}

// psType2CharstringsData contains fields specific to the Type 2 Charstrings
// context.
struct PsType2CharstringsData {
    f: &Font,
    b: &Buffer,
    x: int32,
    y: int32,
    first_x: int32,
    first_y: int32,
    hint_bits: int32,
    seen_width: boolean,
    ended: boolean,
    glyph_index: GlyphIndex,
    fd_select_index_plus_one: int32,
}

function (d: &PsType2CharstringsData).initialize(f: &Font, b: &Buffer, glyph_index: GlyphIndex) {
    *d = PsType2CharstringsData { f: f, b: b, glyph_index: glyph_index }
}

function (mutable d: &PsType2CharstringsData).close_path() {
    if (d.x != d.first_x) or (d.y != d.first_y) {
        d.b.segments = d.b.segments.appending(Segment { op: SEGMENT_OP_LINE_TO, args: ([fixed::Point26_6; 3]) { fixed::Point26_6 { x: (d.first_x as fixed::Int26_6), y: (d.first_y as fixed::Int26_6) } } })
    }
}

function (mutable d: &PsType2CharstringsData).move_to(dx: int32, dy: int32) {
    d.close_path()
    d.x += dx
    d.y += dy
    d.b.segments = d.b.segments.appending(Segment { op: SEGMENT_OP_MOVE_TO, args: ([fixed::Point26_6; 3]) { fixed::Point26_6 { x: (d.x as fixed::Int26_6), y: (d.y as fixed::Int26_6) } } })
    d.first_x = d.x
    d.first_y = d.y
}

function (mutable d: &PsType2CharstringsData).line_to(dx: int32, dy: int32) {
    d.x += dx
    d.y += dy
    d.b.segments = d.b.segments.appending(Segment { op: SEGMENT_OP_LINE_TO, args: ([fixed::Point26_6; 3]) { fixed::Point26_6 { x: (d.x as fixed::Int26_6), y: (d.y as fixed::Int26_6) } } })
}

function (mutable d: &PsType2CharstringsData).cube_to(dxa: int32, dya: int32, dxb: int32, dyb: int32, dxc: int32, dyc: int32) {
    d.x += dxa
    d.y += dya
    let xa = (d.x as fixed::Int26_6)
    let ya = (d.y as fixed::Int26_6)
    d.x += dxb
    d.y += dyb
    let xb = (d.x as fixed::Int26_6)
    let yb = (d.y as fixed::Int26_6)
    d.x += dxc
    d.y += dyc
    let xc = (d.x as fixed::Int26_6)
    let yc = (d.y as fixed::Int26_6)
    d.b.segments = d.b.segments.appending(Segment { op: SEGMENT_OP_CUBE_TO, args: ([fixed::Point26_6; 3]) { fixed::Point26_6 { x: xa, y: ya }, fixed::Point26_6 { x: xb, y: yb }, fixed::Point26_6 { x: xc, y: yc } } })
}

// psInterpreter is a PostScript interpreter.
struct PsInterpreter {
    ctx: PsContext,
    instructions: [byte],
    instr_offset: uint32,
    instr_length: uint32,
    arg_stack: struct { a: [int32; PS_ARG_STACK_SIZE], top: int32 },
    call_stack: struct { a: [PsCallStackEntry; PS_CALL_STACK_SIZE], top: int32 },
    parse_number_buf: [byte; MAX_REAL_NUMBER_STR_LEN],
    top_dict: PsTopDictData,
    private_dict: PsPrivateDictData,
    type2_charstrings: PsType2CharstringsData,
}

function (p: &PsInterpreter).has_more_instructions() -> boolean {
    if p.instructions.length() != 0 {
        return true
    }
    {
        let mutable i = (0 as int32)
        while i < p.call_stack.top {
            if p.call_stack.a[i].length != 0 {
                return true
            }
            i += 1
        }
    }
    return false
}

// run runs the instructions in the given PostScript context. For the
// psContextType2Charstring context, offset and length give the location of the
// instructions in p.type2Charstrings.f.src.
function (mutable p: &PsInterpreter).run(ctx: PsContext, instructions: [byte], offset: uint32, length: uint32) -> Error {
    p.ctx = ctx
    p.instructions = instructions
    p.instr_offset = offset
    p.instr_length = length
    p.arg_stack.top = 0
    p.call_stack.top = 0
    label 'loop_:
    while p.instructions.length() > 0 {
        {
            let (has_result, err) = p.parse_number()
            if has_result {
                if err != nil {
                    return err
                }
                continue
            }
        }
        let mutable b = p.instructions[0]
        p.instructions = p.instructions[1..]
        {
            let (mutable escaped, mutable ops) = (false, ps_operators[ctx][0])
            loop {
                if (b == ESCAPE_BYTE) and not escaped {
                    if p.instructions.length() <= 0 {
                        return err_invalid_cff_table
                    }
                    b = p.instructions[0]
                    p.instructions = p.instructions[1..]
                    escaped = true
                    ops = ps_operators[ctx][1]
                    continue
                }
                if (b as integer) < ops.length() {
                    {
                        let op = ops[b]
                        if op.name != "" {
                            if p.arg_stack.top < op.num_pop {
                                return err_invalid_cff_table
                            }
                            if op.run != nil {
                                {
                                    let err_1 = op.run(p)
                                    if err_1 != nil {
                                        return err_1
                                    }
                                }
                            }
                            if op.num_pop < 0 {
                                p.arg_stack.top = 0
                            } else {
                                p.arg_stack.top -= op.num_pop
                            }
                            continue 'loop_
                        }
                    }
                }
                if escaped {
                    return fmt::errorf("sfnt: unrecognized CFF 2-byte operator (12 %d)", b)
                } else {
                    return fmt::errorf("sfnt: unrecognized CFF 1-byte operator (%d)", b)
                }
            }
        }
    }
    return nil
}

// See 5176.CFF.pdf section 4 "DICT Data".
function (mutable p: &PsInterpreter).parse_number() -> (boolean, Error) {
    let mutable has_result: boolean = false
    _ = has_result
    let mutable number = (0 as int32)
    {
        let mutable b = p.instructions[0]
        when {
            (b == 28) => {
                if p.instructions.length() < 3 {
                    return (true, err_invalid_cff_table)
                }
                (number, has_result) = (((u16(p.instructions[1..]) as int16) as int32), true)
                p.instructions = p.instructions[3..]
            }
            ((b == 29) and (p.ctx != PS_CONTEXT_TYPE2_CHARSTRING)) => {
                if p.instructions.length() < 5 {
                    return (true, err_invalid_cff_table)
                }
                (number, has_result) = ((u32(p.instructions[1..]) as int32), true)
                p.instructions = p.instructions[5..]
            }
            ((b == 30) and (p.ctx != PS_CONTEXT_TYPE2_CHARSTRING)) => {
                let mutable s = p.parse_number_buf[..<0]
                p.instructions = p.instructions[1..]
                label 'loop_:
                loop {
                    if p.instructions.length() == 0 {
                        return (true, err_invalid_cff_table)
                    }
                    let mutable b_1 = p.instructions[0]
                    p.instructions = p.instructions[1..]
                    {
                        let mutable i = 0
                        while i < 2 {
                            let nib = b_1 >> 4
                            b_1 = b_1 << 4
                            if nib == 0x0f {
                                let (f, err_1) = strconv::parse_float((s as string), 32)
                                if err_1 != nil {
                                    return (true, err_invalid_cff_table)
                                }
                                (number, has_result) = ((math::float32bits((f as float32)) as int32), true)
                                break 'loop_
                            }
                            if nib == 0x0d {
                                return (true, err_invalid_cff_table)
                            }
                            if (s.length() + MAX_NIBBLE_DEFS_LENGTH) > p.parse_number_buf.length() {
                                return (true, err_unsupported_real_number_encoding)
                            }
                            s = s.extend(nibble_defs[nib])
                            i += 1
                        }
                    }
                }
            }
            (b < 32) => {
            }
            (b < 247) => {
                p.instructions = p.instructions[1..]
                (number, has_result) = ((b as int32) - 139, true)
            }
            (b < 251) => {
                if p.instructions.length() < 2 {
                    return (true, err_invalid_cff_table)
                }
                let b1 = p.instructions[1]
                p.instructions = p.instructions[2..]
                (number, has_result) = ((+((b - 247) as int32) * 256) + (b1 as int32) + 108, true)
            }
            (b < 255) => {
                if p.instructions.length() < 2 {
                    return (true, err_invalid_cff_table)
                }
                let b1_1 = p.instructions[1]
                p.instructions = p.instructions[2..]
                (number, has_result) = ((-((b - 251) as int32) * 256) - (b1_1 as int32) - 108, true)
            }
            ((b == 255) and (p.ctx == PS_CONTEXT_TYPE2_CHARSTRING)) => {
                if p.instructions.length() < 5 {
                    return (true, err_invalid_cff_table)
                }
                (number, has_result) = ((u32(p.instructions[1..]) as int32), true)
                p.instructions = p.instructions[5..]
                number = (number >> 16) + (1 & (number >> 15))
            }
        }
    }
    if has_result {
        if p.arg_stack.top == PS_ARG_STACK_SIZE {
            return (true, err_invalid_cff_table)
        }
        p.arg_stack.a[p.arg_stack.top] = number
        p.arg_stack.top += 1
    }
    return (has_result, nil)
}

const MAX_NIBBLE_DEFS_LENGTH = "E-".length()

// nibbleDefs encodes 5176.CFF.pdf Table 5 "Nibble Definitions".
let nibble_defs = ([string; 16]) { 0x00: "0", 0x01: "1", 0x02: "2", 0x03: "3", 0x04: "4", 0x05: "5", 0x06: "6", 0x07: "7", 0x08: "8", 0x09: "9", 0x0a: ".", 0x0b: "E", 0x0c: "E-", 0x0d: "", 0x0e: "-", 0x0f: "" }

struct PsOperator {
    num_pop: int32,
    name: string,
    run: (&PsInterpreter) -> Error,
}

// psOperators holds the 1-byte and 2-byte operators for PostScript interpreter
// contexts.
let ps_operators = ([[[PsOperator]; 2]]) { PS_CONTEXT_TOP_DICT: ([[PsOperator]; 2]) { ([PsOperator]) { 0: PsOperator { num_pop: +1, name: "version", run: nil }, 1: PsOperator { num_pop: +1, name: "Notice", run: nil }, 2: PsOperator { num_pop: +1, name: "FullName", run: nil }, 3: PsOperator { num_pop: +1, name: "FamilyName", run: nil }, 4: PsOperator { num_pop: +1, name: "Weight", run: nil }, 5: PsOperator { num_pop: -1, name: "FontBBox", run: nil }, 13: PsOperator { num_pop: +1, name: "UniqueID", run: nil }, 14: PsOperator { num_pop: -1, name: "XUID", run: nil }, 15: PsOperator { num_pop: +1, name: "charset", run: nil }, 16: PsOperator { num_pop: +1, name: "Encoding", run: nil }, 17: PsOperator { num_pop: +1, name: "CharStrings", run: function(mutable p_1: &PsInterpreter) -> Error {
    p_1.top_dict.char_strings_offset = p_1.arg_stack.a[p_1.arg_stack.top - 1]
    return nil
} }, 18: PsOperator { num_pop: +2, name: "Private", run: function(mutable p_2: &PsInterpreter) -> Error {
    p_2.top_dict.private_dict_length = p_2.arg_stack.a[p_2.arg_stack.top - 2]
    p_2.top_dict.private_dict_offset = p_2.arg_stack.a[p_2.arg_stack.top - 1]
    return nil
} } }, ([PsOperator]) { 0: PsOperator { num_pop: +1, name: "Copyright", run: nil }, 1: PsOperator { num_pop: +1, name: "isFixedPitch", run: nil }, 2: PsOperator { num_pop: +1, name: "ItalicAngle", run: nil }, 3: PsOperator { num_pop: +1, name: "UnderlinePosition", run: nil }, 4: PsOperator { num_pop: +1, name: "UnderlineThickness", run: nil }, 5: PsOperator { num_pop: +1, name: "PaintType", run: nil }, 6: PsOperator { num_pop: +1, name: "CharstringType", run: nil }, 7: PsOperator { num_pop: -1, name: "FontMatrix", run: nil }, 8: PsOperator { num_pop: +1, name: "StrokeWidth", run: nil }, 20: PsOperator { num_pop: +1, name: "SyntheticBase", run: nil }, 21: PsOperator { num_pop: +1, name: "PostScript", run: nil }, 22: PsOperator { num_pop: +1, name: "BaseFontName", run: nil }, 23: PsOperator { num_pop: -2, name: "BaseFontBlend", run: nil }, 30: PsOperator { num_pop: +3, name: "ROS", run: function(mutable p_3: &PsInterpreter) -> Error {
    p_3.top_dict.is_cid_font = true
    return nil
} }, 31: PsOperator { num_pop: +1, name: "CIDFontVersion", run: nil }, 32: PsOperator { num_pop: +1, name: "CIDFontRevision", run: nil }, 33: PsOperator { num_pop: +1, name: "CIDFontType", run: nil }, 34: PsOperator { num_pop: +1, name: "CIDCount", run: nil }, 35: PsOperator { num_pop: +1, name: "UIDBase", run: nil }, 36: PsOperator { num_pop: +1, name: "FDArray", run: function(mutable p_4: &PsInterpreter) -> Error {
    p_4.top_dict.fd_array = p_4.arg_stack.a[p_4.arg_stack.top - 1]
    return nil
} }, 37: PsOperator { num_pop: +1, name: "FDSelect", run: function(mutable p_5: &PsInterpreter) -> Error {
    p_5.top_dict.fd_select = p_5.arg_stack.a[p_5.arg_stack.top - 1]
    return nil
} }, 38: PsOperator { num_pop: +1, name: "FontName", run: nil } } }, PS_CONTEXT_PRIVATE_DICT: ([[PsOperator]; 2]) { ([PsOperator]) { 6: PsOperator { num_pop: -2, name: "BlueValues", run: nil }, 7: PsOperator { num_pop: -2, name: "OtherBlues", run: nil }, 8: PsOperator { num_pop: -2, name: "FamilyBlues", run: nil }, 9: PsOperator { num_pop: -2, name: "FamilyOtherBlues", run: nil }, 10: PsOperator { num_pop: +1, name: "StdHW", run: nil }, 11: PsOperator { num_pop: +1, name: "StdVW", run: nil }, 19: PsOperator { num_pop: +1, name: "Subrs", run: function(mutable p_6: &PsInterpreter) -> Error {
    p_6.private_dict.subrs_offset = p_6.arg_stack.a[p_6.arg_stack.top - 1]
    return nil
} }, 20: PsOperator { num_pop: +1, name: "defaultWidthX", run: nil }, 21: PsOperator { num_pop: +1, name: "nominalWidthX", run: nil } }, ([PsOperator]) { 9: PsOperator { num_pop: +1, name: "BlueScale", run: nil }, 10: PsOperator { num_pop: +1, name: "BlueShift", run: nil }, 11: PsOperator { num_pop: +1, name: "BlueFuzz", run: nil }, 12: PsOperator { num_pop: -2, name: "StemSnapH", run: nil }, 13: PsOperator { num_pop: -2, name: "StemSnapV", run: nil }, 14: PsOperator { num_pop: +1, name: "ForceBold", run: nil }, 17: PsOperator { num_pop: +1, name: "LanguageGroup", run: nil }, 18: PsOperator { num_pop: +1, name: "ExpansionFactor", run: nil }, 19: PsOperator { num_pop: +1, name: "initialRandomSeed", run: nil } } }, PS_CONTEXT_TYPE2_CHARSTRING: ([[PsOperator]; 2]) { ([PsOperator]) { 0: PsOperator {}, 1: PsOperator { num_pop: -1, name: "hstem", run: t2_c_stem }, 2: PsOperator {}, 3: PsOperator { num_pop: -1, name: "vstem", run: t2_c_stem }, 4: PsOperator { num_pop: -1, name: "vmoveto", run: t2_c_vmoveto }, 5: PsOperator { num_pop: -1, name: "rlineto", run: t2_c_rlineto }, 6: PsOperator { num_pop: -1, name: "hlineto", run: t2_c_hlineto }, 7: PsOperator { num_pop: -1, name: "vlineto", run: t2_c_vlineto }, 8: PsOperator { num_pop: -1, name: "rrcurveto", run: t2_c_rrcurveto }, 9: PsOperator {}, 10: PsOperator { num_pop: +1, name: "callsubr", run: t2_c_callsubr }, 11: PsOperator { num_pop: +0, name: "return", run: t2_c_return }, 12: PsOperator {}, 13: PsOperator {}, 14: PsOperator { num_pop: -1, name: "endchar", run: t2_c_endchar }, 15: PsOperator {}, 16: PsOperator {}, 17: PsOperator {}, 18: PsOperator { num_pop: -1, name: "hstemhm", run: t2_c_stem }, 19: PsOperator { num_pop: -1, name: "hintmask", run: t2_c_mask }, 20: PsOperator { num_pop: -1, name: "cntrmask", run: t2_c_mask }, 21: PsOperator { num_pop: -1, name: "rmoveto", run: t2_c_rmoveto }, 22: PsOperator { num_pop: -1, name: "hmoveto", run: t2_c_hmoveto }, 23: PsOperator { num_pop: -1, name: "vstemhm", run: t2_c_stem }, 24: PsOperator { num_pop: -1, name: "rcurveline", run: t2_c_rcurveline }, 25: PsOperator { num_pop: -1, name: "rlinecurve", run: t2_c_rlinecurve }, 26: PsOperator { num_pop: -1, name: "vvcurveto", run: t2_c_vvcurveto }, 27: PsOperator { num_pop: -1, name: "hhcurveto", run: t2_c_hhcurveto }, 28: PsOperator {}, 29: PsOperator { num_pop: +1, name: "callgsubr", run: t2_c_callgsubr }, 30: PsOperator { num_pop: -1, name: "vhcurveto", run: t2_c_vhcurveto }, 31: PsOperator { num_pop: -1, name: "hvcurveto", run: t2_c_hvcurveto } }, ([PsOperator]) { 34: PsOperator { num_pop: +7, name: "hflex", run: t2_c_hflex }, 36: PsOperator { num_pop: +9, name: "hflex1", run: t2_c_hflex1 } } } }

// 5176.CFF.pdf section 4 "DICT Data" says that "Two-byte operators have an
// initial escape byte of 12".
const ESCAPE_BYTE = 12

// t2CReadWidth reads the optional width adjustment. If present, it is on the
// bottom of the arg stack. nArgs is the expected number of arguments on the
// stack. A negative nArgs means a multiple of 2.
//
// 5177.Type2.pdf page 16 Note 4 says: "The first stack-clearing operator,
// which must be one of hstem, hstemhm, vstem, vstemhm, cntrmask, hintmask,
// hmoveto, vmoveto, rmoveto, or endchar, takes an additional argument — the
// width... which may be expressed as zero or one numeric argument."
function t2_c_read_width(mutable p: &PsInterpreter, n_args: int32) {
    if p.type2_charstrings.seen_width {
        return
    }
    p.type2_charstrings.seen_width = true
    if n_args >= 0 {
        if p.arg_stack.top != (n_args + 1) {
            return
        }
    } else if (p.arg_stack.top & 1) == 0 {
        return
    }
    p.arg_stack.a[..<p.arg_stack.top - 1].copy_from(p.arg_stack.a[1..<p.arg_stack.top])
    p.arg_stack.top -= 1
}

function t2_c_stem(mutable p: &PsInterpreter) -> Error {
    t2_c_read_width(p, -1)
    if (p.arg_stack.top % 2) != 0 {
        return err_invalid_cff_table
    }
    p.type2_charstrings.hint_bits += p.arg_stack.top / 2
    if p.type2_charstrings.hint_bits > MAX_HINT_BITS {
        return err_unsupported_number_of_hints
    }
    return nil
}

function t2_c_mask(mutable p: &PsInterpreter) -> Error {
    if p.arg_stack.top != 0 {
        {
            let err = t2_c_stem(p)
            if err != nil {
                return err
            }
        }
    } else if not p.type2_charstrings.seen_width {
        p.type2_charstrings.seen_width = true
    }
    let hint_bytes = (p.type2_charstrings.hint_bits + 7) / 8
    if p.instructions.length() < (hint_bytes as integer) {
        return err_invalid_cff_table
    }
    p.instructions = p.instructions[hint_bytes..]
    return nil
}

function t2_c_hmoveto(p: &PsInterpreter) -> Error {
    t2_c_read_width(p, 1)
    if p.arg_stack.top != 1 {
        return err_invalid_cff_table
    }
    p.type2_charstrings.move_to(p.arg_stack.a[0], 0)
    return nil
}

function t2_c_vmoveto(p: &PsInterpreter) -> Error {
    t2_c_read_width(p, 1)
    if p.arg_stack.top != 1 {
        return err_invalid_cff_table
    }
    p.type2_charstrings.move_to(0, p.arg_stack.a[0])
    return nil
}

function t2_c_rmoveto(p: &PsInterpreter) -> Error {
    t2_c_read_width(p, 2)
    if p.arg_stack.top != 2 {
        return err_invalid_cff_table
    }
    p.type2_charstrings.move_to(p.arg_stack.a[0], p.arg_stack.a[1])
    return nil
}

function t2_c_hlineto(p: &PsInterpreter) -> Error {
    return t2_c_lineto(p, false)
}

function t2_c_vlineto(p: &PsInterpreter) -> Error {
    return t2_c_lineto(p, true)
}

function t2_c_lineto(p: &PsInterpreter, mutable vertical: boolean) -> Error {
    if not p.type2_charstrings.seen_width or (p.arg_stack.top < 1) {
        return err_invalid_cff_table
    }
    {
        let mutable i = (0 as int32)
        while i < p.arg_stack.top {
            let (mutable dx, mutable dy) = (p.arg_stack.a[i], (0 as int32))
            if vertical {
                (dx, dy) = (dy, dx)
            }
            p.type2_charstrings.line_to(dx, dy)
            (i, vertical) = (i + 1, not vertical)
        }
    }
    return nil
}

function t2_c_rlineto(p: &PsInterpreter) -> Error {
    if not p.type2_charstrings.seen_width or (p.arg_stack.top < 2) or ((p.arg_stack.top % 2) != 0) {
        return err_invalid_cff_table
    }
    {
        let mutable i = (0 as int32)
        while i < p.arg_stack.top {
            p.type2_charstrings.line_to(p.arg_stack.a[i], p.arg_stack.a[i + 1])
            i += 2
        }
    }
    return nil
}

function t2_c_rcurveline(p: &PsInterpreter) -> Error {
    if not p.type2_charstrings.seen_width or (p.arg_stack.top < 8) or ((p.arg_stack.top % 6) != 2) {
        return err_invalid_cff_table
    }
    let mutable i = (0 as int32)
    {
        let i_max = p.arg_stack.top - 2
        while i < i_max {
            p.type2_charstrings.cube_to(p.arg_stack.a[i + 0], p.arg_stack.a[i + 1], p.arg_stack.a[i + 2], p.arg_stack.a[i + 3], p.arg_stack.a[i + 4], p.arg_stack.a[i + 5])
            i += 6
        }
    }
    p.type2_charstrings.line_to(p.arg_stack.a[i], p.arg_stack.a[i + 1])
    return nil
}

function t2_c_rlinecurve(p: &PsInterpreter) -> Error {
    if not p.type2_charstrings.seen_width or (p.arg_stack.top < 8) or ((p.arg_stack.top % 2) != 0) {
        return err_invalid_cff_table
    }
    let mutable i = (0 as int32)
    {
        let i_max = p.arg_stack.top - 6
        while i < i_max {
            p.type2_charstrings.line_to(p.arg_stack.a[i], p.arg_stack.a[i + 1])
            i += 2
        }
    }
    p.type2_charstrings.cube_to(p.arg_stack.a[i + 0], p.arg_stack.a[i + 1], p.arg_stack.a[i + 2], p.arg_stack.a[i + 3], p.arg_stack.a[i + 4], p.arg_stack.a[i + 5])
    return nil
}

function t2_c_hhcurveto(p: &PsInterpreter) -> Error {
    return t2_c_curveto(p, false, false)
}

function t2_c_vvcurveto(p: &PsInterpreter) -> Error {
    return t2_c_curveto(p, false, true)
}

function t2_c_hvcurveto(p: &PsInterpreter) -> Error {
    return t2_c_curveto(p, true, false)
}

function t2_c_vhcurveto(p: &PsInterpreter) -> Error {
    return t2_c_curveto(p, true, true)
}

// t2CCurveto implements the hh / vv / hv / vh xxcurveto operators. N relative
// cubic curve requires 6*N control points, but only 4*N+0 or 4*N+1 are used
// here: all (or all but one) of the piecewise cubic curve's tangents are
// implicitly horizontal or vertical.
//
// swap is whether that implicit horizontal / vertical constraint swaps as you
// move along the piecewise cubic curve. If swap is false, the constraints are
// either all horizontal or all vertical. If swap is true, it alternates.
//
// vertical is whether the first implicit constraint is vertical.
function t2_c_curveto(mutable p: &PsInterpreter, swap: boolean, mutable vertical: boolean) -> Error {
    if not p.type2_charstrings.seen_width or (p.arg_stack.top < 4) {
        return err_invalid_cff_table
    }
    let mutable i = (0 as int32)
    when p.arg_stack.top & 3 is {
        0 => {
        }
        1 => {
            if swap {
                break
            }
            i = 1
            if vertical {
                p.type2_charstrings.x += p.arg_stack.a[0]
            } else {
                p.type2_charstrings.y += p.arg_stack.a[0]
            }
        }
        _ => {
            return err_invalid_cff_table
        }
    }
    while i != p.arg_stack.top {
        i = t2_c_curveto4(p, swap, vertical, i)
        if i < 0 {
            return err_invalid_cff_table
        }
        if swap {
            vertical = not vertical
        }
    }
    return nil
}

function t2_c_curveto4(p: &PsInterpreter, swap: boolean, vertical: boolean, mutable i: int32) -> int32 {
    if (i + 4) > p.arg_stack.top {
        return -1
    }
    let mutable dxa = p.arg_stack.a[i + 0]
    let mutable dya = (0 as int32)
    let dxb = p.arg_stack.a[i + 1]
    let dyb = p.arg_stack.a[i + 2]
    let mutable dxc = p.arg_stack.a[i + 3]
    let mutable dyc = (0 as int32)
    i += 4
    if vertical {
        (dxa, dya) = (dya, dxa)
    }
    if swap {
        if (i + 1) == p.arg_stack.top {
            dyc = p.arg_stack.a[i]
            i += 1
        }
    }
    if swap != vertical {
        (dxc, dyc) = (dyc, dxc)
    }
    p.type2_charstrings.cube_to(dxa, dya, dxb, dyb, dxc, dyc)
    return i
}

function t2_c_rrcurveto(p: &PsInterpreter) -> Error {
    if not p.type2_charstrings.seen_width or (p.arg_stack.top < 6) or ((p.arg_stack.top % 6) != 0) {
        return err_invalid_cff_table
    }
    {
        let mutable i = (0 as int32)
        while i != p.arg_stack.top {
            p.type2_charstrings.cube_to(p.arg_stack.a[i + 0], p.arg_stack.a[i + 1], p.arg_stack.a[i + 2], p.arg_stack.a[i + 3], p.arg_stack.a[i + 4], p.arg_stack.a[i + 5])
            i += 6
        }
    }
    return nil
}

function t2_c_hflex(p: &PsInterpreter) -> Error {
    p.type2_charstrings.cube_to(p.arg_stack.a[0], 0, p.arg_stack.a[1], +p.arg_stack.a[2], p.arg_stack.a[3], 0)
    p.type2_charstrings.cube_to(p.arg_stack.a[4], 0, p.arg_stack.a[5], -p.arg_stack.a[2], p.arg_stack.a[6], 0)
    return nil
}

function t2_c_hflex1(p: &PsInterpreter) -> Error {
    let dy1 = p.arg_stack.a[1]
    let dy2 = p.arg_stack.a[3]
    let dy5 = p.arg_stack.a[7]
    let dy6 = -dy1 - dy2 - dy5
    p.type2_charstrings.cube_to(p.arg_stack.a[0], dy1, p.arg_stack.a[2], dy2, p.arg_stack.a[4], 0)
    p.type2_charstrings.cube_to(p.arg_stack.a[5], 0, p.arg_stack.a[6], dy5, p.arg_stack.a[8], dy6)
    return nil
}

// subrBias returns the subroutine index bias as per 5177.Type2.pdf section 4.7
// "Subroutine Operators".
function subr_bias(num_subroutines: integer) -> int32 {
    if num_subroutines < 1240 {
        return 107
    }
    if num_subroutines < 33900 {
        return 1131
    }
    return 32768
}

function t2_c_callgsubr(p: &PsInterpreter) -> Error {
    return t2_c_call(p, p.type2_charstrings.f.cached.glyph_data.gsubrs)
}

function t2_c_callsubr(p: &PsInterpreter) -> Error {
    let mutable t = &p.type2_charstrings
    let d = &t.f.cached.glyph_data
    let mutable subrs = d.single_subrs
    if d.multi_subrs != nil {
        if t.fd_select_index_plus_one == 0 {
            let (index, err) = d.fd_select.lookup(t.f, t.b, t.glyph_index)
            if err != nil {
                return err
            }
            if (index < 0) or (d.multi_subrs.length() <= index) {
                return err_invalid_cff_table
            }
            t.fd_select_index_plus_one = ((index + 1) as int32)
        }
        subrs = d.multi_subrs[t.fd_select_index_plus_one - 1]
    }
    return t2_c_call(p, subrs)
}

function t2_c_call(mutable p: &PsInterpreter, subrs: [uint32]) -> Error {
    if (p.call_stack.top == PS_CALL_STACK_SIZE) or (subrs.length() == 0) {
        return err_invalid_cff_table
    }
    let length = (p.instructions.length() as uint32)
    p.call_stack.a[p.call_stack.top] = PsCallStackEntry { offset: (p.instr_offset + p.instr_length) - length, length: length }
    p.call_stack.top += 1
    let subr_index = p.arg_stack.a[p.arg_stack.top - 1] + subr_bias(subrs.length() - 1)
    if (subr_index < 0) or (((subrs.length() - 1) as int32) <= subr_index) {
        return err_invalid_cff_table
    }
    let i = subrs[subr_index + 0]
    let j = subrs[subr_index + 1]
    if j < i {
        return err_invalid_cff_table
    }
    if (j - i) > MAX_GLYPH_DATA_LENGTH {
        return err_unsupported_glyph_data_length
    }
    let (buf, err) = p.type2_charstrings.b.view(&p.type2_charstrings.f.src, (i as integer), ((j - i) as integer))
    if err != nil {
        return err
    }
    p.instructions = buf
    p.instr_offset = i
    p.instr_length = j - i
    return nil
}

function t2_c_return(mutable p: &PsInterpreter) -> Error {
    if p.call_stack.top <= 0 {
        return err_invalid_cff_table
    }
    p.call_stack.top -= 1
    let o = p.call_stack.a[p.call_stack.top].offset
    let n = p.call_stack.a[p.call_stack.top].length
    let (buf, err) = p.type2_charstrings.b.view(&p.type2_charstrings.f.src, (o as integer), (n as integer))
    if err != nil {
        return err
    }
    p.instructions = buf
    p.instr_offset = o
    p.instr_length = n
    return nil
}

function t2_c_endchar(mutable p: &PsInterpreter) -> Error {
    t2_c_read_width(p, 0)
    if (p.arg_stack.top != 0) or p.has_more_instructions() {
        if p.arg_stack.top == 4 {
            return err_unsupported_type2_charstring
        }
        return err_invalid_cff_table
    }
    p.type2_charstrings.close_path()
    p.type2_charstrings.ended = true
    return nil
}
