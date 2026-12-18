// Copyright 2019 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

//x:generate go run gen.go

// Package ccitt implements a CCITT (fax) image decoder.
//
// # Security Considerations
//
// This package is not hardened against malicious inputs.
// Crashes, excessive CPU or memory consumption, or similar misbehavior
// caused by malicious or corrupt inputs will be handled as ordinary bugs,
// not vulnerabilities.

module ccitt

import encoding.binary
import errors
import image
import io
import math.bits

let err_incomplete_code = errors::new("ccitt: incomplete code")
let err_invalid_bounds = errors::new("ccitt: invalid bounds")
let err_invalid_code = errors::new("ccitt: invalid code")
let err_invalid_mode = errors::new("ccitt: invalid mode")
let err_invalid_offset = errors::new("ccitt: invalid offset")
let err_missing_eol = errors::new("ccitt: missing End-of-Line")
let err_run_length_overflows_width = errors::new("ccitt: run length overflows width")
let err_run_length_too_long = errors::new("ccitt: run length too long")
let err_unsupported_mode = errors::new("ccitt: unsupported mode")
let err_unsupported_sub_format = errors::new("ccitt: unsupported sub-format")
let err_unsupported_width = errors::new("ccitt: unsupported width")

// Order specifies the bit ordering in a CCITT data stream.
export type Order = uint32

// LSB means Least Significant Bits first.
export const LSB: Order = 0
// MSB means Most Significant Bits first.
export const MSB: Order = 1

// SubFormat represents that the CCITT format consists of a number of
// sub-formats. Decoding or encoding a CCITT data stream requires knowing the
// sub-format context. It is not represented in the data stream per se.
export type SubFormat = uint32

export const GROUP3: SubFormat = 0
export const GROUP4: SubFormat = 1

// AutoDetectHeight is passed as the height argument to NewReader to indicate
// that the image height (the number of rows) is not known in advance.
export const AUTO_DETECT_HEIGHT = -1

// Options are optional parameters.
export struct Options {
    export align: boolean `json:"Align" xml:"Align,xdefault"`,
    export invert: boolean `json:"Invert" xml:"Invert,xdefault"`,
}

// maxWidth is the maximum (inclusive) supported width. This is a limitation of
// this implementation, to guard against integer overflow, and not anything
// inherent to the CCITT format.
const MAX_WIDTH = 1 << 20

function invert_bytes(mutable b: [byte]) {
    for (i, c) in b {
        b[i] = ~c
    }
}

function reverse_bits_within_bytes(mutable b: [byte]) {
    for (i, c) in b {
        b[i] = bits::reverse8(c)
    }
}

// highBits writes to dst (1 bit per pixel, most significant bit first) the
// high (0x80) bits from src (1 byte per pixel). It returns the number of bytes
// written and read such that dst[:d] is the packed form of src[:s].
//
// For example, if src starts with the 8 bytes [0x7D, 0x7E, 0x7F, 0x80, 0x81,
// 0x82, 0x00, 0xFF] then 0x1D will be written to dst[0].
//
// If src has (8 * len(dst)) or more bytes then only len(dst) bytes are
// written, (8 * len(dst)) bytes are read, and invert is ignored.
//
// Otherwise, if len(src) is not a multiple of 8 then the final byte written to
// dst is padded with 1 bits (if invert is true) or 0 bits. If inverted, the 1s
// are typically temporary, e.g. they will be flipped back to 0s by an
// invertBytes call in the highBits caller, reader.Read.
function high_bits(mutable dst: [byte], mutable src: [byte], invert: boolean) -> (integer, integer) {
    let mutable d: integer = 0
    _ = d
    let mutable s: integer = 0
    _ = s
    let mutable n = src.length() / 8
    if n > dst.length() {
        n = dst.length()
    }
    let mutable dst_n = dst[..<n]
    for i in 0..<dst_n.length() {
        let src8 = src[i * 8..<(i * 8) + 8]
        dst_n[i] = ((src8[0] & 0x80) >> 0) | ((src8[1] & 0x80) >> 1) | ((src8[2] & 0x80) >> 2) | ((src8[3] & 0x80) >> 3) | ((src8[4] & 0x80) >> 4) | ((src8[5] & 0x80) >> 5) | ((src8[6] & 0x80) >> 6) | ((src8[7] & 0x80) >> 7)
    }
    (d, s) = (n, 8 * n)
    (dst, src) = (dst[d..], src[s..])
    if (dst.length() > 0) and (src.length() > 0) {
        let mutable dst_byte = (0 as byte)
        if invert {
            dst_byte = 0xFF >> (src.length() as uint)
        }
        for (n_1, src_byte) in src {
            dst_byte |= (src_byte & 0x80) >> (n_1 as uint)
        }
        dst[0] = dst_byte
        (d, s) = (d + 1, s + src.length())
    }
    return (d, s)
}

