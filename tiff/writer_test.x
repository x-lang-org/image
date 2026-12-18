// Copyright 2012 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

module tiff

import bytes
import image
import io.ioutil
import os
import testing

let roundtrip_tests = ([struct { filename: string, opts: &Options }]) { struct { filename: string, opts: &Options } { filename: "video-001.tiff", opts: nil }, struct { filename: string, opts: &Options } { filename: "video-001-16bit.tiff", opts: nil }, struct { filename: string, opts: &Options } { filename: "video-001-gray.tiff", opts: nil }, struct { filename: string, opts: &Options } { filename: "video-001-gray-16bit.tiff", opts: nil }, struct { filename: string, opts: &Options } { filename: "video-001-paletted.tiff", opts: nil }, struct { filename: string, opts: &Options } { filename: "bw-packbits.tiff", opts: nil }, struct { filename: string, opts: &Options } { filename: "video-001.tiff", opts: &Options { predictor: true } }, struct { filename: string, opts: &Options } { filename: "video-001.tiff", opts: &Options { compression: DEFLATE } }, struct { filename: string, opts: &Options } { filename: "video-001.tiff", opts: &Options { predictor: true, compression: DEFLATE } } }

function open_image(filename: string) -> (image::Image, Error) {
    let (f, err) = os::open(TESTDATA_DIR + filename)
    if err != nil {
        return (nil, err)
    }
    defer f.close()
    return decode(f)
}

export function test_roundtrip(t: &testing::T) {
    for rt in roundtrip_tests {
        let (img, mutable err) = open_image(rt.filename)
        if err != nil {
            t.fatal(err)
        }
        let out = &bytes::Buffer {}
        err = encode(out, img, rt.opts)
        if err != nil {
            t.fatal(err)
        }
        let (img2, _tmp) = decode(&Buffer { buf: out.bytes() })
        err = _tmp
        if err != nil {
            t.fatal(err)
        }
        compare(t, img, img2)
    }
}

// TestRoundtrip2 tests that encoding and decoding an image whose
// origin is not (0, 0) gives the same thing.
export function test_roundtrip2(t: &testing::T) {
    let mutable m0 = image::new_rgba(image::rect(3, 4, 9, 8))
    for i in 0..<m0.pix.length() {
        m0.pix[i] = (i as byte)
    }
    let out = &bytes::Buffer {}
    {
        let err = encode(out, m0, nil)
        if err != nil {
            t.fatal(err)
        }
    }
    let (m1, err_1) = decode(&Buffer { buf: out.bytes() })
    if err_1 != nil {
        t.fatal(err_1)
    }
    compare(t, m0, m1)
}

export function test_unsupported(t: &testing::T) {
    let img = image::new_gray(image::rect(0, 0, 1, 1))
    let out = &bytes::Buffer {}
    let err = encode(out, img, &Options { compression: LZW })
    if err == nil {
        t.error("tiff.Encode(LZW): no error returned, expected an error")
    }
}

function benchmark_encode_1(b: &testing::B, name: string, pixel_size: integer) {
    b.helper()
    let (img, err) = open_image(name)
    if err != nil {
        b.fatal(err)
    }
    let s = img.bounds().size()
    b.set_bytes(((s.x * s.y * pixel_size) as int64))
    b.reset_timer()
    {
        let mutable i = 0
        while i < b.n {
            encode(ioutil::discard, img, nil)
            i += 1
        }
    }
}

export function benchmark_encode(b: &testing::B) {
    benchmark_encode_1(b, "video-001.tiff", 4)
}

export function benchmark_encode_paletted(b: &testing::B) {
    benchmark_encode_1(b, "video-001-paletted.tiff", 1)
}

export function benchmark_encode_gray(b: &testing::B) {
    benchmark_encode_1(b, "video-001-gray.tiff", 1)
}

export function benchmark_encode_gray16(b: &testing::B) {
    benchmark_encode_1(b, "video-001-gray-16bit.tiff", 2)
}

export function benchmark_encode_rgba(b: &testing::B) {
    benchmark_encode_1(b, "video-001.tiff", 4)
}

export function benchmark_encode_rgba64(b: &testing::B) {
    benchmark_encode_1(b, "video-001-16bit.tiff", 8)
}
