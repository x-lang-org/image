// Copyright 2016 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

module vector

import fmt
import image
import image.color
import image.draw
import image.png
import math
import math.rand
import os
import path.filepath
import testing

// encodePNG is useful for manually debugging the tests.
function encode_png(dst_filename: string, src: image::Image) -> Error {
    let (f, err) = os::create(dst_filename)
    if err != nil {
        return err
    }
    let enc_err = png::encode(f, src)
    let close_err = f.close()
    if enc_err != nil {
        return enc_err
    }
    return close_err
}

function point_on_circle(center: integer, radius: integer, index: integer, number: integer) -> (float32, float32) {
    let c = (center as float)
    let r = (radius as float)
    let i = (index as float)
    let n = (number as float)
    return (((c + (r * (math::cos((2 * math::PI * i) / n)))) as float32), ((c + (r * (math::sin((2 * math::PI * i) / n)))) as float32))
}

export function test_rasterize_out_of_bounds(t: &testing::T) {
    const TMP_DIR = ""
    const CENTER = 16
    const RADIUS = 20
    const N = 16
    let z: Rasterizer = Rasterizer {}
    {
        let mutable i = 0
        while i < N {
            {
                let mutable j = 1
                while j < (N / 2) {
                    z.reset(2 * CENTER, 2 * CENTER)
                    z.move_to(1 * CENTER, 1 * CENTER)
                    z.line_to(point_on_circle(CENTER, RADIUS, i + 0, N))
                    z.line_to(point_on_circle(CENTER, RADIUS, i + j, N))
                    z.close_path()
                    z.move_to(0 * CENTER, 0 * CENTER)
                    z.line_to(0 * CENTER, 2 * CENTER)
                    z.line_to(2 * CENTER, 2 * CENTER)
                    z.line_to(2 * CENTER, 0 * CENTER)
                    z.close_path()
                    let dst = image::new_alpha(z.bounds())
                    z.draw(dst, dst.bounds(), image::opaque, image::Point {})
                    if TMP_DIR == "" {
                        j += 1
                        continue
                    }
                    let filename = filepath::join(TMP_DIR, fmt::sprintf("out-%02d-%02d.png", i, j))
                    {
                        let err = encode_png(filename, dst)
                        if err != nil {
                            t.error(err)
                        }
                    }
                    t.logf("wrote %s", filename)
                    j += 1
                }
            }
            i += 1
        }
    }
}

export function test_rasterize_polygon(t: &testing::T) {
    let z: Rasterizer = Rasterizer {}
    {
        let mutable radius = 4
        while radius <= 256 {
            {
                let mutable n = 3
                while n <= 19 {
                    z.reset(2 * radius, 2 * radius)
                    z.move_to(((2 * radius) as float32), ((1 * radius) as float32))
                    {
                        let mutable i = 1
                        while i < n {
                            z.line_to(point_on_circle(radius, radius, i, n))
                            i += 1
                        }
                    }
                    z.close_path()
                    let dst = image::new_alpha(z.bounds())
                    z.draw(dst, dst.bounds(), image::opaque, image::Point {})
                    {
                        let err = check_corners_center(dst)
                        if err != nil {
                            t.errorf("radius=%d, n=%d: %v", radius, n, err)
                        }
                    }
                    n += 4
                }
            }
            radius *= 2
        }
    }
}

export function test_rasterize_almost_axis_aligned(t: &testing::T) {
    let z = new_rasterizer(8, 8)
    z.move_to(2, 2)
    z.line_to(6, math::nextafter32(2, 0))
    z.line_to(6, 6)
    z.line_to(math::nextafter32(2, 0), 6)
    z.close_path()
    let dst = image::new_alpha(z.bounds())
    z.draw(dst, dst.bounds(), image::opaque, image::Point {})
    {
        let err = check_corners_center(dst)
        if err != nil {
            t.error(err)
        }
    }
}

