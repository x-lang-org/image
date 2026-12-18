// Copyright 2012 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

module tiff

import bytes
import compress.zlib
import encoding.binary
import errors
import image
import io
import sort

// We only write little-endian TIFF files.
let mutable enc = binary::little_endian

// An ifdEntry is a single entry in an Image File Directory.
// A value of type dtRational is composed of two 32-bit values,
// thus data contains two uints (numerator and denominator) for a single number.
struct IfdEntry {
    tag: integer,
    datatype: integer,
    data: [uint32],
}

function (e: IfdEntry).put_data(mutable p: [byte]) {
    for d in e.data {
        when e.datatype is {
            DT_BYTE | DT_ASCII => {
                p[0] = (d as byte)
                p = p[1..]
            }
            DT_SHORT => {
                enc.put_uint16(p, (d as uint16))
                p = p[2..]
            }
            DT_LONG | DT_RATIONAL => {
                enc.put_uint32(p, (d as uint32))
                p = p[4..]
            }
        }
    }
}

type ByTag = [IfdEntry]

export function (d: ByTag).len() -> integer {
    return d.length()
}

export function (d: ByTag).less(i: integer, j: integer) -> boolean {
    return d[i].tag < d[j].tag
}

export function (mutable d: ByTag).swap(i: integer, j: integer) {
    (d[i], d[j]) = (d[j], d[i])
}

function encode_gray(w: io::Writer, pix: [uint8], dx: integer, dy: integer, stride: integer, predictor: boolean) -> Error {
    if not predictor {
        return write_pix(w, pix, dy, dx, stride)
    }
    let mutable buf = ([byte])::with_length(dx)
    {
        let mutable y = 0
        while y < dy {
            let min_1 = (y * stride) + 0
            let max_1 = (y * stride) + dx
            let mutable off = 0
            let mutable v0: uint8 = 0
            {
                let mutable i = min_1
                while i < max_1 {
                    let v1 = pix[i]
                    buf[off] = v1 - v0
                    v0 = v1
                    off += 1
                    i += 1
                }
            }
            {
                let (_, err) = w.write(buf)
                if err != nil {
                    return err
                }
            }
            y += 1
        }
    }
    return nil
}

function encode_gray16(w: io::Writer, pix: [uint8], dx: integer, dy: integer, stride: integer, predictor: boolean) -> Error {
    let mutable buf = ([byte])::with_length(dx * 2)
    {
        let mutable y = 0
        while y < dy {
            let min_1 = (y * stride) + 0
            let max_1 = (y * stride) + (dx * 2)
            let mutable off = 0
            let mutable v0: uint16 = 0
            {
                let mutable i = min_1
                while i < max_1 {
                    let mutable v1 = ((pix[i] as uint16) << 8) | (pix[i + 1] as uint16)
                    if predictor {
                        (v0, v1) = (v1, v1 - v0)
                    }
                    buf[off + 0] = (v1 as byte)
                    buf[off + 1] = ((v1 >> 8) as byte)
                    off += 2
                    i += 2
                }
            }
            {
                let (_, err) = w.write(buf)
                if err != nil {
                    return err
                }
            }
            y += 1
        }
    }
    return nil
}

function encode_rgba(w: io::Writer, pix: [uint8], dx: integer, dy: integer, stride: integer, predictor: boolean) -> Error {
    if not predictor {
        return write_pix(w, pix, dy, dx * 4, stride)
    }
    let mutable buf = ([byte])::with_length(dx * 4)
    {
        let mutable y = 0
        while y < dy {
            let min_1 = (y * stride) + 0
            let max_1 = (y * stride) + (dx * 4)
            let mutable off = 0
            let mutable r0: uint8 = 0
            let mutable g0: uint8 = 0
            let mutable b0: uint8 = 0
            let mutable a0: uint8 = 0
            {
                let mutable i = min_1
                while i < max_1 {
                    let (r1, g1, b1, a1) = (pix[i + 0], pix[i + 1], pix[i + 2], pix[i + 3])
                    buf[off + 0] = r1 - r0
                    buf[off + 1] = g1 - g0
                    buf[off + 2] = b1 - b0
                    buf[off + 3] = a1 - a0
                    off += 4
                    (r0, g0, b0, a0) = (r1, g1, b1, a1)
                    i += 4
                }
            }
            {
                let (_, err) = w.write(buf)
                if err != nil {
                    return err
                }
            }
            y += 1
        }
    }
    return nil
}

