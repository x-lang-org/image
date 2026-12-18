// Copyright 2012 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

module bmp

import bytes
import encoding.binary
import fmt
import image
import image.color
import io
import os
import testing
import image.png as _

const TESTDATA_DIR = "../testdata/"

function compare(img0: image::Image, img1: image::Image) -> Error {
    let b = img1.bounds()
    if not b.eq(img0.bounds()) {
        return fmt::errorf("wrong image size: want %s, got %s", img0.bounds(), b)
    }
    {
        let mutable y = b.min.y
        while y < b.max.y {
            {
                let mutable x = b.min.x
                while x < b.max.x {
                    let c0 = img0.at(x, y)
                    let c1 = img1.at(x, y)
                    let (r0, g0, b0, a0) = c0.rgba()
                    let (r1, g1, b1, a1) = c1.rgba()
                    if (r0 != r1) or (g0 != g1) or (b0 != b1) or (a0 != a1) {
                        return fmt::errorf("pixel at (%d, %d) has wrong color: want %v, got %v", x, y, c0, c1)
                    }
                    x += 1
                }
            }
            y += 1
        }
    }
    return nil
}

// TestDecode tests that decoding a PNG image and a BMP image result in the
// same pixel data.
export function test_decode(t: &testing::T) {
    let test_cases = ([string]) { "colormap", "colormap-0", "colormap-251", "video-001", "yellow_rose-small", "yellow_rose-small-v5", "bmp_1bpp", "bmp_4bpp", "bmp_8bpp" }
    for tc in test_cases {
        let (f0, mutable err) = os::open(TESTDATA_DIR + tc + ".png")
        if err != nil {
            t.errorf("%s: Open PNG: %v", tc, err)
            continue
        }
        defer f0.close()
        let (img0, _, _tmp) = image::decode(f0)
        err = _tmp
        if err != nil {
            t.errorf("%s: Decode PNG: %v", tc, err)
            continue
        }
        let (f1, _tmp_1) = os::open(TESTDATA_DIR + tc + ".bmp")
        err = _tmp_1
        if err != nil {
            t.errorf("%s: Open BMP: %v", tc, err)
            continue
        }
        defer f1.close()
        let (img1, _, _tmp_2) = image::decode(f1)
        err = _tmp_2
        if err != nil {
            t.errorf("%s: Decode BMP: %v", tc, err)
            continue
        }
        {
            let mutable err_1 = compare(img0, img1)
            if err_1 != nil {
                t.errorf("%s: %v", tc, err_1)
                continue
            }
        }
    }
}

