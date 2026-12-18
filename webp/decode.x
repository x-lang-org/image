// Copyright 2011 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

module webp

import bufio
import bytes
import errors
import image
import image.color
import io
import "golang.org/x/image/riff"
import "golang.org/x/image/vp8"
import "golang.org/x/image/vp8l"

let err_invalid_format = errors::new("webp: invalid format")

let fcc_alph = riff::FourCC { 'A', 'L', 'P', 'H' }
let fcc_vp8 = riff::FourCC { 'V', 'P', '8', ' ' }
let fcc_vp8_l = riff::FourCC { 'V', 'P', '8', 'L' }
let fcc_vp8_x = riff::FourCC { 'V', 'P', '8', 'X' }
let fcc_webp = riff::FourCC { 'W', 'E', 'B', 'P' }

function decode_1(r: io::Reader, config_only: boolean) -> (image::Image, image::Config, Error) {
    let (form_type, riff_reader, mutable err) = riff::new_reader(r)
    if err != nil {
        return (nil, image::Config {}, err)
    }
    if form_type != fcc_webp {
        return (nil, image::Config {}, err_invalid_format)
    }
    let mutable alpha: [byte] = nil
    let mutable alpha_stride: integer = 0
    let mutable want_alpha: boolean = false
    let mutable seen_vp8_x: boolean = false
    let mutable width_minus_one: uint32 = 0
    let mutable height_minus_one: uint32 = 0
    let buf: [byte; 10] = ([byte; 10])::zero()
    loop {
        let (chunk_id, chunk_len, mutable chunk_data, mutable err_1) = riff_reader.next()
        if err_1 == io::eof {
            err_1 = err_invalid_format
        }
        if err_1 != nil {
            return (nil, image::Config {}, err_1)
        }
        when chunk_id is {
            fcc_alph => {
                if not want_alpha {
                    return (nil, image::Config {}, err_invalid_format)
                }
                want_alpha = false
                {
                    let (_, mutable err_2) = io::read_full(chunk_data, buf[..<1])
                    if err_2 != nil {
                        if err_2 == io::eof {
                            err_2 = err_invalid_format
                        }
                        return (nil, image::Config {}, err_2)
                    }
                }
                (alpha, alpha_stride, err_1) = read_alpha(chunk_data, width_minus_one, height_minus_one, buf[0] & 0x03)
                if err_1 != nil {
                    return (nil, image::Config {}, err_1)
                }
                unfilter_alpha(alpha, alpha_stride, (buf[0] >> 2) & 0x03)
            }
            fcc_vp8 => {
                if want_alpha or ((chunk_len as int32) < 0) {
                    return (nil, image::Config {}, err_invalid_format)
                }
                let d = vp8::new_decoder()
                d.init(chunk_data, (chunk_len as integer))
                let (fh, mutable err_3) = d.decode_frame_header()
                if err_3 != nil {
                    return (nil, image::Config {}, err_3)
                }
                if seen_vp8_x and ((fh.width != ((width_minus_one as integer) + 1)) or (fh.height != ((height_minus_one as integer) + 1))) {
                    return (nil, image::Config {}, err_invalid_format)
                }
                if config_only {
                    return (nil, image::Config { color_model: color::y_cb_cr_model, width: fh.width, height: fh.height }, nil)
                }
                let (m, _tmp) = d.decode_frame()
                err_3 = _tmp
                if err_3 != nil {
                    return (nil, image::Config {}, err_3)
                }
                if alpha != nil {
                    return (&image::NYCbCrA { y_cb_cr: *m, a: alpha, a_stride: alpha_stride }, image::Config {}, nil)
                }
                return (m, image::Config {}, nil)
            }
            fcc_vp8_l => {
                if alpha != nil {
                    return (nil, image::Config {}, err_invalid_format)
                }
                if config_only {
                    let (c, mutable err_4) = vp8l::decode_config(chunk_data)
                    return (nil, c, err_4)
                }
                if seen_vp8_x {
                    let buf_reader = bufio::new_reader(chunk_data)
                    chunk_data = buf_reader
                    const VP8L_HEADER_SIZE = 5
                    let (vp8l_header, mutable err_5) = buf_reader.peek(VP8L_HEADER_SIZE)
                    if err_5 != nil {
                        if err_5 == io::eof {
                            err_5 = err_invalid_format
                        }
                        return (nil, image::Config {}, err_5)
                    }
                    let (c_1, _tmp_1) = vp8l::decode_config(bytes::new_reader(vp8l_header))
                    err_5 = _tmp_1
                    if err_5 != nil {
                        return (nil, image::Config {}, err_5)
                    }
                    if (c_1.width != ((width_minus_one as integer) + 1)) or (c_1.height != ((height_minus_one as integer) + 1)) {
                        return (nil, image::Config {}, err_invalid_format)
                    }
                }
                let (m_1, mutable err_6) = vp8l::decode(chunk_data)
                if err_6 != nil {
                    return (nil, image::Config {}, err_6)
                }
                return (m_1, image::Config {}, nil)
            }
            fcc_vp8_x => {
                if seen_vp8_x {
                    return (nil, image::Config {}, err_invalid_format)
                }
                seen_vp8_x = true
                if chunk_len != 10 {
                    return (nil, image::Config {}, err_invalid_format)
                }
                {
                    let (_, mutable err_7) = io::read_full(chunk_data, buf[..<10])
                    if err_7 != nil {
                        return (nil, image::Config {}, err_7)
                    }
                }
                const ANIMATION_BIT = 1 << 1
                const XMP_METADATA_BIT = 1 << 2
                const EXIF_METADATA_BIT = 1 << 3
                const ALPHA_BIT = 1 << 4
                const ICC_PROFILE_BIT = 1 << 5
                want_alpha = (buf[0] & ALPHA_BIT) != 0
                width_minus_one = (buf[4] as uint32) | ((buf[5] as uint32) << 8) | ((buf[6] as uint32) << 16)
                height_minus_one = (buf[7] as uint32) | ((buf[8] as uint32) << 8) | ((buf[9] as uint32) << 16)
                let w = (width_minus_one as uint64) + 1
                let h = (height_minus_one as uint64) + 1
                if (w * h) > ((1 << 31) - 1) {
                    return (nil, image::Config {}, err_invalid_format)
                }
                if config_only {
                    if want_alpha {
                        return (nil, image::Config { color_model: color::ny_cb_cr_a_model, width: (width_minus_one as integer) + 1, height: (height_minus_one as integer) + 1 }, nil)
                    }
                    return (nil, image::Config { color_model: color::y_cb_cr_model, width: (width_minus_one as integer) + 1, height: (height_minus_one as integer) + 1 }, nil)
                }
            }
        }
    }
}

