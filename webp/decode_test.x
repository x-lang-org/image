// Copyright 2014 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

module webp

import bytes
import compress.bzip2
import fmt
import image
import image.png
import io
import io.ioutil
import os
import strings
import testing

// hex is like fmt.Sprintf("% x", x) but also inserts dots every 16 bytes, to
// delineate VP8 macroblock boundaries.
function hex(mutable x: [byte]) -> string {
    let buf = &bytes::Buffer {}
    while x.length() > 0 {
        let mutable n = x.length()
        if n > 16 {
            n = 16
        }
        fmt::fprintf(buf, " . % x", x[..<n])
        x = x[n..]
    }
    return buf.string()
}

function test_decode_lossy(t: &testing::T, tc: string, with_alpha: boolean) {
    let mutable webp_filename = "../testdata/" + tc + ".lossy.webp"
    let mutable png_filename = webp_filename + ".ycbcr.png"
    if with_alpha {
        webp_filename = "../testdata/" + tc + ".lossy-with-alpha.webp"
        png_filename = webp_filename + ".nycbcra.png"
    }
    let (f0, mutable err) = os::open(webp_filename)
    if err != nil {
        t.errorf("%s: Open WEBP: %v", tc, err)
        return
    }
    defer f0.close()
    let (img0, _tmp) = decode(f0)
    err = _tmp
    if err != nil {
        t.errorf("%s: Decode WEBP: %v", tc, err)
        return
    }
    let mutable m0: &image::YCbCr = nil
    let mutable a0: &image::NYCbCrA = nil
    let mutable ok: boolean = false
    if with_alpha {
        (a0, ok) = assert_as<&image::NYCbCrA>(img0)
        if ok {
            m0 = &a0.y_cb_cr
        }
    } else {
        (m0, ok) = assert_as<&image::YCbCr>(img0)
    }
    if not ok or (m0.subsample_ratio != image::Y_CB_CR_SUBSAMPLE_RATIO420) {
        t.errorf("%s: decoded WEBP image is not a 4:2:0 YCbCr or 4:2:0 NYCbCrA", tc)
        return
    }
    let (w, h) = (m0.bounds().dx(), m0.bounds().dy())
    let (w2, h2) = ((((w + 1) / 2) as integer), (((h + 1) / 2) as integer))
    let (f1, _tmp_1) = os::open(png_filename)
    err = _tmp_1
    if err != nil {
        t.errorf("%s: Open PNG: %v", tc, err)
        return
    }
    defer f1.close()
    let (img1, _tmp_2) = png::decode(f1)
    err = _tmp_2
    if err != nil {
        t.errorf("%s: Open PNG: %v", tc, err)
        return
    }
    let (png_w, mutable png_h) = (2 * w2, h + h2)
    if with_alpha {
        png_h += h
    }
    {
        let (got, want) = (img1.bounds(), image::rect(0, 0, png_w, png_h))
        if got != want {
            t.errorf("%s: bounds0: got %v, want %v", tc, got, want)
            return
        }
    }
    let (m1, _tmp_3) = try_as<&image::Gray>(img1)
    ok = _tmp_3
    if not ok {
        t.errorf("%s: decoded PNG image is not a Gray", tc)
        return
    }
    struct Plane {
        name: string,
        m0_pix: [uint8],
        m0_stride: integer,
        m1_rect: image::Rectangle,
    }
    let mutable planes = ([Plane]) { Plane { name: "Y", m0_pix: m0.y, m0_stride: m0.y_stride, m1_rect: image::rect(0, 0, w, h) }, Plane { name: "Cb", m0_pix: m0.cb, m0_stride: m0.c_stride, m1_rect: image::rect(0 * w2, h, 1 * w2, h + h2) }, Plane { name: "Cr", m0_pix: m0.cr, m0_stride: m0.c_stride, m1_rect: image::rect(1 * w2, h, 2 * w2, h + h2) } }
    if with_alpha {
        planes = planes.appending(Plane { name: "A", m0_pix: a0.a, m0_stride: a0.a_stride, m1_rect: image::rect(0, h + h2, w, (2 * h) + h2) })
    }
    for plane in planes {
        let dx = plane.m1_rect.dx()
        let (mutable n_diff, mutable diff) = (0, ([byte])::with_length(dx))
        {
            let (mutable j, mutable y) = (0, plane.m1_rect.min.y)
            while y < plane.m1_rect.max.y {
                let got_1 = plane.m0_pix[j * plane.m0_stride..][..<dx]
                let want_1 = m1.pix[(y * m1.stride) + plane.m1_rect.min.x..][..<dx]
                if bytes::equal(got_1, want_1) {
                    (j, y) = (j + 1, y + 1)
                    continue
                }
                n_diff += 1
                if n_diff > 10 {
                    t.errorf("%s: %s plane: more rows differ", tc, plane.name)
                    break
                }
                for i in 0..<got_1.length() {
                    diff[i] = got_1[i] - want_1[i]
                }
                t.errorf("%s: %s plane: m0 row %d, m1 row %d\ngot %s\nwant%s\ndiff%s", tc, plane.name, j, y, hex(got_1), hex(want_1), hex(diff))
                (j, y) = (j + 1, y + 1)
            }
        }
    }
}

