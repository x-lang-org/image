// Copyright 2011 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

// Package bmp implements a BMP image decoder and encoder.
//
// The BMP specification is at http://www.digicamsoft.com/bmp/bmp.html.

module bmp

import errors
import image
import image.color
import io
import "golang.org/x/image/internal/safemath"

// ErrUnsupported means that the input BMP image uses a valid but unsupported
// feature.
export let err_unsupported = errors::new("bmp: unsupported BMP image")

let err_invalid_palette_index = errors::new("bmp: invalid palette index")

function read_uint16(b: [byte]) -> uint16 {
    return (b[0] as uint16) | ((b[1] as uint16) << 8)
}

function read_uint32(b: [byte]) -> uint32 {
    return (b[0] as uint32) | ((b[1] as uint32) << 8) | ((b[2] as uint32) << 16) | ((b[3] as uint32) << 24)
}

// decodePaletted reads a 1, 2, 4 or 8 bit-per-pixel BMP image from r.
// If topDown is false, the image rows will be read bottom-up.
function decode_paletted(r: io::Reader, c: image::Config, top_down: boolean, bpp: integer) -> (image::Image, Error) {
    let palette = assert_as<color::Palette>(c.color_model)
    let paletted = image::new_paletted(image::rect(0, 0, c.width, c.height), palette)
    if (c.width == 0) or (c.height == 0) {
        return (paletted, nil)
    }
    let (mutable y0, mutable y1, mutable y_delta) = (c.height - 1, -1, -1)
    if top_down {
        (y0, y1, y_delta) = (0, c.height, +1)
    }
    let pixels_per_byte = 8 / bpp
    let bytes_per_row = ((((c.width + pixels_per_byte) - 1) / pixels_per_byte) + 3) & ~3
    let b = ([byte])::with_length(bytes_per_row)
    {
        let mutable y = y0
        while y != y1 {
            let mutable p = paletted.pix[y * paletted.stride..<(y * paletted.stride) + c.width]
            {
                let (_, err) = io::read_full(r, b)
                if err != nil {
                    return (nil, err)
                }
            }
            let (mutable byte_index, mutable bit_index, mask) = (0, 8, (((1 << bpp) - 1) as byte))
            {
                let mutable pix_index = 0
                while pix_index < c.width {
                    bit_index -= bpp
                    let palette_index = ((b[byte_index]) >> bit_index) & mask
                    if (palette_index as integer) >= palette.length() {
                        return (nil, err_invalid_palette_index)
                    }
                    p[pix_index] = palette_index
                    if bit_index == 0 {
                        byte_index += 1
                        bit_index = 8
                    }
                    pix_index += 1
                }
            }
            y += y_delta
        }
    }
    return (paletted, nil)
}

// decodeRGB reads a 24 bit-per-pixel BMP image from r.
// If topDown is false, the image rows will be read bottom-up.
function decode_rgb(r: io::Reader, c: image::Config, top_down: boolean) -> (image::Image, Error) {
    let rgba = image::new_rgba(image::rect(0, 0, c.width, c.height))
    if (c.width == 0) or (c.height == 0) {
        return (rgba, nil)
    }
    let b = ([byte])::with_length(((3 * c.width) + 3) & ~(3 as integer))
    let (mutable y0, mutable y1, mutable y_delta) = (c.height - 1, -1, -1)
    if top_down {
        (y0, y1, y_delta) = (0, c.height, +1)
    }
    {
        let mutable y = y0
        while y != y1 {
            {
                let (_, err) = io::read_full(r, b)
                if err != nil {
                    return (nil, err)
                }
            }
            let mutable p = rgba.pix[y * rgba.stride..<(y * rgba.stride) + (c.width * 4)]
            {
                let (mutable i, mutable j) = (0, 0)
                while i < p.length() {
                    p[i + 0] = b[j + 2]
                    p[i + 1] = b[j + 1]
                    p[i + 2] = b[j + 0]
                    p[i + 3] = 0xFF
                    (i, j) = (i + 4, j + 3)
                }
            }
            y += y_delta
        }
    }
    return (rgba, nil)
}

// decodeNRGBA reads a 32 bit-per-pixel BMP image from r.
// If topDown is false, the image rows will be read bottom-up.
function decode_nrgba(r: io::Reader, c: image::Config, top_down: boolean, allow_alpha: boolean) -> (image::Image, Error) {
    let rgba = image::new_nrgba(image::rect(0, 0, c.width, c.height))
    if (c.width == 0) or (c.height == 0) {
        return (rgba, nil)
    }
    let (mutable y0, mutable y1, mutable y_delta) = (c.height - 1, -1, -1)
    if top_down {
        (y0, y1, y_delta) = (0, c.height, +1)
    }
    {
        let mutable y = y0
        while y != y1 {
            let mutable p = rgba.pix[y * rgba.stride..<(y * rgba.stride) + (c.width * 4)]
            {
                let (_, err) = io::read_full(r, p)
                if err != nil {
                    return (nil, err)
                }
            }
            {
                let mutable i = 0
                while i < p.length() {
                    (p[i + 0], p[i + 2]) = (p[i + 2], p[i + 0])
                    if not allow_alpha {
                        p[i + 3] = 0xFF
                    }
                    i += 4
                }
            }
            y += y_delta
        }
    }
    return (rgba, nil)
}

