// Copyright 2011 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

// Package tiff implements a TIFF image decoder and encoder.
//
// The TIFF specification is at http://partners.adobe.com/public/developer/en/tiff/TIFF6.pdf

module tiff

import bytes
import compress.zlib
import encoding.binary
import fmt
import image
import image.color
import io
import math
import "golang.org/x/image/ccitt"
import "golang.org/x/image/internal/safemath"
import "golang.org/x/image/tiff/lzw"

// A FormatError reports that the input is not a valid TIFF image.
export type FormatError = string

export function (e: FormatError).error() -> string {
    return "tiff: invalid format: " + (e as string)
}

// An UnsupportedError reports that the input uses a valid but
// unimplemented feature.
export type UnsupportedError = string

export function (e: UnsupportedError).error() -> string {
    return "tiff: unsupported feature: " + (e as string)
}

let err_no_pixels = ("not enough pixel data" as FormatError)
let err_invalid_color_index = ("invalid color index" as FormatError)

const MAX_CHUNK_SIZE = 10 << 20

// safeReadAt is a verbatim copy of internal/saferio.ReadDataAt from the
// standard library, which is used to read data from a reader using a length
// provided by untrusted data, without allocating the entire slice ahead of time
// if it is large (>maxChunkSize). This allows us to avoid allocating giant
// slices before learning that we can't actually read that much data from the
// reader.
function safe_read_at(r: io::ReaderAt, mutable n: uint64, mutable off: int64) -> ([byte], Error) {
    if ((n as int64) < 0) or (n != ((n as integer) as uint64)) {
        return (nil, io::err_unexpected_eof)
    }
    if n < MAX_CHUNK_SIZE {
        let mutable buf = ([byte])::with_length(n)
        let (_, err) = r.read_at(buf, off)
        if err != nil {
            if (err != io::eof) or (n > 0) {
                return (nil, err)
            }
        }
        return (buf, nil)
    }
    let mutable buf_1: [byte] = nil
    let buf1 = ([byte])::with_length(MAX_CHUNK_SIZE)
    while n > 0 {
        let mutable next = n
        if next > MAX_CHUNK_SIZE {
            next = MAX_CHUNK_SIZE
        }
        let (_, err_1) = r.read_at(buf1[..<next], off)
        if err_1 != nil {
            return (nil, err_1)
        }
        buf_1 = buf_1.extend(buf1[..<next])
        n -= next
        off += (next as int64)
    }
    return (buf_1, nil)
}

struct Decoder {
    r: io::ReaderAt,
    byte_order: binary::ByteOrder,
    config: image::Config,
    mode: ImageMode,
    bpp: uint,
    features: {integer: [uint]},
    ifd: {integer: [byte; IFD_LEN]},
    palette: [color::Color],
    buf: [byte],
    off: integer,
    v: uint32,
    nbits: uint,
}

// firstVal returns the first uint of the features entry with the given tag,
// or 0 if the tag does not exist.
function (d: &Decoder).first_val(tag: integer) -> uint {
    let f = d.features[tag]
    if f.length() == 0 {
        return 0
    }
    return f[0]
}

// firstIntVal returns the first int of the features entry with the given tag,
// or 0 if the tag does not exist.
// If the tag overflows an int, it returns an error.
function (d: &Decoder).first_int_val(tag: integer) -> (integer, Error) {
    let v = d.first_val(tag)
    if v > math::MAX_INT {
        return (0, ("IFD value too large" as FormatError))
    }
    return ((v as integer), nil)
}