function encode_rgba64(w: io::Writer, pix: [uint8], dx: integer, dy: integer, stride: integer, predictor: boolean) -> Error {
    let mutable buf = ([byte])::with_length(dx * 8)
    {
        let mutable y = 0
        while y < dy {
            let min_1 = (y * stride) + 0
            let max_1 = (y * stride) + (dx * 8)
            let mutable off = 0
            let mutable r0: uint16 = 0
            let mutable g0: uint16 = 0
            let mutable b0: uint16 = 0
            let mutable a0: uint16 = 0
            {
                let mutable i = min_1
                while i < max_1 {
                    let mutable r1 = ((pix[i + 0] as uint16) << 8) | (pix[i + 1] as uint16)
                    let mutable g1 = ((pix[i + 2] as uint16) << 8) | (pix[i + 3] as uint16)
                    let mutable b1 = ((pix[i + 4] as uint16) << 8) | (pix[i + 5] as uint16)
                    let mutable a1 = ((pix[i + 6] as uint16) << 8) | (pix[i + 7] as uint16)
                    if predictor {
                        (r0, r1) = (r1, r1 - r0)
                        (g0, g1) = (g1, g1 - g0)
                        (b0, b1) = (b1, b1 - b0)
                        (a0, a1) = (a1, a1 - a0)
                    }
                    buf[off + 0] = (r1 as byte)
                    buf[off + 1] = ((r1 >> 8) as byte)
                    buf[off + 2] = (g1 as byte)
                    buf[off + 3] = ((g1 >> 8) as byte)
                    buf[off + 4] = (b1 as byte)
                    buf[off + 5] = ((b1 >> 8) as byte)
                    buf[off + 6] = (a1 as byte)
                    buf[off + 7] = ((a1 >> 8) as byte)
                    off += 8
                    i += 8
                }
            }
            {
                let (_, err) = w.write(buf)
                if err != nil {
                    return err
                }
            }
            y += 1
        }
    }
    return nil
}

function encode_1(w: io::Writer, m: image::Image, predictor: boolean) -> Error {
    let bounds = m.bounds()
    let mutable buf = ([byte])::with_length(4 * bounds.dx())
    {
        let mutable y = bounds.min.y
        while y < bounds.max.y {
            let mutable off = 0
            if predictor {
                let mutable r0: uint8 = 0
                let mutable g0: uint8 = 0
                let mutable b0: uint8 = 0
                let mutable a0: uint8 = 0
                {
                    let mutable x = bounds.min.x
                    while x < bounds.max.x {
                        let (r, g, b, a) = m.at(x, y).rgba()
                        let r1 = ((r >> 8) as uint8)
                        let g1 = ((g >> 8) as uint8)
                        let b1 = ((b >> 8) as uint8)
                        let a1 = ((a >> 8) as uint8)
                        buf[off + 0] = r1 - r0
                        buf[off + 1] = g1 - g0
                        buf[off + 2] = b1 - b0
                        buf[off + 3] = a1 - a0
                        off += 4
                        (r0, g0, b0, a0) = (r1, g1, b1, a1)
                        x += 1
                    }
                }
            } else {
                {
                    let mutable x_1 = bounds.min.x
                    while x_1 < bounds.max.x {
                        let (r_1, g_1, b_1, a_1) = m.at(x_1, y).rgba()
                        buf[off + 0] = ((r_1 >> 8) as uint8)
                        buf[off + 1] = ((g_1 >> 8) as uint8)
                        buf[off + 2] = ((b_1 >> 8) as uint8)
                        buf[off + 3] = ((a_1 >> 8) as uint8)
                        off += 4
                        x_1 += 1
                    }
                }
            }
            {
                let (_, err) = w.write(buf)
                if err != nil {
                    return err
                }
            }
            y += 1
        }
    }
    return nil
}

// writePix writes the internal byte array of an image to w. It is less general
// but much faster then encode. writePix is used when pix directly
// corresponds to one of the TIFF image types.
function write_pix(w: io::Writer, mutable pix: [byte], mutable nrows: integer, length: integer, stride: integer) -> Error {
    if length == stride {
        let (_, err) = w.write(pix[..<nrows * length])
        return err
    }
    while nrows > 0 {
        {
            let (_, err_1) = w.write(pix[..<length])
            if err_1 != nil {
                return err_1
            }
        }
        pix = pix[stride..]
        nrows -= 1
    }
    return nil
}