export function test_rasterize_wide_almost_horizontal_lines(t: &testing::T) {
    let z: Rasterizer = Rasterizer {}
    {
        let mutable i = (3 as uint)
        while i < 16 {
            let x = (((1 << i) as integer) as float32)
            z.reset(8, 8)
            z.move_to(-x, 3)
            z.line_to(+x, 4)
            z.line_to(+x, 6)
            z.line_to(-x, 6)
            z.close_path()
            let dst = image::new_alpha(z.bounds())
            z.draw(dst, dst.bounds(), image::opaque, image::Point {})
            {
                let err = check_corners_center(dst)
                if err != nil {
                    t.errorf("i=%d: %v", i, err)
                }
            }
            i += 1
        }
    }
}

export function test_rasterize30_degrees(t: &testing::T) {
    let z = new_rasterizer(8, 8)
    z.move_to(4, 4)
    z.line_to(8, 4)
    z.line_to(4, 6)
    z.close_path()
    let dst = image::new_alpha(z.bounds())
    z.draw(dst, dst.bounds(), image::opaque, image::Point {})
    {
        let err = check_corners_center(dst)
        if err != nil {
            t.error(err)
        }
    }
}

export function test_rasterize_random_line_tos(t: &testing::T) {
    let z: Rasterizer = Rasterizer {}
    {
        let mutable i = 5
        while i < 50 {
            let (mutable n, rng) = (0, rand::new(rand::new_source((i as int64))))
            z.reset(i + 2, i + 2)
            z.move_to(((i / 2) as float32), ((i / 2) as float32))
            while rng.intn(16) != 0 {
                let x = 1 + rng.intn(i)
                let y = 1 + rng.intn(i)
                z.line_to((x as float32), (y as float32))
                n += 1
            }
            z.close_path()
            let dst = image::new_alpha(z.bounds())
            z.draw(dst, dst.bounds(), image::opaque, image::Point {})
            {
                let err = check_corners(dst)
                if err != nil {
                    t.errorf("i=%d (%d nodes): %v", i, n, err)
                }
            }
            i += 1
        }
    }
}

// checkCornersCenter checks that the corners of the image are all 0x00 and the
// center is 0xff.
function check_corners_center(m: &image::Alpha) -> Error {
    {
        let err = check_corners(m)
        if err != nil {
            return err
        }
    }
    let size = m.bounds().size()
    let center = m.pix[((size.y / 2) * m.stride) + (size.x / 2)]
    if center != 0xff {
        return fmt::errorf("center: got %#02x, want 0xff", center)
    }
    return nil
}

// checkCorners checks that the corners of the image are all 0x00.
function check_corners(m: &image::Alpha) -> Error {
    let size = m.bounds().size()
    let corners = ([uint8; 4]) { m.pix[(((0 * size.y) + 0) * m.stride) + ((0 * size.x) + 0)], m.pix[(((0 * size.y) + 0) * m.stride) + ((1 * size.x) - 1)], m.pix[(((1 * size.y) - 1) * m.stride) + ((0 * size.x) + 0)], m.pix[(((1 * size.y) - 1) * m.stride) + ((1 * size.x) - 1)] }
    if corners != ([uint8; 4])::zero() {
        return fmt::errorf("corners were not all zero: %v", corners)
    }
    return nil
}

let basic_mask = ([byte]) { 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xe3, 0xaa, 0x3e, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xfa, 0x5f, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xfc, 0x24, 0x00, 0x00, 0x00, 0x00, 0x00, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xa1, 0x00, 0x00, 0x00, 0x00, 0x00, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xfc, 0x14, 0x00, 0x00, 0x00, 0x00, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0x4a, 0x00, 0x00, 0x00, 0x00, 0xcc, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0x81, 0x00, 0x00, 0x00, 0x00, 0x66, 0xff, 0xff, 0xff, 0xff, 0xff, 0xef, 0xe4, 0xff, 0xff, 0xff, 0xb6, 0x00, 0x00, 0x00, 0x00, 0x0c, 0xf2, 0xff, 0xff, 0xfe, 0x9e, 0x15, 0x00, 0x15, 0x96, 0xff, 0xce, 0x00, 0x00, 0x00, 0x00, 0x00, 0x88, 0xfc, 0xe3, 0x43, 0x00, 0x00, 0x00, 0x00, 0x06, 0xcd, 0xdc, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x10, 0x0f, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x25, 0xde, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x56, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00 }