export function test_decode_constructed(t: &testing::T) {
    for tc in ([struct { name: string, b: [byte], want_err: Error }]) { struct { name: string, b: [byte], want_err: Error } { name: "1x1 paletted", b: BmpBuilder { width: 1, height: 1, planes: 1, bits_per_pixel: 1, colors_used: 2, color_table: ([ColorTableEntry]) { ColorTableEntry { r: 0, g: 0, b: 0 }, ColorTableEntry { r: 0xff, g: 0xff, b: 0xff } }, data: ([byte]) { 0, 0, 0, 0 } }.bytes(), want_err: nil }, struct { name: string, b: [byte], want_err: Error } { name: "1x1 rgb", b: BmpBuilder { width: 1, height: 1, planes: 1, bits_per_pixel: 24, data: ([byte]) { 0, 0, 0, 0 } }.bytes(), want_err: nil }, struct { name: string, b: [byte], want_err: Error } { name: "1x1 rgb with color table", b: BmpBuilder { width: 1, height: 1, planes: 1, bits_per_pixel: 24, colors_used: 1, color_table: ([ColorTableEntry]) { ColorTableEntry { r: 1, g: 2, b: 3 } }, data: ([byte]) { 0, 0, 0xff, 0 } }.bytes(), want_err: nil }, struct { name: string, b: [byte], want_err: Error } { name: "1x1 rgba with color table", b: BmpBuilder { width: 1, height: 1, planes: 1, bits_per_pixel: 32, colors_used: 1, color_table: ([ColorTableEntry]) { ColorTableEntry { r: 1, g: 2, b: 3 } }, data: ([byte]) { 0, 0, 0xff, 0xff } }.bytes(), want_err: nil }, struct { name: string, b: [byte], want_err: Error } { name: "rgb with 256 color table entries", b: BmpBuilder { width: 1, height: 1, planes: 1, bits_per_pixel: 24, colors_used: 256, color_table: ([ColorTableEntry])::with_length(256), data: ([byte]) { 0, 0, 0, 0 } }.bytes(), want_err: nil }, struct { name: string, b: [byte], want_err: Error } { name: "rgb with too many color table entries", b: BmpBuilder { width: 1, height: 1, planes: 1, bits_per_pixel: 24, colors_used: 257, color_table: ([ColorTableEntry])::with_length(257), data: ([byte]) { 0, 0, 0, 0 } }.bytes(), want_err: err_unsupported }, struct { name: string, b: [byte], want_err: Error } { name: "rgb colorsUsed does not match data offset", b: BmpBuilder { width: 1, height: 1, planes: 1, bits_per_pixel: 24, colors_used: 2, color_table: ([ColorTableEntry]) { ColorTableEntry { r: 1, g: 2, b: 3 } }, data: ([byte]) { 0, 0, 0, 0 } }.bytes(), want_err: err_unsupported }, struct { name: string, b: [byte], want_err: Error } { name: "rgba colorsUsed does not match data offset", b: BmpBuilder { width: 1, height: 1, planes: 1, bits_per_pixel: 32, colors_used: 0, color_table: ([ColorTableEntry]) { ColorTableEntry { r: 1, g: 2, b: 3 } }, data: ([byte]) { 0, 0, 0, 0 } }.bytes(), want_err: err_unsupported }, struct { name: string, b: [byte], want_err: Error } { name: "invalid palette index", b: BmpBuilder { width: 1, height: 1, planes: 1, bits_per_pixel: 8, colors_used: 2, color_table: ([ColorTableEntry]) { ColorTableEntry { r: 0, g: 0, b: 0 }, ColorTableEntry { r: 0xff, g: 0xff, b: 0xff } }, data: ([byte]) { 2, 0, 0, 0 } }.bytes(), want_err: err_invalid_palette_index }, struct { name: string, b: [byte], want_err: Error } { name: "0x1", b: BmpBuilder { width: 1, height: 0, planes: 1, bits_per_pixel: 24, data: ([byte]) { 0, 0, 0, 0 } }.bytes(), want_err: err_unsupported }, struct { name: string, b: [byte], want_err: Error } { name: "excessive width and height", b: BmpBuilder { width: 2147483647, height: 2147483647, planes: 1, bits_per_pixel: 24 }.bytes(), want_err: err_unsupported } } {
        let (img, _, err) = image::decode(bytes::new_reader(tc.b))
        if err != tc.want_err {
            t.errorf("%v: Decode error %v; want %v", tc.name, err, tc.want_err)
        }
        if err != nil {
            continue
        }
        _ = img.at(0, 0)
    }
}