function write_ifd(w: io::Writer, ifd_offset: integer, d: [IfdEntry]) -> Error {
    let buf: [byte; IFD_LEN] = ([byte; IFD_LEN])::zero()
    let mutable parea = ([byte])::with_length(1024)
    let pstart = ifd_offset + (IFD_LEN * d.length()) + 6
    let mutable o: integer = 0
    sort::sort((d as ByTag))
    {
        let err = binary::write(w, enc, (d.length() as uint16))
        if err != nil {
            return err
        }
    }
    for ent in d {
        enc.put_uint16(buf[0..<2], (ent.tag as uint16))
        enc.put_uint16(buf[2..<4], (ent.datatype as uint16))
        let mutable count = (ent.data.length() as uint32)
        if ent.datatype == DT_RATIONAL {
            count /= 2
        }
        enc.put_uint32(buf[4..<8], count)
        let datalen = ((count * lengths[ent.datatype]) as integer)
        if datalen <= 4 {
            ent.put_data(buf[8..<12])
        } else {
            if (o + datalen) > parea.length() {
                let mutable newlen = parea.length() + 1024
                while (o + datalen) > newlen {
                    newlen += 1024
                }
                let newarea = ([byte])::with_length(newlen)
                newarea.copy_from(parea)
                parea = newarea
            }
            ent.put_data(parea[o..<o + datalen])
            enc.put_uint32(buf[8..<12], ((pstart + o) as uint32))
            o += datalen
        }
        {
            let (_, err_1) = w.write(buf[..])
            if err_1 != nil {
                return err_1
            }
        }
    }
    {
        let err_2 = binary::write(w, enc, (0 as uint32))
        if err_2 != nil {
            return err_2
        }
    }
    let (_, err_3) = w.write(parea[..<o])
    return err_3
}

// Options are the encoding parameters.
export struct Options {
    export compression: CompressionType `json:"Compression" xml:"Compression,xdefault"`,
    export predictor: boolean `json:"Predictor" xml:"Predictor,xdefault"`,
}