function test_basic_path(t: &testing::T, prefix: string, dst: draw::Image, src: image::Image, op: draw::Op, want: [byte]) {
    let mutable z = new_rasterizer(16, 16)
    z.move_to(2, 2)
    z.line_to(8, 2)
    z.quad_to(14, 2, 14, 14)
    z.cube_to(8, 2, 5, 20, 2, 8)
    z.close_path()
    z.draw_op = op
    z.draw(dst, z.bounds(), src, image::Point {})
    let mutable got: [byte] = nil
    when dst is {
        &image::Alpha as dst_1 => {
            got = dst_1.pix
        }
        &image::RGBA as dst_1 => {
            got = dst_1.pix
        }
        _ => {
            let dst_1 = dst
            t.errorf("%s: unrecognized dst image type %T", prefix, dst_1)
        }
    }
    if got.length() != want.length() {
        t.errorf("%s: len(got)=%d and len(want)=%d differ", prefix, got.length(), want.length())
        return
    }
    for i in 0..<got.length() {
        let delta = (got[i] as integer) - (want[i] as integer)
        if (delta < -2) or (+2 < delta) {
            t.errorf("%s: i=%d: got %#02x, want %#02x", prefix, i, got[i], want[i])
            return
        }
    }
}

export function test_basic_path_dst_alpha(t: &testing::T) {
    for background in ([uint8]) { 0x00, 0x80 } {
        for op in ([draw::Op]) { draw::OVER, draw::SRC } {
            for x_padding in ([integer]) { 0, 7 } {
                let bounds = image::rect(0, 0, 16 + x_padding, 16)
                let mutable dst = image::new_alpha(bounds)
                for i in 0..<dst.pix.length() {
                    dst.pix[i] = background
                }
                let mutable want = ([byte])::with_length(dst.pix.length())
                want.copy_from(dst.pix)
                if (op == draw::OVER) and (background == 0x80) {
                    {
                        let mutable y = 0
                        while y < 16 {
                            {
                                let mutable x = 0
                                while x < 16 {
                                    let ma = basic_mask[(16 * y) + x]
                                    let i_1 = dst.pix_offset(x, y)
                                    want[i_1] = 0xff - ((0xff - ma) / 2)
                                    x += 1
                                }
                            }
                            y += 1
                        }
                    }
                } else {
                    {
                        let mutable y_1 = 0
                        while y_1 < 16 {
                            {
                                let mutable x_1 = 0
                                while x_1 < 16 {
                                    let ma_1 = basic_mask[(16 * y_1) + x_1]
                                    let i_2 = dst.pix_offset(x_1, y_1)
                                    want[i_2] = ma_1
                                    x_1 += 1
                                }
                            }
                            y_1 += 1
                        }
                    }
                }
                let prefix = fmt::sprintf("background=%#02x, op=%v, xPadding=%d", background, op, x_padding)
                test_basic_path(t, prefix, dst, image::opaque, op, want)
            }
        }
    }
}

