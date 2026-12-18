// Copyright 2013 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

module bmp

import encoding.binary
import errors
import image
import io

struct Header {
    sig_bm: [byte; 2],
    file_size: uint32,
    resverved: [uint16; 2],
    pix_offset: uint32,
    dib_header_size: uint32,
    width: uint32,
    height: uint32,
    color_plane: uint16,
    bpp: uint16,
    compression: uint32,
    image_size: uint32,
    x_pixels_per_meter: uint32,
    y_pixels_per_meter: uint32,
    color_use: uint32,
    color_important: uint32,
}

function encode_paletted(w: io::Writer, pix: [uint8], dx: integer, dy: integer, stride: integer, step: integer) -> Error {
    let mutable padding: [byte] = nil
    if dx < step {
        padding = ([byte])::with_length(step - dx)
    }
    {
        let mutable y = dy - 1
        while y >= 0 {
            let min_1 = (y * stride) + 0
            let max_1 = (y * stride) + dx
            {
                let (_, err) = w.write(pix[min_1..<max_1])
                if err != nil {
                    return err
                }
            }
            if padding != nil {
                {
                    let (_, err_1) = w.write(padding)
                    if err_1 != nil {
                        return err_1
                    }
                }
            }
            y -= 1
        }
    }
    return nil
}

function encode_rgba(w: io::Writer, pix: [uint8], dx: integer, dy: integer, stride: integer, step: integer, opaque: boolean) -> Error {
    let mutable buf = ([byte])::with_length(step)
    if opaque {
        {
            let mutable y = dy - 1
            while y >= 0 {
                let min_1 = (y * stride) + 0
                let max_1 = (y * stride) + (dx * 4)
                let mutable off = 0
                {
                    let mutable i = min_1
                    while i < max_1 {
                        buf[off + 2] = pix[i + 0]
                        buf[off + 1] = pix[i + 1]
                        buf[off + 0] = pix[i + 2]
                        off += 3
                        i += 4
                    }
                }
                {
                    let (_, err) = w.write(buf)
                    if err != nil {
                        return err
                    }
                }
                y -= 1
            }
        }
    } else {
        {
            let mutable y_1 = dy - 1
            while y_1 >= 0 {
                let min_2 = (y_1 * stride) + 0
                let max_2 = (y_1 * stride) + (dx * 4)
                let mutable off_1 = 0
                {
                    let mutable i_1 = min_2
                    while i_1 < max_2 {
                        let a = (pix[i_1 + 3] as uint32)
                        if a == 0 {
                            buf[off_1 + 2] = 0
                            buf[off_1 + 1] = 0
                            buf[off_1 + 0] = 0
                            buf[off_1 + 3] = 0
                            off_1 += 4
                            i_1 += 4
                            continue
                        } else if a == 0xff {
                            buf[off_1 + 2] = pix[i_1 + 0]
                            buf[off_1 + 1] = pix[i_1 + 1]
                            buf[off_1 + 0] = pix[i_1 + 2]
                            buf[off_1 + 3] = 0xff
                            off_1 += 4
                            i_1 += 4
                            continue
                        }
                        buf[off_1 + 2] = (((((pix[i_1 + 0] as uint32) * 0xffff) / a) >> 8) as uint8)
                        buf[off_1 + 1] = (((((pix[i_1 + 1] as uint32) * 0xffff) / a) >> 8) as uint8)
                        buf[off_1 + 0] = (((((pix[i_1 + 2] as uint32) * 0xffff) / a) >> 8) as uint8)
                        buf[off_1 + 3] = (a as uint8)
                        off_1 += 4
                        i_1 += 4
                    }
                }
                {
                    let (_, err_1) = w.write(buf)
                    if err_1 != nil {
                        return err_1
                    }
                }
                y_1 -= 1
            }
        }
    }
    return nil
}

function encode_nrgba(w: io::Writer, pix: [uint8], dx: integer, dy: integer, stride: integer, step: integer, opaque: boolean) -> Error {
    let mutable buf = ([byte])::with_length(step)
    if opaque {
        {
            let mutable y = dy - 1
            while y >= 0 {
                let min_1 = (y * stride) + 0
                let max_1 = (y * stride) + (dx * 4)
                let mutable off = 0
                {
                    let mutable i = min_1
                    while i < max_1 {
                        buf[off + 2] = pix[i + 0]
                        buf[off + 1] = pix[i + 1]
                        buf[off + 0] = pix[i + 2]
                        off += 3
                        i += 4
                    }
                }
                {
                    let (_, err) = w.write(buf)
                    if err != nil {
                        return err
                    }
                }
                y -= 1
            }
        }
    } else {
        {
            let mutable y_1 = dy - 1
            while y_1 >= 0 {
                let min_2 = (y_1 * stride) + 0
                let max_2 = (y_1 * stride) + (dx * 4)
                let mutable off_1 = 0
                {
                    let mutable i_1 = min_2
                    while i_1 < max_2 {
                        buf[off_1 + 2] = pix[i_1 + 0]
                        buf[off_1 + 1] = pix[i_1 + 1]
                        buf[off_1 + 0] = pix[i_1 + 2]
                        buf[off_1 + 3] = pix[i_1 + 3]
                        off_1 += 4
                        i_1 += 4
                    }
                }
                {
                    let (_, err_1) = w.write(buf)
                    if err_1 != nil {
                        return err_1
                    }
                }
                y_1 -= 1
            }
        }
    }
    return nil
}