// ifdUint decodes the IFD entry in p, which must be of the Byte, Short
// or Long type, and returns the decoded uint values.
//
// maxCount limits the number of values.
// If the entry contains more than maxCount values, only the first maxCount are parsed.
function (d: &Decoder).ifd_uint(p: [byte], max_count: integer) -> ([uint], Error) {
    let mutable u: [uint] = nil
    _ = u
    let mutable err: Error = nil
    _ = err
    let mutable raw: [byte] = nil
    if p.length() < IFD_LEN {
        return (nil, ("bad IFD entry" as FormatError))
    }
    let datatype = d.byte_order.uint16(p[2..<4])
    {
        let dt = (datatype as integer)
        if (dt <= 0) or (dt >= lengths.length()) {
            return (nil, ("IFD entry datatype" as UnsupportedError))
        }
    }
    let count = d.byte_order.uint32(p[4..<8])
    if count > (math::MAX_INT32 / lengths[datatype]) {
        return (nil, ("IFD data too large" as FormatError))
    }
    let truncated_count = min((count as integer), max_count)
    {
        let datalen = lengths[datatype] * count
        if datalen > 4 {
            let truncated_len = (lengths[datatype] as uint64) * (truncated_count as uint64)
            (raw, err) = safe_read_at(d.r, truncated_len, (d.byte_order.uint32(p[8..<12]) as int64))
        } else {
            raw = p[8..<8 + datalen]
        }
    }
    if err != nil {
        return (nil, err)
    }
    u = ([uint])::with_length(truncated_count)
    when datatype is {
        DT_BYTE => {
            for i in 0..<u.length() {
                u[i] = (raw[i] as uint)
            }
        }
        DT_SHORT => {
            for i_1 in 0..<u.length() {
                u[i_1] = (d.byte_order.uint16(raw[2 * i_1..<2 * (i_1 + 1)]) as uint)
            }
        }
        DT_LONG => {
            for i_2 in 0..<u.length() {
                u[i_2] = (d.byte_order.uint32(raw[4 * i_2..<4 * (i_2 + 1)]) as uint)
            }
        }
        _ => {
            return (nil, ("data type" as UnsupportedError))
        }
    }
    return (u, nil)
}

// parseIFDOffsets parses an IFD entry stored in d.ifd using ifdUint.
// For IFD entries which can be large, we delay reading and parsing the entry
// until we know the image size, which lets us set reasonable bounds on the IFD entry.
function (d: &Decoder).parse_ifd_offsets(tag: integer, max_count: integer) -> ([uint], Error) {
    let (p, ok) = d.ifd[tag]
    if not ok {
        return (nil, nil)
    }
    return d.ifd_uint(p[..], max_count)
}

// parseIFD decides whether the IFD entry in p is "interesting" and
// stows away the data in the decoder. It returns the tag number of the
// entry and an error, if any.
function (mutable d: &Decoder).parse_ifd(p: [byte]) -> (integer, Error) {
    const SMALL_ENTRY_MAX_COUNT = 16
    let tag = d.byte_order.uint16(p[0..<2])
    when tag is {
        T_BITS_PER_SAMPLE | T_EXTRA_SAMPLES | T_PHOTOMETRIC_INTERPRETATION | T_COMPRESSION | T_PREDICTOR | T_ROWS_PER_STRIP | T_TILE_WIDTH | T_TILE_LENGTH | T_IMAGE_LENGTH | T_IMAGE_WIDTH | T_FILL_ORDER | T_T4_OPTIONS | T_T6_OPTIONS => {
            let (val, err) = d.ifd_uint(p, SMALL_ENTRY_MAX_COUNT)
            if err != nil {
                return (0, err)
            }
            d.features[(tag as integer)] = val
        }
        T_STRIP_OFFSETS | T_STRIP_BYTE_COUNTS | T_TILE_OFFSETS | T_TILE_BYTE_COUNTS => {
            let v: [byte; IFD_LEN] = ([byte; IFD_LEN])::zero()
            v[..].copy_from(p)
            d.ifd[(tag as integer)] = v
        }
        T_COLOR_MAP => {
            const MAX_COLORS = 256
            let (val_1, err_1) = d.ifd_uint(p, (3 * MAX_COLORS) + 1)
            if err_1 != nil {
                return (0, err_1)
            }
            let numcolors = val_1.length() / 3
            if ((val_1.length() % 3) != 0) or (numcolors <= 0) or (numcolors > MAX_COLORS) {
                return (0, ("bad ColorMap length" as FormatError))
            }
            d.palette = ([color::Color])::with_length(numcolors)
            {
                let mutable i = 0
                while i < numcolors {
                    d.palette[i] = color::RGBA64 { r: (val_1[i] as uint16), g: (val_1[i + numcolors] as uint16), b: (val_1[i + (2 * numcolors)] as uint16), a: 0xffff }
                    i += 1
                }
            }
        }
        T_SAMPLE_FORMAT => {
            let (val_2, err_2) = d.ifd_uint(p, SMALL_ENTRY_MAX_COUNT)
            if err_2 != nil {
                return (0, err_2)
            }
            for v_1 in val_2 {
                if v_1 != 1 {
                    return (0, ("sample format" as UnsupportedError))
                }
            }
        }
    }
    return ((tag as integer), nil)
}