export function test_decode_vp8(t: &testing::T) {
    let test_cases = ([string]) { "blue-purple-pink", "blue-purple-pink-large.no-filter", "blue-purple-pink-large.simple-filter", "blue-purple-pink-large.normal-filter", "video-001", "yellow_rose" }
    for tc in test_cases {
        test_decode_lossy(t, tc, false)
    }
}

export function test_decode_vp8_x_alpha(t: &testing::T) {
    let test_cases = ([string]) { "yellow_rose" }
    for tc in test_cases {
        test_decode_lossy(t, tc, true)
    }
}

export function test_decode_vp8_l(t: &testing::T) {
    let test_cases = ([struct { name: string, f0: string, f1: string, want_err: string }]) { struct { name: string, f0: string, f1: string, want_err: string } { name: "blue-purple-pink" }, struct { name: string, f0: string, f1: string, want_err: string } { name: "blue-purple-pink-large" }, struct { name: string, f0: string, f1: string, want_err: string } { name: "gopher-doc.1bpp" }, struct { name: string, f0: string, f1: string, want_err: string } { name: "gopher-doc.2bpp" }, struct { name: string, f0: string, f1: string, want_err: string } { name: "gopher-doc.4bpp" }, struct { name: string, f0: string, f1: string, want_err: string } { name: "gopher-doc.8bpp" }, struct { name: string, f0: string, f1: string, want_err: string } { name: "gopher-doc.with-alpha" }, struct { name: string, f0: string, f1: string, want_err: string } { name: "tux" }, struct { name: string, f0: string, f1: string, want_err: string } { name: "yellow_rose" }, struct { name: string, f0: string, f1: string, want_err: string } { name: "remapped hgroups", f0: "gopher-doc.skip-hgroup.lossless.webp", f1: "gopher-doc.8bpp.png" }, struct { name: string, f0: string, f1: string, want_err: string } { name: "large VP8L huffman index", f0: "large-huffman-index.lossless.webp.bz2", want_err: "vp8l: too many Huffman trees" } }
    let open_file = function(t_1: &testing::T, test: string, mutable name: string, suffix: string) -> io::Reader {
        t_1.helper()
        if name == "" {
            name = test + suffix
        }
        let (f, err) = os::open("../testdata/" + name)
        if err != nil {
            t_1.fatal(err)
        }
        t_1.cleanup(function() {
            f.close()
        })
        if strings::has_suffix(name, ".bz2") {
            return bzip2::new_reader(f)
        }
        return f
    }
    for tc in test_cases {
        t.run(tc.name, function(t_2: &testing::T) {
            let f0 = open_file(t_2, tc.name, tc.f0, ".lossless.webp")
            let (img0, mutable err_1) = decode(f0)
            if tc.want_err != "" {
                if err_1 == nil {
                    t_2.fatalf("Decode WEBP: succeded, want error %q", tc.want_err)
                }
                if not strings::contains(err_1.error(), tc.want_err) {
                    t_2.fatalf("Decode WEBP: error %q, want %q", err_1, tc.want_err)
                }
                return
            } else if err_1 != nil {
                t_2.fatalf("Decode WEBP: error %q, want success", err_1)
            }
            let (m0, mutable ok) = try_as<&image::NRGBA>(img0)
            if not ok {
                t_2.fatalf("WEBP image is %T, want *image.NRGBA", img0)
            }
            let mutable name1 = tc.f1
            if name1 == "" {
                name1 = tc.name + ".png"
            }
            let f1 = open_file(t_2, tc.name, tc.f1, ".png")
            let (img1, _tmp) = png::decode(f1)
            err_1 = _tmp
            if err_1 != nil {
                t_2.fatalf("Decode PNG: %v", err_1)
            }
            let (mutable m1, _tmp_1) = try_as<&image::NRGBA>(img1)
            ok = _tmp_1
            if not ok {
                let (rgba1, mutable ok_1) = try_as<&image::RGBA>(img1)
                if not ok_1 {
                    t_2.fatalf("PNG image is %T, want *image.NRGBA", img1)
                }
                if not rgba1.opaque() {
                    t_2.fatalf("PNG image is non-opaque *image.RGBA, want *image.NRGBA")
                }
                m1 = &image::NRGBA { pix: rgba1.pix, stride: rgba1.stride, rect: rgba1.rect }
            }
            let (b0, b1) = (m0.bounds(), m1.bounds())
            if b0 != b1 {
                t_2.fatalf("bounds: got %v, want %v", b0, b1)
            }
            for i in 0..<m0.pix.length() {
                if m0.pix[i] != m1.pix[i] {
                    let y = i / m0.stride
                    let x = (i - (y * m0.stride)) / 4
                    i = 4 * ((y * m0.stride) + x)
                    t_2.fatalf("at (%d, %d):\ngot  %02x %02x %02x %02x\nwant %02x %02x %02x %02x", x, y, m0.pix[i + 0], m0.pix[i + 1], m0.pix[i + 2], m0.pix[i + 3], m1.pix[i + 0], m1.pix[i + 1], m1.pix[i + 2], m1.pix[i + 3])
                }
            }
        })
    }
}