function read_alpha(chunk_data: io::Reader, width_minus_one: uint32, height_minus_one: uint32, compression: byte) -> ([byte], integer, Error) {
    let mutable alpha: [byte] = nil
    _ = alpha
    when compression is {
        0 => {
            let w = (width_minus_one as integer) + 1
            let h = (height_minus_one as integer) + 1
            alpha = ([byte])::with_length(w * h)
            {
                let (_, err_1) = io::read_full(chunk_data, alpha)
                if err_1 != nil {
                    return (nil, 0, err_1)
                }
            }
            return (alpha, w, nil)
        }
        1 => {
            if (width_minus_one > 0x3fff) or (height_minus_one > 0x3fff) {
                return (nil, 0, errors::new("webp: invalid format"))
            }
            let (alpha_image, err_2) = vp8l::decode(io::multi_reader(bytes::new_reader(([byte]) { 0x2f, (width_minus_one as uint8), ((width_minus_one >> 8) as uint8) | ((height_minus_one << 6) as uint8), ((height_minus_one >> 2) as uint8), ((height_minus_one >> 10) as uint8) }), chunk_data))
            if err_2 != nil {
                return (nil, 0, err_2)
            }
            let pix = assert_as<&image::NRGBA>(alpha_image).pix
            alpha = ([byte])::with_length(pix.length() / 4)
            for i in 0..<alpha.length() {
                alpha[i] = pix[(4 * i) + 1]
            }
            return (alpha, (width_minus_one as integer) + 1, nil)
        }
    }
    return (nil, 0, err_invalid_format)
}

function unfilter_alpha(mutable alpha: [byte], alpha_stride: integer, filter: byte) {
    if (alpha.length() == 0) or (alpha_stride == 0) {
        return
    }
    when filter is {
        1 => {
            {
                let mutable i = 1
                while i < alpha_stride {
                    alpha[i] += alpha[i - 1]
                    i += 1
                }
            }
            {
                let mutable i_1 = alpha_stride
                while i_1 < alpha.length() {
                    alpha[i_1] += alpha[i_1 - alpha_stride]
                    {
                        let mutable j = 1
                        while j < alpha_stride {
                            alpha[i_1 + j] += alpha[(i_1 + j) - 1]
                            j += 1
                        }
                    }
                    i_1 += alpha_stride
                }
            }
        }
        2 => {
            {
                let mutable i_2 = 1
                while i_2 < alpha_stride {
                    alpha[i_2] += alpha[i_2 - 1]
                    i_2 += 1
                }
            }
            {
                let mutable i_3 = alpha_stride
                while i_3 < alpha.length() {
                    alpha[i_3] += alpha[i_3 - alpha_stride]
                    i_3 += 1
                }
            }
        }
        3 => {
            {
                let mutable i_4 = 1
                while i_4 < alpha_stride {
                    alpha[i_4] += alpha[i_4 - 1]
                    i_4 += 1
                }
            }
            {
                let mutable i_5 = alpha_stride
                while i_5 < alpha.length() {
                    alpha[i_5] += alpha[i_5 - alpha_stride]
                    {
                        let mutable j_1 = 1
                        while j_1 < alpha_stride {
                            let c = (alpha[(i_5 + j_1) - alpha_stride - 1] as integer)
                            let b = (alpha[(i_5 + j_1) - alpha_stride] as integer)
                            let a = (alpha[(i_5 + j_1) - 1] as integer)
                            let mutable x = (a + b) - c
                            if x < 0 {
                                x = 0
                            } else if x > 255 {
                                x = 255
                            }
                            alpha[i_5 + j_1] += (x as uint8)
                            j_1 += 1
                        }
                    }
                    i_5 += alpha_stride
                }
            }
        }
    }
}

// Decode reads a WEBP image from r and returns it as an image.Image.
export function decode(r: io::Reader) -> (image::Image, Error) {
    let (m, _, err) = decode_1(r, false)
    if err != nil {
        return (nil, err)
    }
    return (m, nil)
}

// DecodeConfig returns the color model and dimensions of a WEBP image without
// decoding the entire image.
export function decode_config(r: io::Reader) -> (image::Config, Error) {
    let (_, c, err) = decode_1(r, true)
    return (c, err)
}

function init() {
    image::register_format("webp", "RIFF????WEBPVP8", decode, decode_config)
}