function encode_1(w: io::Writer, m: image::Image, step: integer) -> Error {
    let b = m.bounds()
    let mutable buf = ([byte])::with_length(step)
    {
        let mutable y = b.max.y - 1
        while y >= b.min.y {
            let mutable off = 0
            {
                let mutable x = b.min.x
                while x < b.max.x {
                    let (r, g, b_1, _) = m.at(x, y).rgba()
                    buf[off + 2] = ((r >> 8) as byte)
                    buf[off + 1] = ((g >> 8) as byte)
                    buf[off + 0] = ((b_1 >> 8) as byte)
                    off += 3
                    x += 1
                }
            }
            {
                let (_, err) = w.write(buf)
                if err != nil {
                    return err
                }
            }
            y -= 1
        }
    }
    return nil
}

// Encode writes the image m to w in BMP format.
export function encode(w: io::Writer, m: image::Image) -> Error {
    let d = m.bounds().size()
    if (d.x < 0) or (d.y < 0) {
        return errors::new("bmp: negative bounds")
    }
    let mutable h = &Header { sig_bm: ([byte; 2]) { 'B', 'M' }, file_size: 14 + 40, pix_offset: 14 + 40, dib_header_size: 40, width: (d.x as uint32), height: (d.y as uint32), color_plane: 1 }
    let mutable step: integer = 0
    let mutable palette: [byte] = nil
    let mutable opaque: boolean = false
    when m is {
        &image::Gray => {
            step = (d.x + 3) & ~3
            palette = ([byte])::with_length(1024)
            {
                let mutable i = 0
                while i < 256 {
                    palette[(i * 4) + 0] = (i as uint8)
                    palette[(i * 4) + 1] = (i as uint8)
                    palette[(i * 4) + 2] = (i as uint8)
                    palette[(i * 4) + 3] = 0xFF
                    i += 1
                }
            }
            h.image_size = ((d.y * step) as uint32)
            h.file_size += (palette.length() as uint32) + h.image_size
            h.pix_offset += (palette.length() as uint32)
            h.bpp = 8
        }
        &image::Paletted as m_1 => {
            step = (d.x + 3) & ~3
            palette = ([byte])::with_length(1024)
            {
                let mutable i_1 = 0
                while (i_1 < m_1.palette.length()) and (i_1 < 256) {
                    let (r, g, b, _) = m_1.palette[i_1].rgba()
                    palette[(i_1 * 4) + 0] = ((b >> 8) as uint8)
                    palette[(i_1 * 4) + 1] = ((g >> 8) as uint8)
                    palette[(i_1 * 4) + 2] = ((r >> 8) as uint8)
                    palette[(i_1 * 4) + 3] = 0xFF
                    i_1 += 1
                }
            }
            h.image_size = ((d.y * step) as uint32)
            h.file_size += (palette.length() as uint32) + h.image_size
            h.pix_offset += (palette.length() as uint32)
            h.bpp = 8
        }
        &image::RGBA as m_1 => {
            opaque = m_1.opaque()
            if opaque {
                step = ((3 * d.x) + 3) & ~(3 as integer)
                h.bpp = 24
            } else {
                step = 4 * d.x
                h.bpp = 32
            }
            h.image_size = ((d.y * step) as uint32)
            h.file_size += h.image_size
        }
        &image::NRGBA as m_1 => {
            opaque = m_1.opaque()
            if opaque {
                step = ((3 * d.x) + 3) & ~(3 as integer)
                h.bpp = 24
            } else {
                step = 4 * d.x
                h.bpp = 32
            }
            h.image_size = ((d.y * step) as uint32)
            h.file_size += h.image_size
        }
        _ => {
            step = ((3 * d.x) + 3) & ~(3 as integer)
            h.image_size = ((d.y * step) as uint32)
            h.file_size += h.image_size
            h.bpp = 24
        }
    }
    {
        let err = binary::write(w, binary::little_endian, h)
        if err != nil {
            return err
        }
    }
    if palette != nil {
        {
            let err_1 = binary::write(w, binary::little_endian, palette)
            if err_1 != nil {
                return err_1
            }
        }
    }
    if (d.x == 0) or (d.y == 0) {
        return nil
    }
    when m is {
        &image::Gray as m_2 => {
            return encode_paletted(w, m_2.pix, d.x, d.y, m_2.stride, step)
        }
        &image::Paletted as m_2 => {
            return encode_paletted(w, m_2.pix, d.x, d.y, m_2.stride, step)
        }
        &image::RGBA as m_2 => {
            return encode_rgba(w, m_2.pix, d.x, d.y, m_2.stride, step, opaque)
        }
        &image::NRGBA as m_2 => {
            return encode_nrgba(w, m_2.pix, d.x, d.y, m_2.stride, step, opaque)
        }
    }
    return encode_1(w, m, step)
}