// TestDecodePartitionTooLarge tests that decoding a malformed WEBP image
// doesn't try to allocate an unreasonable amount of memory. This WEBP image
// claims a RIFF chunk length of 0x12345678 bytes (291 MiB) compressed,
// independent of the actual image size (0 pixels wide * 0 pixels high).
//
// This is based on golang.org/issue/10790.
export function test_decode_partition_too_large(t: &testing::T) {
    let data = "RIFF\xff\xff\xff\x7fWEBPVP8 " + "\x78\x56\x34\x12" + "\xbd\x01\x00\x14\x00\x00\xb2\x34\x0a\x9d\x01\x2a\x96\x00\x67\x00"
    let (_, err) = decode(strings::new_reader(data))
    if err == nil {
        t.fatal("got nil error, want non-nil")
    }
    {
        let (got, want) = (err.error(), "too much data")
        if not strings::contains(got, want) {
            t.fatalf("got error %q, want something containing %q", got, want)
        }
    }
}

export function test_duplicate_vp8_x(t: &testing::T) {
    let data = ([byte]) { 'R', 'I', 'F', 'F', 49, 0, 0, 0, 'W', 'E', 'B', 'P', 'V', 'P', '8', 'X', 10, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 'V', 'P', '8', 'X', 10, 0, 0, 0, 0x10, 0, 0, 0, 0, 0, 0, 0, 0, 0 }
    let (_, err) = decode(bytes::new_reader(data))
    if err != err_invalid_format {
        t.fatalf("unexpected error: want %q, got %q", err_invalid_format, err)
    }
}