struct BitReader {
    r: io::Reader,
    read_err: Error,
    order: Order,
    bits: uint64,
    n_bits: uint32,
    br: uint32,
    bw: uint32,
    bytes: [uint8; 1024],
}

function (mutable b: &BitReader).align_to_byte_boundary() {
    let n = b.n_bits & 7
    b.bits <<= n
    b.n_bits -= n
}

// nextBitMaxNBits is the maximum possible value of bitReader.nBits after a
// bitReader.nextBit call, provided that bitReader.nBits was not more than this
// value before that call.
//
// Note that the decode function can unread bits, which can temporarily set the
// bitReader.nBits value above nextBitMaxNBits.
const NEXT_BIT_MAX_N_BITS = 31

function (mutable b: &BitReader).next_bit() -> (uint64, Error) {
    loop {
        if b.n_bits > 0 {
            let bit = b.bits >> 63
            b.bits <<= 1
            b.n_bits -= 1
            return (bit, nil)
        }
        {
            let available = b.bw - b.br
            if available >= 4 {
                b.bits = (binary::big_endian.uint32(b.bytes[b.br..]) as uint64) << 32
                b.br += 4
                b.n_bits = 32
                continue
            } else if available > 0 {
                b.bits = (b.bytes[b.br] as uint64) << (7 * 8)
                b.br += 1
                b.n_bits = 8
                continue
            }
        }
        if b.read_err != nil {
            return (0, b.read_err)
        }
        let (n, err) = b.r.read(b.bytes[..])
        b.br = 0
        b.bw = (n as uint32)
        b.read_err = err
        if b.order != MSB {
            reverse_bits_within_bytes(b.bytes[..<b.bw])
        }
    }
}

function decode(mutable b: &BitReader, decode_table: [[int16; 2]]) -> (uint32, Error) {
    let (mutable n_bits_read, mutable bits_read, mutable state) = ((0 as uint32), (0 as uint64), (1 as int32))
    loop {
        let (bit, mutable err) = b.next_bit()
        if err != nil {
            if err == io::eof {
                err = err_incomplete_code
            }
            return (0, err)
        }
        bits_read |= bit << (63 - n_bits_read)
        n_bits_read += 1
        state = (decode_table[state][bit & 1] as int32)
        if state < 0 {
            return (((~state) as uint32), nil)
        } else if state == 0 {
            b.bits = (b.bits >> n_bits_read) | bits_read
            b.n_bits += n_bits_read
            return (0, err_invalid_code)
        }
    }
}

// decodeEOL decodes the 12-bit EOL code 0000_0000_0001.
function decode_eol(mutable b: &BitReader) -> Error {
    let (mutable n_bits_read, mutable bits_read) = ((0 as uint32), (0 as uint64))
    loop {
        let (bit, mutable err) = b.next_bit()
        if err != nil {
            if err == io::eof {
                err = err_missing_eol
            }
            return err
        }
        bits_read |= bit << (63 - n_bits_read)
        n_bits_read += 1
        if n_bits_read < 12 {
            if (bit & 1) == 0 {
                continue
            }
        } else if (bit & 1) != 0 {
            return nil
        }
        b.bits = (b.bits >> n_bits_read) | bits_read
        b.n_bits += n_bits_read
        return err_missing_eol
    }
}