// Decode reads a BMP image from r and returns it as an image.Image.
// Limitation: The file must be 8, 24 or 32 bits per pixel.
export function decode(r: io::Reader) -> (image::Image, Error) {
    let (c, bpp, top_down, allow_alpha, err) = decode_config_1(r)
    if err != nil {
        return (nil, err)
    }
    when bpp is {
        1 | 2 | 4 | 8 => {
            return decode_paletted(r, c, top_down, bpp)
        }
        24 => {
            return decode_rgb(r, c, top_down)
        }
        32 => {
            return decode_nrgba(r, c, top_down, allow_alpha)
        }
    }
    panic("unreachable")
}

// DecodeConfig returns the color model and dimensions of a BMP image without
// decoding the entire image.
// Limitation: The file must be 8, 24 or 32 bits per pixel.
export function decode_config(r: io::Reader) -> (image::Config, Error) {
    let (config, _, _, _, err) = decode_config_1(r)
    return (config, err)
}

function decode_config_1(r: io::Reader) -> (image::Config, integer, boolean, boolean, Error) {
    let mutable top_down: boolean = false
    _ = top_down
    let mutable allow_alpha: boolean = false
    _ = allow_alpha
    let mutable err: Error = nil
    _ = err
    const FILE_HEADER_LEN = 14
    const INFO_HEADER_LEN = 40
    const V4_INFO_HEADER_LEN = 108
    const V5_INFO_HEADER_LEN = 124
    let b: [byte; 1024] = ([byte; 1024])::zero()
    {
        let (_, mutable err_1) = io::read_full(r, b[..<FILE_HEADER_LEN + 4])
        if err_1 != nil {
            if err_1 == io::eof {
                err_1 = io::err_unexpected_eof
            }
            return (image::Config {}, 0, false, false, err_1)
        }
    }
    if (b[..<2] as string) != "BM" {
        return (image::Config {}, 0, false, false, errors::new("bmp: invalid format"))
    }
    let offset = read_uint32(b[10..<14])
    let info_len = read_uint32(b[14..<18])
    if (info_len != INFO_HEADER_LEN) and (info_len != V4_INFO_HEADER_LEN) and (info_len != V5_INFO_HEADER_LEN) {
        return (image::Config {}, 0, false, false, err_unsupported)
    }
    {
        let (_, mutable err_2) = io::read_full(r, b[FILE_HEADER_LEN + 4..<FILE_HEADER_LEN + info_len])
        if err_2 != nil {
            if err_2 == io::eof {
                err_2 = io::err_unexpected_eof
            }
            return (image::Config {}, 0, false, false, err_2)
        }
    }
    let width = ((read_uint32(b[18..<22]) as int32) as integer)
    let mutable height = ((read_uint32(b[22..<26]) as int32) as integer)
    if height < 0 {
        (height, top_down) = (-height, true)
    }
    if (width < 0) or (height < 0) {
        return (image::Config {}, 0, false, false, err_unsupported)
    }
    if (width == 0) != (height == 0) {
        return (image::Config {}, 0, false, false, err_unsupported)
    }
    {
        let (_, ok) = safemath::mul3(width, height, 4)
        if not ok {
            return (image::Config {}, 0, false, false, err_unsupported)
        }
    }
    let (planes, bpp, mutable compression) = (read_uint16(b[26..<28]), read_uint16(b[28..<30]), read_uint32(b[30..<34]))
    if (compression == 3) and (info_len > INFO_HEADER_LEN) and (read_uint32(b[54..<58]) == 0xff0000) and (read_uint32(b[58..<62]) == 0xff00) and (read_uint32(b[62..<66]) == 0xff) and (read_uint32(b[66..<70]) == 0xff000000) {
        compression = 0
    }
    if (planes != 1) or (compression != 0) {
        return (image::Config {}, 0, false, false, err_unsupported)
    }
    when bpp is {
        1 | 2 | 4 | 8 => {
            let mutable color_used = read_uint32(b[46..<50])
            if color_used == 0 {
                color_used = 1 << bpp
            } else if color_used > (1 << bpp) {
                return (image::Config {}, 0, false, false, err_unsupported)
            }
            if offset != (FILE_HEADER_LEN + info_len + (color_used * 4)) {
                return (image::Config {}, 0, false, false, err_unsupported)
            }
            (_, err) = io::read_full(r, b[..<color_used * 4])
            if err != nil {
                return (image::Config {}, 0, false, false, err)
            }
            let mutable pcm = color::Palette::with_length(color_used)
            for i in 0..<pcm.length() {
                pcm[i] = color::RGBA { r: b[(4 * i) + 2], g: b[(4 * i) + 1], b: b[(4 * i) + 0], a: 0xFF }
            }
            return (image::Config { color_model: pcm, width: width, height: height }, (bpp as integer), top_down, false, nil)
        }
        24 | 32 => {
            let mutable color_used_1 = read_uint32(b[46..<50])
            if color_used_1 > 256 {
                return (image::Config {}, 0, false, false, err_unsupported)
            }
            if offset != (FILE_HEADER_LEN + info_len + (color_used_1 * 4)) {
                return (image::Config {}, 0, false, false, err_unsupported)
            }
            if color_used_1 > 0 {
                {
                    let (_, mutable err_3) = io::read_full(r, b[..<color_used_1 * 4])
                    if err_3 != nil {
                        return (image::Config {}, 0, false, false, err_3)
                    }
                }
            }
            allow_alpha = (bpp == 32) and (info_len > INFO_HEADER_LEN)
            return (image::Config { color_model: color::rgba_model, width: width, height: height }, (bpp as integer), top_down, allow_alpha, nil)
        }
    }
    return (image::Config {}, 0, false, false, err_unsupported)
}

function init() {
    image::register_format("bmp", "BM????\x00\x00\x00\x00", decode, decode_config)
}