export function test_vp8_x_image_too_large(t: &testing::T) {
    let data = ([byte]) { 'R', 'I', 'F', 'F', 22, 0, 0, 0, 'W', 'E', 'B', 'P', 'V', 'P', '8', 'X', 10, 0, 0, 0, 1 << 4, 0, 0, 0, 0xff, 0xff, 0x00, 0xff, 0x7f, 0x00 }
    let (_, err) = decode_config(bytes::new_reader(data))
    if err != err_invalid_format {
        t.fatalf("unexpected error: want %q, got %q", err_invalid_format, err)
    }
}

export function test_vp8_x_image_not_quite_too_large(t: &testing::T) {
    let data = ([byte]) { 'R', 'I', 'F', 'F', 22, 0, 0, 0, 'W', 'E', 'B', 'P', 'V', 'P', '8', 'X', 10, 0, 0, 0, 1 << 4, 0, 0, 0, 0xff, 0xff, 0x00, 0xfe, 0x7f, 0x00 }
    let (cfg, err) = decode_config(bytes::new_reader(data))
    if err != nil {
        t.fatalf("unexpected error: want nil, got %q", err)
    }
    let want_width = 0x10000
    let want_height = 0x7fff
    if (cfg.width != want_width) or (cfg.height != want_height) {
        t.fatalf("width x height: got %v x %v, want %v x %v", cfg.width, cfg.height, want_width, want_height)
    }
}

export function test_vp8_x_and_vp8_l_dimension_mismatch(t: &testing::T) {
    for test in ([struct { name: string, file: string }]) { struct { name: string, file: string } { name: "vp8", file: "../testdata/blue-purple-pink.lossless.webp" }, struct { name: string, file: string } { name: "vp8l", file: "../testdata/blue-purple-pink.lossy.webp" } } {
        t.run(test.name, function(t_1: &testing::T) {
            let (mutable vp8_chunk, mutable err) = os::read_file(test.file)
            if err != nil {
                t_1.fatal(err)
            }
            vp8_chunk = vp8_chunk[12..]
            let vp8x_chunk = ([byte]) { 'V', 'P', '8', 'X', 10, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0 }
            let file_size = (((12 + vp8x_chunk.length() + vp8_chunk.length()) - 8) as uint32)
            let mutable data = ("RIFF" as [byte]).appending_all([(file_size as byte), ((file_size >> 8) as byte), ((file_size >> 16) as byte), ((file_size >> 24) as byte)])
            data = data.extend(("WEBP" as [byte]))
            data = data.extend(vp8x_chunk)
            data = data.extend(vp8_chunk)
            (_, err) = decode(bytes::new_reader(data))
            if err != err_invalid_format {
                t_1.fatalf("unexpected error: want %v, got %v", err_invalid_format, err)
            }
        })
    }
}

function benchmark_decode(b: &testing::B, filename: string) {
    let (data, mutable err) = ioutil::read_file("../testdata/blue-purple-pink-large." + filename + ".webp")
    if err != nil {
        b.fatal(err)
    }
    let s = (data as string)
    let (cfg, _tmp) = decode_config(strings::new_reader(s))
    err = _tmp
    if err != nil {
        b.fatal(err)
    }
    b.set_bytes(((cfg.width * cfg.height * 4) as int64))
    b.reset_timer()
    {
        let mutable i = 0
        while i < b.n {
            decode(strings::new_reader(s))
            i += 1
        }
    }
}

export function benchmark_decode_vp8_no_filter(b: &testing::B) {
    benchmark_decode(b, "no-filter.lossy")
}

export function benchmark_decode_vp8_simple_filter(b: &testing::B) {
    benchmark_decode(b, "simple-filter.lossy")
}

export function benchmark_decode_vp8_normal_filter(b: &testing::B) {
    benchmark_decode(b, "normal-filter.lossy")
}

export function benchmark_decode_vp8_l(b: &testing::B) {
    benchmark_decode(b, "lossless")
}