struct Reader {
    br: BitReader,
    sub_format: SubFormat,
    width: integer,
    rows_remaining: integer,
    curr: [byte],
    prev: [byte],
    ri: integer,
    wi: integer,
    align: boolean,
    invert: boolean,
    at_start_of_row: boolean,
    pen_color_is_white: boolean,
    seen_start_of_image: boolean,
    truncated: boolean,
    read_err: Error,
}

export function (mutable z: &Reader).read(mutable p: [byte]) -> (integer, Error) {
    if z.read_err != nil {
        return (0, z.read_err)
    }
    let original_p = p
    while p.length() > 0 {
        if z.curr == nil {
            if not z.seen_start_of_image {
                {
                    z.read_err = z.start_decode()
                    if z.read_err != nil {
                        break
                    }
                }
                z.at_start_of_row = true
            }
            z.curr = ([byte])::with_length(z.width)
        }
        if z.at_start_of_row {
            if z.rows_remaining < 0 {
                if z.align and (z.sub_format == GROUP4) {
                    z.br.align_to_byte_boundary()
                }
                {
                    let err = z.decode_eol()
                    if err == err_missing_eol {
                    } else if err != nil {
                        z.read_err = err
                        break
                    } else {
                        {
                            z.read_err = z.finish_decode(true)
                            if z.read_err != nil {
                                break
                            }
                        }
                        z.read_err = io::eof
                        break
                    }
                }
            } else if z.rows_remaining == 0 {
                {
                    z.read_err = z.finish_decode(false)
                    if z.read_err != nil {
                        break
                    }
                }
                z.read_err = io::eof
                break
            } else {
                z.rows_remaining -= 1
            }
            {
                z.read_err = z.decode_row(z.rows_remaining == 0)
                if z.read_err != nil {
                    break
                }
            }
        }
        let (pack_d, pack_s) = high_bits(p, z.curr[z.ri..], z.invert)
        p = p[pack_d..]
        z.ri += pack_s
        if z.ri == z.curr.length() {
            (z.ri, z.curr, z.prev) = (0, z.prev, z.curr)
            z.at_start_of_row = true
        }
    }
    let n = original_p.length() - p.length()
    if z.invert {
        invert_bytes(original_p[..<n])
    }
    return (n, z.read_err)
}

function (z: &Reader).pen_color() -> byte {
    if z.pen_color_is_white {
        return 0xFF
    }
    return 0x00
}

function (mutable z: &Reader).start_decode() -> Error {
    when z.sub_format is {
        GROUP3 => {
            {
                let err = z.decode_eol()
                if err != nil {
                    return err
                }
            }
        }
        GROUP4 => {
        }
        _ => {
            return err_unsupported_sub_format
        }
    }
    z.seen_start_of_image = true
    return nil
}

function (mutable z: &Reader).finish_decode(already_seen_eol: boolean) -> Error {
    let mutable number_of_eo_ls = 0
    when z.sub_format is {
        GROUP3 => {
            if z.truncated {
                return nil
            }
            number_of_eo_ls = 5
        }
        GROUP4 => {
            let auto_detect_height = z.rows_remaining < 0
            if auto_detect_height {
            } else if z.align {
                z.br.align_to_byte_boundary()
            }
            {
                let err = z.decode_eol()
                if err != nil {
                    if (err == err_missing_eol) and not auto_detect_height {
                        z.truncated = true
                        return nil
                    }
                    return err
                }
            }
            number_of_eo_ls = 1
        }
        _ => {
            return err_unsupported_sub_format
        }
    }
    if already_seen_eol {
        number_of_eo_ls -= 1
    }
    while number_of_eo_ls > 0 {
        {
            let err_1 = z.decode_eol()
            if err_1 != nil {
                return err_1
            }
        }
        number_of_eo_ls -= 1
    }
    return nil
}

function (z: &Reader).decode_eol() -> Error {
    return decode_eol(&z.br)
}