export function test_basic_path_dst_rgba(t: &testing::T) {
    let blue = image::new_uniform(color::RGBA { r: 0x00, g: 0x00, b: 0xff, a: 0xff })
    for op in ([draw::Op]) { draw::OVER, draw::SRC } {
        for x_padding in ([integer]) { 0, 7 } {
            let bounds = image::rect(0, 0, 16 + x_padding, 16)
            let dst = image::new_rgba(bounds)
            {
                let mutable y = bounds.min.y
                while y < bounds.max.y {
                    {
                        let mutable x = bounds.min.x
                        while x < bounds.max.x {
                            dst.set_rgba(x, y, color::RGBA { r: ((y * 0x07) as uint8), g: ((x * 0x05) as uint8), b: 0x00, a: 0x80 })
                            x += 1
                        }
                    }
                    y += 1
                }
            }
            let mutable want = ([byte])::with_length(dst.pix.length())
            want.copy_from(dst.pix)
            if op == draw::OVER {
                {
                    let mutable y_1 = 0
                    while y_1 < 16 {
                        {
                            let mutable x_1 = 0
                            while x_1 < 16 {
                                let ma = basic_mask[(16 * y_1) + x_1]
                                let i = dst.pix_offset(x_1, y_1)
                                want[i + 0] = (((((0xff - ma) as uint32) * ((y_1 * 0x07) as uint32)) / 0xff) as uint8)
                                want[i + 1] = (((((0xff - ma) as uint32) * ((x_1 * 0x05) as uint32)) / 0xff) as uint8)
                                want[i + 2] = ma
                                want[i + 3] = (ma / 2) + 0x80
                                x_1 += 1
                            }
                        }
                        y_1 += 1
                    }
                }
            } else {
                {
                    let mutable y_2 = 0
                    while y_2 < 16 {
                        {
                            let mutable x_2 = 0
                            while x_2 < 16 {
                                let ma_1 = basic_mask[(16 * y_2) + x_2]
                                let i_1 = dst.pix_offset(x_2, y_2)
                                want[i_1 + 0] = 0x00
                                want[i_1 + 1] = 0x00
                                want[i_1 + 2] = ma_1
                                want[i_1 + 3] = ma_1
                                x_2 += 1
                            }
                        }
                        y_2 += 1
                    }
                }
            }
            let prefix = fmt::sprintf("op=%v, xPadding=%d", op, x_padding)
            test_basic_path(t, prefix, dst, blue, op, want)
        }
    }
}

const BENCHMARK_GLYPH_WIDTH = 893
const BENCHMARK_GLYPH_HEIGHT = 1122

struct BenchmarkGlyphDatum {
    n: uint32,
    px: float32,
    py: float32,
    qx: float32,
    qy: float32,
}