// Encode writes the image m to w. opt determines the options used for
// encoding, such as the compression type. If opt is nil, an uncompressed
// image is written.
export function encode(w: io::Writer, m: image::Image, opt: &Options) -> Error {
    let d = m.bounds().size()
    if (d.x == 0) or (d.y == 0) {
        return errors::new("tiff: zero-size image")
    }
    let mutable compression = (C_NONE as uint32)
    let mutable predictor = false
    if opt != nil {
        compression = opt.compression.spec_value()
        predictor = opt.predictor and (compression == C_LZW)
    }
    let (_, mutable err) = io::write_string(w, LE_HEADER)
    if err != nil {
        return err
    }
    let buf: bytes::Buffer = bytes::Buffer {}
    let mutable dst: io::Writer = nil
    let mutable image_len: integer = 0
    when compression is {
        C_NONE => {
            dst = w
            when m is {
                &image::Paletted => {
                    image_len = d.x * d.y * 1
                }
                &image::Gray => {
                    image_len = d.x * d.y * 1
                }
                &image::Gray16 => {
                    image_len = d.x * d.y * 2
                }
                &image::RGBA64 => {
                    image_len = d.x * d.y * 8
                }
                &image::NRGBA64 => {
                    image_len = d.x * d.y * 8
                }
                _ => {
                    image_len = d.x * d.y * 4
                }
            }
            err = binary::write(w, enc, ((image_len + 8) as uint32))
            if err != nil {
                return err
            }
        }
        C_DEFLATE => {
            dst = zlib::new_writer(&buf)
        }
        _ => {
            return errors::new("tiff: unsupported compression")
        }
    }
    let mutable pr = (PR_NONE as uint32)
    let mutable photometric_interpretation = (P_RGB as uint32)
    let mutable samples_per_pixel = (4 as uint32)
    let mutable bits_per_sample = ([uint32]) { 8, 8, 8, 8 }
    let mutable extra_samples = (0 as uint32)
    let mutable color_map = ([uint32])::with_length(0)
    if predictor {
        pr = PR_HORIZONTAL
    }
    when m is {
        &image::Paletted as m_1 => {
            photometric_interpretation = P_PALETTED
            samples_per_pixel = 1
            bits_per_sample = ([uint32]) { 8 }
            color_map = ([uint32])::with_length(256 * 3)
            {
                let mutable i = 0
                while (i < 256) and (i < m_1.palette.length()) {
                    let (r, g, b, _) = m_1.palette[i].rgba()
                    color_map[i + (0 * 256)] = (r as uint32)
                    color_map[i + (1 * 256)] = (g as uint32)
                    color_map[i + (2 * 256)] = (b as uint32)
                    i += 1
                }
            }
            err = encode_gray(dst, m_1.pix, d.x, d.y, m_1.stride, predictor)
        }
        &image::Gray as m_1 => {
            photometric_interpretation = P_BLACK_IS_ZERO
            samples_per_pixel = 1
            bits_per_sample = ([uint32]) { 8 }
            err = encode_gray(dst, m_1.pix, d.x, d.y, m_1.stride, predictor)
        }
        &image::Gray16 as m_1 => {
            photometric_interpretation = P_BLACK_IS_ZERO
            samples_per_pixel = 1
            bits_per_sample = ([uint32]) { 16 }
            err = encode_gray16(dst, m_1.pix, d.x, d.y, m_1.stride, predictor)
        }
        &image::NRGBA as m_1 => {
            extra_samples = 2
            err = encode_rgba(dst, m_1.pix, d.x, d.y, m_1.stride, predictor)
        }
        &image::NRGBA64 as m_1 => {
            extra_samples = 2
            bits_per_sample = ([uint32]) { 16, 16, 16, 16 }
            err = encode_rgba64(dst, m_1.pix, d.x, d.y, m_1.stride, predictor)
        }
        &image::RGBA as m_1 => {
            extra_samples = 1
            err = encode_rgba(dst, m_1.pix, d.x, d.y, m_1.stride, predictor)
        }
        &image::RGBA64 as m_1 => {
            extra_samples = 1
            bits_per_sample = ([uint32]) { 16, 16, 16, 16 }
            err = encode_rgba64(dst, m_1.pix, d.x, d.y, m_1.stride, predictor)
        }
        _ => {
            let m_1 = m
            extra_samples = 1
            err = encode_1(dst, m_1, predictor)
        }
    }
    if err != nil {
        return err
    }
    if compression != C_NONE {
        {
            err = assert_as<io::Closer>(dst).close()
            if err != nil {
                return err
            }
        }
        image_len = buf.len()
        {
            err = binary::write(w, enc, ((image_len + 8) as uint32))
            if err != nil {
                return err
            }
        }
        {
            (_, err) = buf.write_to(w)
            if err != nil {
                return err
            }
        }
    }
    let mutable ifd = ([IfdEntry]) { IfdEntry { tag: T_IMAGE_WIDTH, datatype: DT_SHORT, data: ([uint32]) { (d.x as uint32) } }, IfdEntry { tag: T_IMAGE_LENGTH, datatype: DT_SHORT, data: ([uint32]) { (d.y as uint32) } }, IfdEntry { tag: T_BITS_PER_SAMPLE, datatype: DT_SHORT, data: bits_per_sample }, IfdEntry { tag: T_COMPRESSION, datatype: DT_SHORT, data: ([uint32]) { compression } }, IfdEntry { tag: T_PHOTOMETRIC_INTERPRETATION, datatype: DT_SHORT, data: ([uint32]) { photometric_interpretation } }, IfdEntry { tag: T_STRIP_OFFSETS, datatype: DT_LONG, data: ([uint32]) { 8 } }, IfdEntry { tag: T_SAMPLES_PER_PIXEL, datatype: DT_SHORT, data: ([uint32]) { samples_per_pixel } }, IfdEntry { tag: T_ROWS_PER_STRIP, datatype: DT_SHORT, data: ([uint32]) { (d.y as uint32) } }, IfdEntry { tag: T_STRIP_BYTE_COUNTS, datatype: DT_LONG, data: ([uint32]) { (image_len as uint32) } }, IfdEntry { tag: T_X_RESOLUTION, datatype: DT_RATIONAL, data: ([uint32]) { 72, 1 } }, IfdEntry { tag: T_Y_RESOLUTION, datatype: DT_RATIONAL, data: ([uint32]) { 72, 1 } }, IfdEntry { tag: T_RESOLUTION_UNIT, datatype: DT_SHORT, data: ([uint32]) { RES_PER_INCH } } }
    if pr != PR_NONE {
        ifd = ifd.appending(IfdEntry { tag: T_PREDICTOR, datatype: DT_SHORT, data: ([uint32]) { pr } })
    }
    if color_map.length() != 0 {
        ifd = ifd.appending(IfdEntry { tag: T_COLOR_MAP, datatype: DT_SHORT, data: color_map })
    }
    if extra_samples > 0 {
        ifd = ifd.appending(IfdEntry { tag: T_EXTRA_SAMPLES, datatype: DT_SHORT, data: ([uint32]) { extra_samples } })
    }
    return write_ifd(w, image_len + 8, ifd)
}