function (mutable z: &Reader).decode_row(final_row: boolean) -> Error {
    z.wi = 0
    z.at_start_of_row = true
    z.pen_color_is_white = true
    if z.align {
        z.br.align_to_byte_boundary()
    }
    when z.sub_format is {
        GROUP3 => {
            while z.wi < z.curr.length() {
                {
                    let err = z.decode_run()
                    if err != nil {
                        return err
                    }
                }
                z.at_start_of_row = false
            }
            let err_1 = z.decode_eol()
            if final_row and (err_1 == err_missing_eol) {
                z.truncated = true
                return nil
            }
            return err_1
        }
        GROUP4 => {
            while z.wi < z.curr.length() {
                let (mode, err_2) = decode(&z.br, mode_decode_table[..])
                if err_2 != nil {
                    return err_2
                }
                let mutable rm = ReaderMode {}
                if mode < (reader_modes.length() as uint32) {
                    rm = reader_modes[mode]
                }
                if rm.function == nil {
                    return err_invalid_mode
                }
                {
                    let err_3 = rm.function(z, rm.arg)
                    if err_3 != nil {
                        return err_3
                    }
                }
                z.at_start_of_row = false
            }
            return nil
        }
    }
    return err_unsupported_sub_format
}

function (mutable z: &Reader).decode_run() -> Error {
    let mutable table = black_decode_table[..]
    if z.pen_color_is_white {
        table = white_decode_table[..]
    }
    let mutable total = 0
    loop {
        let (n, err) = decode(&z.br, table)
        if err != nil {
            return err
        }
        if n > MAX_WIDTH {
            panic("unreachable")
        }
        total += (n as integer)
        if total > MAX_WIDTH {
            return err_run_length_too_long
        }
        if n <= 0x3F {
            break
        }
    }
    if total > (z.curr.length() - z.wi) {
        return err_run_length_overflows_width
    }
    let mutable dst = z.curr[z.wi..<z.wi + total]
    let pen_color = z.pen_color()
    for i in 0..<dst.length() {
        dst[i] = pen_color
    }
    z.wi += total
    z.pen_color_is_white = not z.pen_color_is_white
    return nil
}

const FIND_B1 = false
const FIND_B2 = true

// findB finds either the b1 or b2 value.
function (z: &Reader).find_b(which_b: boolean) -> integer {
    if z.prev.length() != z.curr.length() {
        return z.curr.length()
    }
    let mutable i = z.wi
    if z.at_start_of_row {
        while (i < z.prev.length()) and (z.prev[i] == 0xFF) {
            i += 1
        }
        if which_b == FIND_B2 {
            while (i < z.prev.length()) and (z.prev[i] == 0x00) {
                i += 1
            }
        }
        return i
    }
    let opposite_color = ~z.pen_color()
    while (i < z.prev.length()) and (z.prev[i] == opposite_color) {
        i += 1
    }
    let pen_color = ~opposite_color
    while (i < z.prev.length()) and (z.prev[i] == pen_color) {
        i += 1
    }
    if which_b == FIND_B2 {
        let opposite_color_1 = ~pen_color
        while (i < z.prev.length()) and (z.prev[i] == opposite_color_1) {
            i += 1
        }
    }
    return i
}

struct ReaderMode {
    function: (z: &Reader, arg: integer) -> Error,
    arg: integer,
}

let reader_modes = ([ReaderMode]) { MODE_PASS: ReaderMode { function: reader_mode_pass }, MODE_H: ReaderMode { function: reader_mode_h }, MODE_V0: ReaderMode { function: reader_mode_v, arg: +0 }, MODE_VR1: ReaderMode { function: reader_mode_v, arg: +1 }, MODE_VR2: ReaderMode { function: reader_mode_v, arg: +2 }, MODE_VR3: ReaderMode { function: reader_mode_v, arg: +3 }, MODE_VL1: ReaderMode { function: reader_mode_v, arg: -1 }, MODE_VL2: ReaderMode { function: reader_mode_v, arg: -2 }, MODE_VL3: ReaderMode { function: reader_mode_v, arg: -3 }, MODE_EXT: ReaderMode { function: reader_mode_ext } }