// benchmarkGlyphData is the 'a' glyph from the Roboto Regular font, translated
// so that its top left corner is (0, 0).
let benchmark_glyph_data = ([BenchmarkGlyphDatum]) { BenchmarkGlyphDatum { n: 0, px: 699, py: 1102, qx: 0, qy: 0 }, BenchmarkGlyphDatum { n: 2, px: 683, py: 1070, qx: 673, qy: 988 }, BenchmarkGlyphDatum { n: 2, px: 544, py: 1122, qx: 365, qy: 1122 }, BenchmarkGlyphDatum { n: 2, px: 205, py: 1122, qx: 102.5, qy: 1031.5 }, BenchmarkGlyphDatum { n: 2, px: 0, py: 941, qx: 0, qy: 802 }, BenchmarkGlyphDatum { n: 2, px: 0, py: 633, qx: 128.5, qy: 539.5 }, BenchmarkGlyphDatum { n: 2, px: 257, py: 446, qx: 490, qy: 446 }, BenchmarkGlyphDatum { n: 1, px: 670, py: 446, qx: 0, qy: 0 }, BenchmarkGlyphDatum { n: 1, px: 670, py: 361, qx: 0, qy: 0 }, BenchmarkGlyphDatum { n: 2, px: 670, py: 264, qx: 612, qy: 206.5 }, BenchmarkGlyphDatum { n: 2, px: 554, py: 149, qx: 441, qy: 149 }, BenchmarkGlyphDatum { n: 2, px: 342, py: 149, qx: 275, qy: 199 }, BenchmarkGlyphDatum { n: 2, px: 208, py: 249, qx: 208, qy: 320 }, BenchmarkGlyphDatum { n: 1, px: 22, py: 320, qx: 0, qy: 0 }, BenchmarkGlyphDatum { n: 2, px: 22, py: 239, qx: 79.5, qy: 163.5 }, BenchmarkGlyphDatum { n: 2, px: 137, py: 88, qx: 235.5, qy: 44 }, BenchmarkGlyphDatum { n: 2, px: 334, py: 0, qx: 452, qy: 0 }, BenchmarkGlyphDatum { n: 2, px: 639, py: 0, qx: 745, qy: 93.5 }, BenchmarkGlyphDatum { n: 2, px: 851, py: 187, qx: 855, qy: 351 }, BenchmarkGlyphDatum { n: 1, px: 855, py: 849, qx: 0, qy: 0 }, BenchmarkGlyphDatum { n: 2, px: 855, py: 998, qx: 893, qy: 1086 }, BenchmarkGlyphDatum { n: 1, px: 893, py: 1102, qx: 0, qy: 0 }, BenchmarkGlyphDatum { n: 1, px: 699, py: 1102, qx: 0, qy: 0 }, BenchmarkGlyphDatum { n: 0, px: 392, py: 961, qx: 0, qy: 0 }, BenchmarkGlyphDatum { n: 2, px: 479, py: 961, qx: 557, qy: 916 }, BenchmarkGlyphDatum { n: 2, px: 635, py: 871, qx: 670, qy: 799 }, BenchmarkGlyphDatum { n: 1, px: 670, py: 577, qx: 0, qy: 0 }, BenchmarkGlyphDatum { n: 1, px: 525, py: 577, qx: 0, qy: 0 }, BenchmarkGlyphDatum { n: 2, px: 185, py: 577, qx: 185, qy: 776 }, BenchmarkGlyphDatum { n: 2, px: 185, py: 863, qx: 243, qy: 912 }, BenchmarkGlyphDatum { n: 2, px: 301, py: 961, qx: 392, qy: 961 } }

function scaled_benchmark_glyph_data(height: integer) -> (integer, [BenchmarkGlyphDatum]) {
    let mutable data: [BenchmarkGlyphDatum] = nil
    _ = data
    let scale = (height as float32) / BENCHMARK_GLYPH_HEIGHT
    data = data.extend(benchmark_glyph_data)
    for i in 0..<data.length() {
        data[i].px *= scale
        data[i].py *= scale
        data[i].qx *= scale
        data[i].qy *= scale
    }
    return ((math::ceil(((BENCHMARK_GLYPH_WIDTH * scale) as float)) as integer), data)
}

// benchGlyph benchmarks rasterizing a TrueType glyph.
//
// Note that, compared to the github.com/google/font-go prototype, the height
// here is the height of the bounding box, not the pixels per em used to scale
// a glyph's vectors. A height of 64 corresponds to a ppem greater than 64.
function bench_glyph(b: &testing::B, color_model: byte, loose: boolean, height: integer, op: draw::Op) {
    let (width, data) = scaled_benchmark_glyph_data(height)
    let mutable z = new_rasterizer(width, height)
    let mutable bounds = z.bounds()
    if loose {
        bounds.max.x += 1
    }
    let (mutable dst, mutable src) = ((nil as draw::Image), (nil as image::Image))
    when color_model is {
        'A' => {
            dst = image::new_alpha(bounds)
            src = image::opaque
        }
        'N' => {
            dst = image::new_nrgba(bounds)
            src = image::new_uniform(color::NRGBA { r: 0x40, g: 0x80, b: 0xc0, a: 0xff })
        }
        'R' => {
            dst = image::new_rgba(bounds)
            src = image::new_uniform(color::RGBA { r: 0x40, g: 0x80, b: 0xc0, a: 0xff })
        }
        _ => {
            b.fatal("unsupported color model")
        }
    }
    bounds = z.bounds()
    b.reset_timer()
    {
        let mutable i = 0
        while i < b.n {
            z.reset(width, height)
            z.draw_op = op
            for d in data {
                when d.n is {
                    0 => {
                        z.move_to(d.px, d.py)
                    }
                    1 => {
                        z.line_to(d.px, d.py)
                    }
                    2 => {
                        z.quad_to(d.px, d.py, d.qx, d.qy)
                    }
                }
            }
            z.draw(dst, bounds, src, image::Point {})
            i += 1
        }
    }
}