// TestDecodeColorTableIgnored tests that for 24 and 32 bits per pixel, the
// optional color table is skipped rather than interpreted, so pixel data is
// read from the right place.
export function test_decode_color_table_ignored(t: &testing::T) {
    let want = color::RGBA { r: 0xff, g: 0, b: 0, a: 0xff }
    for tc in ([struct { name: string, bpp: uint16, data: [byte] }]) { struct { name: string, bpp: uint16, data: [byte] } { name: "24bpp", bpp: 24, data: ([byte]) { 0, 0, 0xff, 0 } }, struct { name: string, bpp: uint16, data: [byte] } { name: "32bpp", bpp: 32, data: ([byte]) { 0, 0, 0xff, 0xff } } } {
        for with_table in ([boolean]) { false, true } {
            let mutable bb = BmpBuilder { width: 1, height: 1, planes: 1, bits_per_pixel: tc.bpp, data: tc.data }
            if with_table {
                bb.colors_used = 1
                bb.color_table = ([ColorTableEntry]) { ColorTableEntry { r: 1, g: 2, b: 3 } }
            }
            let name = fmt::sprintf("%s table=%v", tc.name, with_table)
            let (cfg, mutable err) = decode_config(bytes::new_reader(bb.bytes()))
            if err != nil {
                t.errorf("%s: DecodeConfig: %v", name, err)
                continue
            }
            if (cfg.width != 1) or (cfg.height != 1) {
                t.errorf("%s: DecodeConfig size = %dx%d, want 1x1", name, cfg.width, cfg.height)
            }
            let (img, _tmp) = decode(bytes::new_reader(bb.bytes()))
            err = _tmp
            if err != nil {
                t.errorf("%s: Decode: %v", name, err)
                continue
            }
            {
                let got = color::rgba_model.convert(img.at(0, 0))
                if got != want {
                    t.errorf("%s: pixel = %v, want %v", name, got, want)
                }
            }
        }
    }
}

// TestTruncatedColorTable tests that a 24 or 32 bits per pixel image whose
// color table is cut short returns an error instead of panicking.
export function test_truncated_color_table(t: &testing::T) {
    for bpp in ([uint16]) { 24, 32 } {
        let full = BmpBuilder { width: 1, height: 1, planes: 1, bits_per_pixel: bpp, colors_used: 1, color_table: ([ColorTableEntry]) { ColorTableEntry { r: 1, g: 2, b: 3 } } }.bytes()
        for cut in ([integer]) { 2, 4 } {
            let b = full[..<full.length() - cut]
            {
                let (_, err) = decode(bytes::new_reader(b))
                if err == nil {
                    t.errorf("bpp=%d cut=%d: Decode succeeded, want error", bpp, cut)
                }
            }
            {
                let (_, err_1) = decode_config(bytes::new_reader(b))
                if err_1 == nil {
                    t.errorf("bpp=%d cut=%d: DecodeConfig succeeded, want error", bpp, cut)
                }
            }
        }
    }
}

// TestEOF tests that decoding a BMP image returns io.ErrUnexpectedEOF
// when there are no headers or data is empty
export function test_eof(t: &testing::T) {
    let (_, err) = decode(bytes::new_reader(nil))
    if err != io::err_unexpected_eof {
        t.errorf("Error should be io.ErrUnexpectedEOF on nil but got %v", err)
    }
}

struct BmpBuilder {
    width: int32,
    height: int32,
    planes: uint16,
    bits_per_pixel: uint16,
    compression: uint32,
    image_size: uint32,
    xppm: uint32,
    yppm: uint32,
    colors_used: uint32,
    colors_important: uint32,
    color_table: [ColorTableEntry],
    data: [byte],
}

struct ColorTableEntry {
    r: byte,
    g: byte,
    b: byte,
}

export function (b: BmpBuilder).bytes() -> [byte] {
    let mutable buf = ([byte]) { 0x42, 0x4d, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x28, 0x00, 0x00, 0x00 }
    buf = binary::little_endian.append_uint32(buf, (b.width as uint32))
    buf = binary::little_endian.append_uint32(buf, (b.height as uint32))
    buf = binary::little_endian.append_uint16(buf, b.planes)
    buf = binary::little_endian.append_uint16(buf, b.bits_per_pixel)
    buf = binary::little_endian.append_uint32(buf, b.compression)
    buf = binary::little_endian.append_uint32(buf, b.image_size)
    buf = binary::little_endian.append_uint32(buf, b.xppm)
    buf = binary::little_endian.append_uint32(buf, b.yppm)
    buf = binary::little_endian.append_uint32(buf, b.colors_used)
    buf = binary::little_endian.append_uint32(buf, b.colors_important)
    for e in b.color_table {
        buf = buf.appending_all([e.r, e.g, e.b, 0])
    }
    binary::little_endian.put_uint32(buf[10..], (buf.length() as uint32))
    buf = buf.extend(b.data)
    binary::little_endian.put_uint32(buf[2..], (buf.length() as uint32))
    return buf
}