// readBits reads n bits from the internal buffer starting at the current offset.
function (mutable d: &Decoder).read_bits(n: uint) -> (uint32, boolean) {
    while d.nbits < n {
        d.v <<= 8
        if d.off >= d.buf.length() {
            return (0, false)
        }
        d.v |= (d.buf[d.off] as uint32)
        d.off += 1
        d.nbits += 8
    }
    d.nbits -= n
    let rv = d.v >> d.nbits
    d.v &= ~(rv << d.nbits)
    return (rv, true)
}

// flushBits discards the unread bits in the buffer used by readBits.
// It is used at the end of a line.
function (mutable d: &Decoder).flush_bits() {
    d.v = 0
    d.nbits = 0
}

// minInt returns the smaller of x or y.
function min_int(a: integer, b: integer) -> integer {
    if a <= b {
        return a
    }
    return b
}

// decode decodes the raw data of an image.
// It reads from d.buf and writes the strip or tile into dst.
function (mutable d: &Decoder).decode(dst: image::Image, xmin: integer, ymin: integer, xmax: integer, ymax: integer) -> Error {
    d.off = 0
    if d.first_val(T_PREDICTOR) == PR_HORIZONTAL {
        when d.bpp is {
            16 => {
                let mutable off: integer = 0
                let n = 2 * d.features[T_BITS_PER_SAMPLE].length()
                {
                    let mutable y = ymin
                    while y < ymax {
                        off += n
                        {
                            let mutable x = 0
                            while x < ((xmax - xmin - 1) * n) {
                                if (off + 2) > d.buf.length() {
                                    return err_no_pixels
                                }
                                let v0 = d.byte_order.uint16(d.buf[off - n..<(off - n) + 2])
                                let v1 = d.byte_order.uint16(d.buf[off..<off + 2])
                                d.byte_order.put_uint16(d.buf[off..<off + 2], v1 + v0)
                                off += 2
                                x += 2
                            }
                        }
                        y += 1
                    }
                }
            }
            8 => {
                let mutable off_1: integer = 0
                let n_1 = 1 * d.features[T_BITS_PER_SAMPLE].length()
                {
                    let mutable y_1 = ymin
                    while y_1 < ymax {
                        off_1 += n_1
                        {
                            let mutable x_1 = 0
                            while x_1 < ((xmax - xmin - 1) * n_1) {
                                if off_1 >= d.buf.length() {
                                    return err_no_pixels
                                }
                                d.buf[off_1] += d.buf[off_1 - n_1]
                                off_1 += 1
                                x_1 += 1
                            }
                        }
                        y_1 += 1
                    }
                }
            }
            1 => {
                return ("horizontal predictor with 1 BitsPerSample" as UnsupportedError)
            }
        }
    }
    let calc_row_bytes = function(xmin_1: integer, xmax_1: integer, num_samples: integer, bits_per_sample: uint) -> integer {
        return ((((((xmax_1 - xmin_1) as int64) * (num_samples as int64) * (bits_per_sample as int64)) + 7) / 8) as integer)
    }
    let calc_row_off = function(y_2: integer, ymin_1: integer, row_bytes: integer) -> integer {
        return (y_2 - ymin_1) * row_bytes
    }
    let r_max_x = min_int(xmax, dst.bounds().max.x)
    let r_max_y = min_int(ymax, dst.bounds().max.y)
    when d.mode is {
        M_GRAY | M_GRAY_INVERT => {
            let row_bytes_1 = calc_row_bytes(xmin, xmax, 1, d.bpp)
            if d.bpp == 16 {
                let mutable img = assert_as<&image::Gray16>(dst)
                {
                    let mutable y_3 = ymin
                    while y_3 < r_max_y {
                        d.off = calc_row_off(y_3, ymin, row_bytes_1)
                        {
                            let mutable x_2 = xmin
                            while x_2 < r_max_x {
                                if (d.off + 2) > d.buf.length() {
                                    return err_no_pixels
                                }
                                let mutable v = d.byte_order.uint16(d.buf[d.off..<d.off + 2])
                                d.off += 2
                                if d.mode == M_GRAY_INVERT {
                                    v = 0xffff - v
                                }
                                img.set_gray16(x_2, y_3, color::Gray16 { y: v })
                                x_2 += 1
                            }
                        }
                        y_3 += 1
                    }
                }
            } else {
                let mutable img_1 = assert_as<&image::Gray>(dst)
                let max_1 = (((1 << d.bpp) - 1) as uint32)
                {
                    let mutable y_4 = ymin
                    while y_4 < r_max_y {
                        d.off = calc_row_off(y_4, ymin, row_bytes_1)
                        d.flush_bits()
                        {
                            let mutable x_3 = xmin
                            while x_3 < r_max_x {
                                let (mutable v_1, ok) = d.read_bits(d.bpp)
                                if not ok {
                                    return err_no_pixels
                                }
                                v_1 = (v_1 * 0xff) / max_1
                                if d.mode == M_GRAY_INVERT {
                                    v_1 = 0xff - v_1
                                }
                                img_1.set_gray(x_3, y_4, color::Gray { y: (v_1 as uint8) })
                                x_3 += 1
                            }
                        }
                        y_4 += 1
                    }
                }
            }
        }
        M_PALETTED => {
            let mutable img_2 = assert_as<&image::Paletted>(dst)
            let p_len = d.palette.length()
            let row_bytes_2 = calc_row_bytes(xmin, xmax, 1, d.bpp)
            {
                let mutable y_5 = ymin
                while y_5 < r_max_y {
                    d.off = calc_row_off(y_5, ymin, row_bytes_2)
                    d.flush_bits()
                    {
                        let mutable x_4 = xmin
                        while x_4 < r_max_x {
                            let (mutable v_2, ok_1) = d.read_bits(d.bpp)
                            if not ok_1 {
                                return err_no_pixels
                            }
                            let idx = (v_2 as uint8)
                            if (idx as integer) >= p_len {
                                return err_invalid_color_index
                            }
                            img_2.set_color_index(x_4, y_5, idx)
                            x_4 += 1
                        }
                    }
                    y_5 += 1
                }
            }
        }
        M_RGB => {
            let row_bytes_3 = calc_row_bytes(xmin, xmax, 3, d.bpp)
            if d.bpp == 16 {
                let mutable img_3 = assert_as<&image::RGBA64>(dst)
                {
                    let mutable y_6 = ymin
                    while y_6 < r_max_y {
                        d.off = calc_row_off(y_6, ymin, row_bytes_3)
                        {
                            let mutable x_5 = xmin
                            while x_5 < r_max_x {
                                if (d.off + 6) > d.buf.length() {
                                    return err_no_pixels
                                }
                                let r = d.byte_order.uint16(d.buf[d.off + 0..<d.off + 2])
                                let g = d.byte_order.uint16(d.buf[d.off + 2..<d.off + 4])
                                let b = d.byte_order.uint16(d.buf[d.off + 4..<d.off + 6])
                                d.off += 6
                                img_3.set_rgba64(x_5, y_6, color::RGBA64 { r: r, g: g, b: b, a: 0xffff })
                                x_5 += 1
                            }
                        }
                        y_6 += 1
                    }
                }
            } else {
                let mutable img_4 = assert_as<&image::RGBA>(dst)
                {
                    let mutable y_7 = ymin
                    while y_7 < r_max_y {
                        d.off = calc_row_off(y_7, ymin, row_bytes_3)
                        let min_1 = img_4.pix_offset(xmin, y_7)
                        let max_2 = img_4.pix_offset(r_max_x, y_7)
                        let mutable off_2 = (y_7 - ymin) * (xmax - xmin) * 3
                        {
                            let mutable i = min_1
                            while i < max_2 {
                                if (off_2 + 3) > d.buf.length() {
                                    return err_no_pixels
                                }
                                img_4.pix[i + 0] = d.buf[off_2 + 0]
                                img_4.pix[i + 1] = d.buf[off_2 + 1]
                                img_4.pix[i + 2] = d.buf[off_2 + 2]
                                img_4.pix[i + 3] = 0xff
                                off_2 += 3
                                i += 4
                            }
                        }
                        y_7 += 1
                    }
                }
            }
        }
        M_NRGBA => {
            let row_bytes_4 = calc_row_bytes(xmin, xmax, 4, d.bpp)
            if d.bpp == 16 {
                let mutable img_5 = assert_as<&image::NRGBA64>(dst)
                {
                    let mutable y_8 = ymin
                    while y_8 < r_max_y {
                        d.off = calc_row_off(y_8, ymin, row_bytes_4)
                        {
                            let mutable x_6 = xmin
                            while x_6 < r_max_x {
                                if (d.off + 8) > d.buf.length() {
                                    return err_no_pixels
                                }
                                let r_1 = d.byte_order.uint16(d.buf[d.off + 0..<d.off + 2])
                                let g_1 = d.byte_order.uint16(d.buf[d.off + 2..<d.off + 4])
                                let b_1 = d.byte_order.uint16(d.buf[d.off + 4..<d.off + 6])
                                let a = d.byte_order.uint16(d.buf[d.off + 6..<d.off + 8])
                                d.off += 8
                                img_5.set_nrgba64(x_6, y_8, color::NRGBA64 { r: r_1, g: g_1, b: b_1, a: a })
                                x_6 += 1
                            }
                        }
                        y_8 += 1
                    }
                }
            } else {
                let mutable img_6 = assert_as<&image::NRGBA>(dst)
                {
                    let mutable y_9 = ymin
                    while y_9 < r_max_y {
                        let min_2 = img_6.pix_offset(xmin, y_9)
                        let max_3 = img_6.pix_offset(r_max_x, y_9)
                        let (i0, i1) = ((y_9 - ymin) * (xmax - xmin) * 4, ((y_9 - ymin) + 1) * (xmax - xmin) * 4)
                        if i1 > d.buf.length() {
                            return err_no_pixels
                        }
                        img_6.pix[min_2..<max_3].copy_from(d.buf[i0..<i1])
                        y_9 += 1
                    }
                }
            }
        }
        M_RGBA => {
            let row_bytes_5 = calc_row_bytes(xmin, xmax, 4, d.bpp)
            if d.bpp == 16 {
                let mutable img_7 = assert_as<&image::RGBA64>(dst)
                {
                    let mutable y_10 = ymin
                    while y_10 < r_max_y {
                        d.off = calc_row_off(y_10, ymin, row_bytes_5)
                        {
                            let mutable x_7 = xmin
                            while x_7 < r_max_x {
                                if (d.off + 8) > d.buf.length() {
                                    return err_no_pixels
                                }
                                let r_2 = d.byte_order.uint16(d.buf[d.off + 0..<d.off + 2])
                                let g_2 = d.byte_order.uint16(d.buf[d.off + 2..<d.off + 4])
                                let b_2 = d.byte_order.uint16(d.buf[d.off + 4..<d.off + 6])
                                let a_1 = d.byte_order.uint16(d.buf[d.off + 6..<d.off + 8])
                                d.off += 8
                                img_7.set_rgba64(x_7, y_10, color::RGBA64 { r: r_2, g: g_2, b: b_2, a: a_1 })
                                x_7 += 1
                            }
                        }
                        y_10 += 1
                    }
                }
            } else {
                let mutable img_8 = assert_as<&image::RGBA>(dst)
                {
                    let mutable y_11 = ymin
                    while y_11 < r_max_y {
                        let min_3 = img_8.pix_offset(xmin, y_11)
                        let max_4 = img_8.pix_offset(r_max_x, y_11)
                        let (i0_1, i1_1) = ((y_11 - ymin) * (xmax - xmin) * 4, ((y_11 - ymin) + 1) * (xmax - xmin) * 4)
                        if i1_1 > d.buf.length() {
                            return err_no_pixels
                        }
                        img_8.pix[min_3..<max_4].copy_from(d.buf[i0_1..<i1_1])
                        y_11 += 1
                    }
                }
            }
        }
    }
    return nil
}

