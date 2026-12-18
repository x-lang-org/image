// Copyright 2013 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

module bmp

import bytes
import image
import image.draw
import io.ioutil
import os
import testing

function open_image(filename: string) -> (image::Image, Error) {
    let (f, err) = os::open(TESTDATA_DIR + filename)
    if err != nil {
        return (nil, err)
    }
    defer f.close()
    return decode(f)
}

function convert_to_rgba(in: image::Image) -> image::Image {
    let b = in.bounds()
    let out = image::new_rgba(b)
    draw::draw(out, b, in, b.min, draw::SRC)
    return out
}

function convert_to_nrgba(in: image::Image) -> image::Image {
    let b = in.bounds()
    let out = image::new_nrgba(b)
    draw::draw(out, b, in, b.min, draw::SRC)
    return out
}

export function test_encode(t: &testing::T) {
    let test_cases = ([string]) { "video-001.bmp", "yellow_rose-small.bmp" }
    for tc in test_cases {
        let (img0, mutable err) = open_image(tc)
        if err != nil {
            t.errorf("%s: Open BMP: %v", tc, err)
            continue
        }
        let buf = &bytes::Buffer {}
        err = encode(buf, img0)
        if err != nil {
            t.errorf("%s: Encode BMP: %v", tc, err)
            continue
        }
        let (img1, _tmp) = decode(buf)
        err = _tmp
        if err != nil {
            t.errorf("%s: Decode BMP: %v", tc, err)
            continue
        }
        err = compare(img0, img1)
        if err != nil {
            t.errorf("%s: Compare BMP: %v", tc, err)
            continue
        }
        let buf2 = &bytes::Buffer {}
        let rgba = convert_to_rgba(img0)
        err = encode(buf2, rgba)
        if err != nil {
            t.errorf("%s: Encode pre-multiplied BMP: %v", tc, err)
            continue
        }
        let (img2, _tmp_1) = decode(buf2)
        err = _tmp_1
        if err != nil {
            t.errorf("%s: Decode pre-multiplied BMP: %v", tc, err)
            continue
        }
        let img3 = convert_to_nrgba(rgba)
        err = compare(img3, img2)
        if err != nil {
            t.errorf("%s: Compare pre-multiplied BMP: %v", tc, err)
        }
    }
}

// BenchmarkEncode benchmarks the encoding of an image.
export function benchmark_encode(b: &testing::B) {
    let (img, err) = open_image("video-001.bmp")
    if err != nil {
        b.fatal(err)
    }
    let s = img.bounds().size()
    b.set_bytes(((s.x * s.y * 4) as int64))
    b.reset_timer()
    {
        let mutable i = 0
        while i < b.n {
            encode(ioutil::discard, img)
            i += 1
        }
    }
}