function reader_mode_pass(mutable z: &Reader, arg: integer) -> Error {
    let b2 = z.find_b(FIND_B2)
    if (b2 < z.wi) or (z.curr.length() < b2) {
        return err_invalid_offset
    }
    let mutable dst = z.curr[z.wi..<b2]
    let pen_color = z.pen_color()
    for i in 0..<dst.length() {
        dst[i] = pen_color
    }
    z.wi = b2
    return nil
}

function reader_mode_h(z: &Reader, arg: integer) -> Error {
    {
        let mutable i = 0
        while i < 2 {
            {
                let err = z.decode_run()
                if err != nil {
                    return err
                }
            }
            i += 1
        }
    }
    return nil
}

function reader_mode_v(mutable z: &Reader, arg: integer) -> Error {
    let a1 = z.find_b(FIND_B1) + arg
    if (a1 < z.wi) or (z.curr.length() < a1) {
        return err_invalid_offset
    }
    let mutable dst = z.curr[z.wi..<a1]
    let pen_color = z.pen_color()
    for i in 0..<dst.length() {
        dst[i] = pen_color
    }
    z.wi = a1
    z.pen_color_is_white = not z.pen_color_is_white
    return nil
}

function reader_mode_ext(z: &Reader, arg: integer) -> Error {
    return err_unsupported_mode
}

// DecodeIntoGray decodes the CCITT-formatted data in r into dst.
//
// It returns an error if dst's width and height don't match the implied width
// and height of CCITT-formatted data.
export function decode_into_gray(dst: &image::Gray, r: io::Reader, order: Order, sf: SubFormat, opts: &Options) -> Error {
    let bounds = dst.bounds()
    if (bounds.dx() < 0) or (bounds.dy() < 0) {
        return err_invalid_bounds
    }
    if bounds.dx() > MAX_WIDTH {
        return err_unsupported_width
    }
    let mutable z = Reader { br: BitReader { r: r, order: order }, sub_format: sf, align: (opts != nil) and opts.align, invert: (opts != nil) and opts.invert, width: bounds.dx() }
    {
        let err = z.start_decode()
        if err != nil {
            return err
        }
    }
    let width = bounds.dx()
    {
        let mutable y = bounds.min.y
        while y < bounds.max.y {
            let p = (y - bounds.min.y) * dst.stride
            z.curr = dst.pix[p..<p + width]
            {
                let err_1 = z.decode_row((y + 1) == bounds.max.y)
                if err_1 != nil {
                    return err_1
                }
            }
            (z.curr, z.prev) = (nil, z.curr)
            y += 1
        }
    }
    {
        let err_2 = z.finish_decode(false)
        if err_2 != nil {
            return err_2
        }
    }
    if z.invert {
        {
            let mutable y_1 = bounds.min.y
            while y_1 < bounds.max.y {
                let p_1 = (y_1 - bounds.min.y) * dst.stride
                invert_bytes(dst.pix[p_1..<p_1 + width])
                y_1 += 1
            }
        }
    }
    return nil
}

// NewReader returns an io.Reader that decodes the CCITT-formatted data in r.
// The resultant byte stream is one bit per pixel (MSB first), with 1 meaning
// white and 0 meaning black. Each row in the result is byte-aligned.
//
// A negative height, such as passing AutoDetectHeight, means that the image
// height is not known in advance. A negative width is invalid.
export function new_reader(r: io::Reader, order: Order, sf: SubFormat, width: integer, height: integer, opts: &Options) -> io::Reader {
    let mutable read_err = (nil as Error)
    if width < 0 {
        read_err = err_invalid_bounds
    } else if width > MAX_WIDTH {
        read_err = err_unsupported_width
    }
    return &Reader { br: BitReader { r: r, order: order }, sub_format: sf, align: (opts != nil) and opts.align, invert: (opts != nil) and opts.invert, width: width, rows_remaining: height, read_err: read_err }
}