export function benchmark_glyph_alpha16_over(b: &testing::B) {
    bench_glyph(b, 'A', false, 16, draw::OVER)
}

export function benchmark_glyph_alpha16_src(b: &testing::B) {
    bench_glyph(b, 'A', false, 16, draw::SRC)
}

export function benchmark_glyph_alpha32_over(b: &testing::B) {
    bench_glyph(b, 'A', false, 32, draw::OVER)
}

export function benchmark_glyph_alpha32_src(b: &testing::B) {
    bench_glyph(b, 'A', false, 32, draw::SRC)
}

export function benchmark_glyph_alpha64_over(b: &testing::B) {
    bench_glyph(b, 'A', false, 64, draw::OVER)
}

export function benchmark_glyph_alpha64_src(b: &testing::B) {
    bench_glyph(b, 'A', false, 64, draw::SRC)
}

export function benchmark_glyph_alpha128_over(b: &testing::B) {
    bench_glyph(b, 'A', false, 128, draw::OVER)
}

export function benchmark_glyph_alpha128_src(b: &testing::B) {
    bench_glyph(b, 'A', false, 128, draw::SRC)
}

export function benchmark_glyph_alpha256_over(b: &testing::B) {
    bench_glyph(b, 'A', false, 256, draw::OVER)
}

export function benchmark_glyph_alpha256_src(b: &testing::B) {
    bench_glyph(b, 'A', false, 256, draw::SRC)
}

export function benchmark_glyph_alpha1024_over(b: &testing::B) {
    bench_glyph(b, 'A', false, 1024, draw::OVER)
}

export function benchmark_glyph_alpha1024_src(b: &testing::B) {
    bench_glyph(b, 'A', false, 1024, draw::SRC)
}

export function benchmark_glyph_alpha_loose16_over(b: &testing::B) {
    bench_glyph(b, 'A', true, 16, draw::OVER)
}

export function benchmark_glyph_alpha_loose16_src(b: &testing::B) {
    bench_glyph(b, 'A', true, 16, draw::SRC)
}

export function benchmark_glyph_alpha_loose32_over(b: &testing::B) {
    bench_glyph(b, 'A', true, 32, draw::OVER)
}

export function benchmark_glyph_alpha_loose32_src(b: &testing::B) {
    bench_glyph(b, 'A', true, 32, draw::SRC)
}

export function benchmark_glyph_alpha_loose64_over(b: &testing::B) {
    bench_glyph(b, 'A', true, 64, draw::OVER)
}

export function benchmark_glyph_alpha_loose64_src(b: &testing::B) {
    bench_glyph(b, 'A', true, 64, draw::SRC)
}

export function benchmark_glyph_alpha_loose128_over(b: &testing::B) {
    bench_glyph(b, 'A', true, 128, draw::OVER)
}

export function benchmark_glyph_alpha_loose128_src(b: &testing::B) {
    bench_glyph(b, 'A', true, 128, draw::SRC)
}

export function benchmark_glyph_alpha_loose256_over(b: &testing::B) {
    bench_glyph(b, 'A', true, 256, draw::OVER)
}

export function benchmark_glyph_alpha_loose256_src(b: &testing::B) {
    bench_glyph(b, 'A', true, 256, draw::SRC)
}