// maxBytesPerPixel is the maximum possible bytes-per-pixel,
// used for conservative bounds checking.
const MAX_BYTES_PER_PIXEL = 8

function new_decoder(r: io::Reader) -> (&Decoder, Error) {
    let mutable d = &Decoder { r: new_reader_at(r), features: ({integer: [uint]})::new(), ifd: ({integer: [byte; IFD_LEN]})::new() }
    let mutable p = ([byte])::with_length(8)
    {
        let (_, mutable err) = d.r.read_at(p, 0)
        if err != nil {
            if err == io::eof {
                err = io::err_unexpected_eof
            }
            return (nil, err)
        }
    }
    when (p[0..<4] as string) is {
        LE_HEADER => {
            d.byte_order = binary::little_endian
        }
        BE_HEADER => {
            d.byte_order = binary::big_endian
        }
        _ => {
            return (nil, ("malformed header" as FormatError))
        }
    }
    let ifd_offset = (d.byte_order.uint32(p[4..<8]) as int64)
    {
        let (_, mutable err_1) = d.r.read_at(p[0..<2], ifd_offset)
        if err_1 != nil {
            return (nil, err_1)
        }
    }
    let num_items = (d.byte_order.uint16(p[0..<2]) as integer)
    let mutable err_2: Error = nil
    (p, err_2) = safe_read_at(d.r, ((IFD_LEN * num_items) as uint64), ifd_offset + 2)
    if err_2 != nil {
        return (nil, err_2)
    }
    let mutable prev_tag = -1
    {
        let mutable i = 0
        while i < p.length() {
            let (tag, mutable err_3) = d.parse_ifd(p[i..<i + IFD_LEN])
            if err_3 != nil {
                return (nil, err_3)
            }
            if tag <= prev_tag {
                return (nil, ("tags are not sorted in ascending order" as FormatError))
            }
            prev_tag = tag
            i += IFD_LEN
        }
    }
    {
        (d.config.width, err_2) = d.first_int_val(T_IMAGE_WIDTH)
        if err_2 != nil {
            return (nil, err_2)
        }
    }
    {
        (d.config.height, err_2) = d.first_int_val(T_IMAGE_LENGTH)
        if err_2 != nil {
            return (nil, err_2)
        }
    }
    if (d.config.width == 0) or (d.config.height == 0) {
        return (nil, ("zero-size image" as FormatError))
    }
    {
        let (_, ok) = safemath::mul3(d.config.width, d.config.height, MAX_BYTES_PER_PIXEL)
        if not ok {
            return (nil, ("image too large" as FormatError))
        }
    }
    {
        let (_, ok_1) = d.features[T_BITS_PER_SAMPLE]
        if not ok_1 {
            d.features[T_BITS_PER_SAMPLE] = ([uint]) { 1 }
        }
    }
    d.bpp = d.first_val(T_BITS_PER_SAMPLE)
    when d.bpp is {
        0 => {
            return (nil, ("BitsPerSample must not be 0" as FormatError))
        }
        1 | 8 | 16 => {
        }
        _ => {
            return (nil, (fmt::sprintf("BitsPerSample of %v", d.bpp) as UnsupportedError))
        }
    }
    when d.first_val(T_PHOTOMETRIC_INTERPRETATION) is {
        P_RGB => {
            if d.bpp == 16 {
                for b in d.features[T_BITS_PER_SAMPLE] {
                    if b != 16 {
                        return (nil, ("wrong number of samples for 16bit RGB" as FormatError))
                    }
                }
            } else {
                for b_1 in d.features[T_BITS_PER_SAMPLE] {
                    if b_1 != 8 {
                        return (nil, ("wrong number of samples for 8bit RGB" as FormatError))
                    }
                }
            }
            when d.features[T_BITS_PER_SAMPLE].length() is {
                3 => {
                    d.mode = M_RGB
                    if d.bpp == 16 {
                        d.config.color_model = color::rgba64_model
                    } else {
                        d.config.color_model = color::rgba_model
                    }
                }
                4 => {
                    when d.first_val(T_EXTRA_SAMPLES) is {
                        1 => {
                            d.mode = M_RGBA
                            if d.bpp == 16 {
                                d.config.color_model = color::rgba64_model
                            } else {
                                d.config.color_model = color::rgba_model
                            }
                        }
                        2 => {
                            d.mode = M_NRGBA
                            if d.bpp == 16 {
                                d.config.color_model = color::nrgba64_model
                            } else {
                                d.config.color_model = color::nrgba_model
                            }
                        }
                        _ => {
                            return (nil, ("wrong number of samples for RGB" as FormatError))
                        }
                    }
                }
                _ => {
                    return (nil, ("wrong number of samples for RGB" as FormatError))
                }
            }
        }
        P_PALETTED => {
            d.mode = M_PALETTED
            d.config.color_model = (d.palette as color::Palette)
        }
        P_WHITE_IS_ZERO => {
            d.mode = M_GRAY_INVERT
            if d.bpp == 16 {
                d.config.color_model = color::gray16_model
            } else {
                d.config.color_model = color::gray_model
            }
        }
        P_BLACK_IS_ZERO => {
            d.mode = M_GRAY
            if d.bpp == 16 {
                d.config.color_model = color::gray16_model
            } else {
                d.config.color_model = color::gray_model
            }
        }
        _ => {
            return (nil, ("color model" as UnsupportedError))
        }
    }
    if d.first_val(T_PHOTOMETRIC_INTERPRETATION) != P_RGB {
        if d.features[T_BITS_PER_SAMPLE].length() != 1 {
            return (nil, ("extra samples" as UnsupportedError))
        }
    }
    return (d, nil)
}

// DecodeConfig returns the color model and dimensions of a TIFF image without
// decoding the entire image.
export function decode_config(r: io::Reader) -> (image::Config, Error) {
    let (d, err) = new_decoder(r)
    if err != nil {
        return (image::Config {}, err)
    }
    return (d.config, nil)
}

function ccitt_fill_order(tiff_fill_order: uint) -> ccitt::Order {
    if tiff_fill_order == 2 {
        return ccitt::LSB
    }
    return ccitt::MSB
}

// Decode reads a TIFF image from r and returns it as an image.Image.
// The type of Image returned depends on the contents of the TIFF.
export function decode(mutable r: io::Reader) -> (image::Image, Error) {
    let mutable img: image::Image = nil
    _ = img
    let mutable err: Error = nil
    _ = err
    let (mutable d, _tmp) = new_decoder(r)
    err = _tmp
    if err != nil {
        return (img, err)
    }
    let mutable block_padding = false
    let mutable block_width = d.config.width
    let mutable block_height = d.config.height
    let mutable blocks_across = 1
    let mutable blocks_down = 1
    if d.config.width == 0 {
        blocks_across = 0
    }
    if d.config.height == 0 {
        blocks_down = 0
    }
    let mutable block_offsets: [uint] = nil
    let mutable block_counts: [uint] = nil
    if d.first_val(T_TILE_WIDTH) != 0 {
        block_padding = true
        {
            (block_width, err) = d.first_int_val(T_TILE_WIDTH)
            if err != nil {
                return (nil, err)
            }
        }
        {
            (block_height, err) = d.first_int_val(T_TILE_LENGTH)
            if err != nil {
                return (nil, err)
            }
        }
        if (block_width < 8) or (block_height < 8) {
            return (nil, ("tile size is too small" as FormatError))
        }
        {
            let (_, ok) = safemath::mul3(block_width, block_height, MAX_BYTES_PER_PIXEL)
            if not ok {
                return (nil, ("tile size is too large" as FormatError))
            }
        }
        if ((block_width - d.config.width) > 16) or ((block_height - d.config.height) > 16) {
            if (block_width > 1024) or (block_height > 1024) {
                return (nil, ("tile size exceeds image size" as FormatError))
            }
        }
        if block_width != 0 {
            blocks_across = ((d.config.width + block_width) - 1) / block_width
        }
        if block_height != 0 {
            blocks_down = ((d.config.height + block_height) - 1) / block_height
        }
        (block_offsets, err) = d.parse_ifd_offsets(T_TILE_OFFSETS, blocks_across * blocks_down)
        if err != nil {
            return (nil, err)
        }
        (block_counts, err) = d.parse_ifd_offsets(T_TILE_BYTE_COUNTS, blocks_across * blocks_down)
        if err != nil {
            return (nil, err)
        }
    } else {
        {
            let v = d.first_val(T_ROWS_PER_STRIP)
            if (v > 0) and (v < (block_height as uint)) {
                block_height = (v as integer)
            }
        }
        if block_height != 0 {
            blocks_down = ((d.config.height + block_height) - 1) / block_height
        }
        (block_offsets, err) = d.parse_ifd_offsets(T_STRIP_OFFSETS, blocks_down)
        if err != nil {
            return (nil, err)
        }
        (block_counts, err) = d.parse_ifd_offsets(T_STRIP_BYTE_COUNTS, blocks_down)
        if err != nil {
            return (nil, err)
        }
    }
    {
        let n = blocks_across * blocks_down
        if (block_offsets.length() < n) or (block_counts.length() < n) {
            return (nil, ("inconsistent header" as FormatError))
        }
    }
    let img_rect = image::rect(0, 0, d.config.width, d.config.height)
    when d.mode is {
        M_GRAY | M_GRAY_INVERT => {
            if d.bpp == 16 {
                img = image::new_gray16(img_rect)
            } else {
                img = image::new_gray(img_rect)
            }
        }
        M_PALETTED => {
            img = image::new_paletted(img_rect, d.palette)
        }
        M_NRGBA => {
            if d.bpp == 16 {
                img = image::new_nrgba64(img_rect)
            } else {
                img = image::new_nrgba(img_rect)
            }
        }
        M_RGB | M_RGBA => {
            if d.bpp == 16 {
                img = image::new_rgba64(img_rect)
            } else {
                img = image::new_rgba(img_rect)
            }
        }
    }
    if (blocks_across == 0) or (blocks_down == 0) {
        return (img, err)
    }
    let block_max_data_size = (block_width as int64) * (block_height as int64) * 8
    {
        let mutable i = 0
        while i < blocks_across {
            let mutable blk_w = block_width
            if not block_padding and (i == (blocks_across - 1)) and ((d.config.width % block_width) != 0) {
                blk_w = d.config.width % block_width
            }
            {
                let mutable j = 0
                while j < blocks_down {
                    let mutable blk_h = block_height
                    if not block_padding and (j == (blocks_down - 1)) and ((d.config.height % block_height) != 0) {
                        blk_h = d.config.height % block_height
                    }
                    let offset = (block_offsets[(j * blocks_across) + i] as int64)
                    let n_1 = (block_counts[(j * blocks_across) + i] as int64)
                    when d.first_val(T_COMPRESSION) is {
                        C_NONE | 0 => {
                            if n_1 > block_max_data_size {
                                return (nil, ("block data size too large" as FormatError))
                            }
                            {
                                let (b, ok_1) = try_as<&Buffer>(d.r)
                                if ok_1 {
                                    (d.buf, err) = b.slice(offset, n_1)
                                } else {
                                    (d.buf, err) = safe_read_at(d.r, (n_1 as uint64), offset)
                                }
                            }
                        }
                        C_G3 => {
                            let inv = d.first_val(T_PHOTOMETRIC_INTERPRETATION) == P_WHITE_IS_ZERO
                            let order = ccitt_fill_order(d.first_val(T_FILL_ORDER))
                            let mutable r_1 = ccitt::new_reader(io::new_section_reader(d.r, offset, n_1), order, ccitt::GROUP3, blk_w, blk_h, &ccitt::Options { invert: inv, align: false })
                            (d.buf, err) = read_buf(r_1, d.buf, block_max_data_size)
                        }
                        C_G4 => {
                            let inv_1 = d.first_val(T_PHOTOMETRIC_INTERPRETATION) == P_WHITE_IS_ZERO
                            let order_1 = ccitt_fill_order(d.first_val(T_FILL_ORDER))
                            let mutable r_2 = ccitt::new_reader(io::new_section_reader(d.r, offset, n_1), order_1, ccitt::GROUP4, blk_w, blk_h, &ccitt::Options { invert: inv_1, align: false })
                            (d.buf, err) = read_buf(r_2, d.buf, block_max_data_size)
                        }
                        C_LZW => {
                            let mutable r_3 = lzw::new_reader(io::new_section_reader(d.r, offset, n_1), lzw::MSB, 8)
                            (d.buf, err) = read_buf(r_3, d.buf, block_max_data_size)
                            r_3.close()
                        }
                        C_DEFLATE | C_DEFLATE_OLD => {
                            let mutable r_4: io::ReadCloser = nil
                            (r_4, err) = zlib::new_reader(io::new_section_reader(d.r, offset, n_1))
                            if err != nil {
                                return (nil, err)
                            }
                            (d.buf, err) = read_buf(r_4, d.buf, block_max_data_size)
                            r_4.close()
                        }
                        C_PACK_BITS => {
                            (d.buf, err) = unpack_bits(io::new_section_reader(d.r, offset, n_1), block_max_data_size)
                        }
                        _ => {
                            err = (fmt::sprintf("compression value %d", d.first_val(T_COMPRESSION)) as UnsupportedError)
                        }
                    }
                    if err != nil {
                        return (nil, err)
                    }
                    let xmin = i * block_width
                    let ymin = j * block_height
                    let xmax = xmin + blk_w
                    let ymax = ymin + blk_h
                    err = d.decode(img, xmin, ymin, xmax, ymax)
                    if err != nil {
                        return (nil, err)
                    }
                    j += 1
                }
            }
            i += 1
        }
    }
    return (img, err)
}

function read_buf(r: io::Reader, buf: [byte], lim: int64) -> ([byte], Error) {
    let b = bytes::new_buffer(buf[..<0])
    let (_, err) = b.read_from(io::limit_reader(r, lim))
    return (b.bytes(), err)
}

function init() {
    image::register_format("tiff", LE_HEADER, decode, decode_config)
    image::register_format("tiff", BE_HEADER, decode, decode_config)
}