export function benchmark_glyph_alpha_loose1024_over(b: &testing::B) {
    bench_glyph(b, 'A', true, 1024, draw::OVER)
}

export function benchmark_glyph_alpha_loose1024_src(b: &testing::B) {
    bench_glyph(b, 'A', true, 1024, draw::SRC)
}

export function benchmark_glyph_rgba16_over(b: &testing::B) {
    bench_glyph(b, 'R', false, 16, draw::OVER)
}

export function benchmark_glyph_rgba16_src(b: &testing::B) {
    bench_glyph(b, 'R', false, 16, draw::SRC)
}

export function benchmark_glyph_rgba32_over(b: &testing::B) {
    bench_glyph(b, 'R', false, 32, draw::OVER)
}

export function benchmark_glyph_rgba32_src(b: &testing::B) {
    bench_glyph(b, 'R', false, 32, draw::SRC)
}

export function benchmark_glyph_rgba64_over(b: &testing::B) {
    bench_glyph(b, 'R', false, 64, draw::OVER)
}

export function benchmark_glyph_rgba64_src(b: &testing::B) {
    bench_glyph(b, 'R', false, 64, draw::SRC)
}

export function benchmark_glyph_rgba128_over(b: &testing::B) {
    bench_glyph(b, 'R', false, 128, draw::OVER)
}

export function benchmark_glyph_rgba128_src(b: &testing::B) {
    bench_glyph(b, 'R', false, 128, draw::SRC)
}

export function benchmark_glyph_rgba256_over(b: &testing::B) {
    bench_glyph(b, 'R', false, 256, draw::OVER)
}

export function benchmark_glyph_rgba256_src(b: &testing::B) {
    bench_glyph(b, 'R', false, 256, draw::SRC)
}

export function benchmark_glyph_rgba1024_over(b: &testing::B) {
    bench_glyph(b, 'R', false, 1024, draw::OVER)
}

export function benchmark_glyph_rgba1024_src(b: &testing::B) {
    bench_glyph(b, 'R', false, 1024, draw::SRC)
}

export function benchmark_glyph_nrgba16_over(b: &testing::B) {
    bench_glyph(b, 'N', false, 16, draw::OVER)
}

export function benchmark_glyph_nrgba16_src(b: &testing::B) {
    bench_glyph(b, 'N', false, 16, draw::SRC)
}

export function benchmark_glyph_nrgba32_over(b: &testing::B) {
    bench_glyph(b, 'N', false, 32, draw::OVER)
}

export function benchmark_glyph_nrgba32_src(b: &testing::B) {
    bench_glyph(b, 'N', false, 32, draw::SRC)
}

export function benchmark_glyph_nrgba64_over(b: &testing::B) {
    bench_glyph(b, 'N', false, 64, draw::OVER)
}

export function benchmark_glyph_nrgba64_src(b: &testing::B) {
    bench_glyph(b, 'N', false, 64, draw::SRC)
}

export function benchmark_glyph_nrgba128_over(b: &testing::B) {
    bench_glyph(b, 'N', false, 128, draw::OVER)
}

export function benchmark_glyph_nrgba128_src(b: &testing::B) {
    bench_glyph(b, 'N', false, 128, draw::SRC)
}

export function benchmark_glyph_nrgba256_over(b: &testing::B) {
    bench_glyph(b, 'N', false, 256, draw::OVER)
}

export function benchmark_glyph_nrgba256_src(b: &testing::B) {
    bench_glyph(b, 'N', false, 256, draw::SRC)
}

export function benchmark_glyph_nrgba1024_over(b: &testing::B) {
    bench_glyph(b, 'N', false, 1024, draw::OVER)
}

export function benchmark_glyph_nrgba1024_src(b: &testing::B) {
    bench_glyph(b, 'N', false, 1024, draw::SRC)
}
