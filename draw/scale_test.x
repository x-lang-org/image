// Copyright 2015 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

module draw

import bytes
import flag
import fmt
import image
import image.color
import image.png
import math.rand
import os
import testing
import "golang.org/x/image/math/f64"
import image.jpeg as _

let gen_golden_files = flag::bool_val("gen_golden_files", false, "whether to generate the TestXxx golden files.")

let transform_matrix = function(scale: float, tx: float, ty: float) -> f64::Aff3 {
    const COS30 = 0.866025404
    const SIN30 = 0.5
    return f64::Aff3 { +scale * COS30, -scale * SIN30, tx, +scale * SIN30, +scale * COS30, ty }
}

function encode(filename: string, m: image::Image) -> Error {
    let (f, err) = os::create(filename)
    if err != nil {
        return fmt::errorf("Create: %v", err)
    }
    defer f.close()
    {
        let err_1 = png::encode(f, m)
        if err_1 != nil {
            return fmt::errorf("Encode: %v", err_1)
        }
    }
    return nil
}

// testInterp tests that interpolating the source image gives the exact
// destination image. This is to ensure that any refactoring or optimization of
// the interpolation code doesn't change the behavior. Changing the actual
// algorithm or kernel used by any particular quality setting will obviously
// change the resultant pixels. In such a case, use the gen_golden_files flag
// to regenerate the golden files.
function test_interp(t: &testing::T, w: integer, h: integer, direction: string, prefix: string, suffix: string) {
    let (f, mutable err) = os::open("../testdata/" + prefix + suffix)
    if err != nil {
        t.fatalf("Open: %v", err)
    }
    defer f.close()
    let (src, _, _tmp) = image::decode(f)
    err = _tmp
    if err != nil {
        t.fatalf("Decode: %v", err)
    }
    let (mutable op, mutable scale) = (SRC, 3.75)
    if prefix == "tux" {
        (op, scale) = (OVER, 0.125)
    }
    let green = image::new_uniform(color::RGBA { r: 0x00, g: 0x22, b: 0x11, a: 0xff })
    let test_cases = ({string: Interpolator}) { "nn": nearest_neighbor, "ab": approx_bi_linear, "bl": bi_linear, "cr": catmull_rom }
    for (name, q) in test_cases {
        let golden_filename = fmt::sprintf("../testdata/%s-%s-%s.png", prefix, direction, name)
        let got = image::new_rgba(image::rect(0, 0, w, h))
        copy(got, image::Point {}, green, got.bounds(), SRC, nil)
        if direction == "rotate" {
            q.transform(got, transform_matrix(scale, 40, 10), src, src.bounds(), op, nil)
        } else {
            q.scale(got, got.bounds(), src, src.bounds(), op, nil)
        }
        if *gen_golden_files {
            {
                let mutable err_1 = encode(golden_filename, got)
                if err_1 != nil {
                    t.error(err_1)
                }
            }
            continue
        }
        let (g, mutable err_2) = os::open(golden_filename)
        if err_2 != nil {
            t.errorf("Open: %v", err_2)
            continue
        }
        defer g.close()
        let (want_raw, _tmp_1) = png::decode(g)
        err_2 = _tmp_1
        if err_2 != nil {
            t.errorf("Decode: %v", err_2)
            continue
        }
        let (mutable want, ok) = try_as<&image::RGBA>(want_raw)
        if not ok {
            let b = want_raw.bounds()
            want = image::new_rgba(b)
            draw(want, b, want_raw, b.min, SRC)
        }
        if not image_almost_equal(got, want) {
            t.errorf("%s: actual image differs from golden image", golden_filename)
            continue
        }
    }
}

function image_almost_equal(got: &image::RGBA, want: &image::RGBA) -> boolean {
    if (got.stride != want.stride) or (got.rect != want.rect) or (got.pix.length() != want.pix.length()) {
        return false
    }
    for i in 0..<got.pix.length() {
        let d = (got.pix[i] as integer) - (want.pix[i] as integer)
        if (d < -2) or (2 < d) {
            return false
        }
    }
    return true
}

export function test_scale_down(t: &testing::T) {
    test_interp(t, 100, 100, "down", "go-turns-two", "-280x360.jpeg")
}

export function test_scale_up(t: &testing::T) {
    test_interp(t, 75, 100, "up", "go-turns-two", "-14x18.png")
}

export function test_tform_src(t: &testing::T) {
    test_interp(t, 100, 100, "rotate", "go-turns-two", "-14x18.png")
}

export function test_tform_over(t: &testing::T) {
    test_interp(t, 100, 100, "rotate", "tux", ".png")
}

// TestSimpleTransforms tests Scale and Transform calls that simplify to Copy
// or Scale calls.
export function test_simple_transforms(t: &testing::T) {
    let (f, mutable err) = os::open("../testdata/testpattern.png")
    if err != nil {
        t.fatalf("Open: %v", err)
    }
    defer f.close()
    let (src, _, _tmp) = image::decode(f)
    err = _tmp
    if err != nil {
        t.fatalf("Decode: %v", err)
    }
    let dst0 = image::new_rgba(image::rect(0, 0, 120, 150))
    let dst1 = image::new_rgba(image::rect(0, 0, 120, 150))
    for op in ([string]) { "scale/copy", "tform/copy", "tform/scale" } {
        for epsilon in ([float]) { 0, 1e-50, 1e-1 } {
            copy(dst0, image::Point {}, image::transparent, dst0.bounds(), SRC, nil)
            copy(dst1, image::Point {}, image::transparent, dst1.bounds(), SRC, nil)
            when op is {
                "scale/copy" => {
                    let mutable dr = image::rect(10, 30, 10 + 100, 30 + 100)
                    if epsilon > 1e-10 {
                        dr.max.x += 1
                    }
                    copy(dst0, image::Point { x: 10, y: 30 }, src, src.bounds(), SRC, nil)
                    approx_bi_linear.scale(dst1, dr, src, src.bounds(), SRC, nil)
                }
                "tform/copy" => {
                    copy(dst0, image::Point { x: 10, y: 30 }, src, src.bounds(), SRC, nil)
                    approx_bi_linear.transform(dst1, f64::Aff3 { 1, 0 + epsilon, 10, 0, 1, 30 }, src, src.bounds(), SRC, nil)
                }
                "tform/scale" => {
                    approx_bi_linear.scale(dst0, image::rect(10, 50, 10 + 50, 50 + 50), src, src.bounds(), SRC, nil)
                    approx_bi_linear.transform(dst1, f64::Aff3 { 0.5, 0.0 + epsilon, 10, 0.0, 0.5, 50 }, src, src.bounds(), SRC, nil)
                }
            }
            let differ = not bytes::equal(dst0.pix, dst1.pix)
            if epsilon > 1e-10 {
                if not differ {
                    t.errorf("%s yielded same pixels, want different pixels: epsilon=%v", op, epsilon)
                }
            } else {
                if differ {
                    t.errorf("%s yielded different pixels, want same pixels: epsilon=%v", op, epsilon)
                }
            }
        }
    }
}

export function benchmark_simple_scale_copy(b: &testing::B) {
    let dst = image::new_rgba(image::rect(0, 0, 640, 480))
    let src = image::new_rgba(image::rect(0, 0, 400, 300))
    b.reset_timer()
    {
        let mutable i = 0
        while i < b.n {
            approx_bi_linear.scale(dst, image::rect(10, 20, 10 + 400, 20 + 300), src, src.bounds(), SRC, nil)
            i += 1
        }
    }
}

export function benchmark_simple_transform_copy(b: &testing::B) {
    let dst = image::new_rgba(image::rect(0, 0, 640, 480))
    let src = image::new_rgba(image::rect(0, 0, 400, 300))
    b.reset_timer()
    {
        let mutable i = 0
        while i < b.n {
            approx_bi_linear.transform(dst, f64::Aff3 { 1, 0, 10, 0, 1, 20 }, src, src.bounds(), SRC, nil)
            i += 1
        }
    }
}

export function benchmark_simple_transform_scale(b: &testing::B) {
    let dst = image::new_rgba(image::rect(0, 0, 640, 480))
    let src = image::new_rgba(image::rect(0, 0, 400, 300))
    b.reset_timer()
    {
        let mutable i = 0
        while i < b.n {
            approx_bi_linear.transform(dst, f64::Aff3 { 0.5, 0.0, 10, 0.0, 0.5, 20 }, src, src.bounds(), SRC, nil)
            i += 1
        }
    }
}

export function test_ops(t: &testing::T) {
    let blue = image::new_uniform(color::RGBA { r: 0x00, g: 0x00, b: 0xff, a: 0xff })
    let test_cases = ({Op: color::RGBA}) { OVER: color::RGBA { r: 0x7f, g: 0x00, b: 0x80, a: 0xff }, SRC: color::RGBA { r: 0x7f, g: 0x00, b: 0x00, a: 0x7f } }
    for (op, want) in test_cases {
        let dst = image::new_rgba(image::rect(0, 0, 2, 2))
        copy(dst, image::Point {}, blue, dst.bounds(), SRC, nil)
        let src = image::new_rgba(image::rect(0, 0, 1, 1))
        src.set_rgba(0, 0, color::RGBA { r: 0x7f, g: 0x00, b: 0x00, a: 0x7f })
        nearest_neighbor.scale(dst, dst.bounds(), src, src.bounds(), op, nil)
        {
            let got = dst.rgba_at(0, 0)
            if got != want {
                t.errorf("op=%v: got %v, want %v", op, got, want)
            }
        }
    }
}

// TestNegativeWeights tests that scaling by a kernel that produces negative
// weights, such as the Catmull-Rom kernel, doesn't produce an invalid color
// according to Go's alpha-premultiplied model.
export function test_negative_weights(t: &testing::T) {
    let check = function(m: &image::RGBA) -> Error {
        let b = m.bounds()
        {
            let mutable y = b.min.y
            while y < b.max.y {
                {
                    let mutable x = b.min.x
                    while x < b.max.x {
                        {
                            let c = m.rgba_at(x, y)
                            if (c.r > c.a) or (c.g > c.a) or (c.b > c.a) {
                                return fmt::errorf("invalid color.RGBA at (%d, %d): %v", x, y, c)
                            }
                        }
                        x += 1
                    }
                }
                y += 1
            }
        }
        return nil
    }
    let src = image::new_rgba(image::rect(0, 0, 16, 16))
    {
        let mutable y_1 = 0
        while y_1 < 16 {
            {
                let mutable x_1 = 0
                while x_1 < 16 {
                    let a = y_1 * 0x11
                    src.set(x_1, y_1, color::RGBA { r: (((x_1 * 0x11 * a) / 0xff) as uint8), a: (a as uint8) })
                    x_1 += 1
                }
            }
            y_1 += 1
        }
    }
    {
        let err = check(src)
        if err != nil {
            t.fatalf("src image: %v", err)
        }
    }
    let dst = image::new_rgba(image::rect(0, 0, 32, 32))
    catmull_rom.scale(dst, dst.bounds(), src, src.bounds(), OVER, nil)
    {
        let err_1 = check(dst)
        if err_1 != nil {
            t.fatalf("dst image: %v", err_1)
        }
    }
}

function fill_pix(r: &rand::Rand, pixs: [[byte]]...) {
    for pix in pixs {
        for i in 0..<pix.length() {
            pix[i] = (r.intn(256) as uint8)
        }
    }
}

export function test_interp_clip_commute(t: &testing::T) {
    let src = image::new_nrgba(image::rect(0, 0, 20, 20))
    fill_pix(rand::new(rand::new_source(0)), src.pix)
    let outer = image::rect(1, 1, 8, 5)
    let inner = image::rect(2, 3, 6, 5)
    let qs = ([Interpolator]) { nearest_neighbor, approx_bi_linear, catmull_rom }
    for transform in ([boolean]) { false, true } {
        for q in qs {
            let mutable dst0 = image::new_rgba(image::rect(1, 1, 10, 10))
            let mutable dst1 = image::new_rgba(image::rect(1, 1, 10, 10))
            for i in 0..<dst0.pix.length() {
                dst0.pix[i] = ((i / 4) as uint8)
                dst1.pix[i] = ((i / 4) as uint8)
            }
            let mutable interp: (dst: &image::RGBA) -> unit = nil
            if transform {
                interp = function(dst: &image::RGBA) {
                    q.transform(dst, transform_matrix(3.75, 2, 1), src, src.bounds(), OVER, nil)
                }
            } else {
                interp = function(dst_1: &image::RGBA) {
                    q.scale(dst_1, outer, src, src.bounds(), OVER, nil)
                }
            }
            interp(dst0)
            dst0 = assert_as<&image::RGBA>(dst0.sub_image(inner))
            dst1 = assert_as<&image::RGBA>(dst1.sub_image(inner))
            interp(dst1)
            {
                let mutable y = inner.min.y
                label 'loop_:
                while y < inner.max.y {
                    {
                        let mutable x = inner.min.x
                        while x < inner.max.x {
                            {
                                let (c0, c1) = (dst0.rgba_at(x, y), dst1.rgba_at(x, y))
                                if c0 != c1 {
                                    t.errorf("q=%T: at (%d, %d): c0=%v, c1=%v", q, x, y, c0, c1)
                                    break 'loop_
                                }
                            }
                            x += 1
                        }
                    }
                    y += 1
                }
            }
        }
    }
}

// translatedImage is an image m translated by t.
struct TranslatedImage {
    m: image::Image,
    t: image::Point,
}

export function (t: &TranslatedImage).at(x: integer, y: integer) -> color::Color {
    return t.m.at(x - t.t.x, y - t.t.y)
}

export function (t: &TranslatedImage).bounds() -> image::Rectangle {
    return t.m.bounds().add(t.t)
}

export function (t: &TranslatedImage).color_model() -> color::Model {
    return t.m.color_model()
}

// TestSrcTranslationInvariance tests that Scale and Transform are invariant
// under src translations. Specifically, when some source pixels are not in the
// bottom-right quadrant of src coordinate space, we consistently round down,
// not round towards zero.
export function test_src_translation_invariance(t: &testing::T) {
    let (f, mutable err) = os::open("../testdata/testpattern.png")
    if err != nil {
        t.fatalf("Open: %v", err)
    }
    defer f.close()
    let (src, _, _tmp) = image::decode(f)
    err = _tmp
    if err != nil {
        t.fatalf("Decode: %v", err)
    }
    let sr = image::rect(2, 3, 16, 12)
    if not sr.in(src.bounds()) {
        t.fatalf("src bounds too small: got %v", src.bounds())
    }
    let qs = ([Interpolator]) { nearest_neighbor, approx_bi_linear, catmull_rom }
    let deltas = ([image::Point]) { image::Point { x: +0, y: +0 }, image::Point { x: +0, y: +5 }, image::Point { x: +0, y: -5 }, image::Point { x: +5, y: +0 }, image::Point { x: -5, y: +0 }, image::Point { x: +8, y: +8 }, image::Point { x: +8, y: -8 }, image::Point { x: -8, y: +8 }, image::Point { x: -8, y: -8 } }
    let m00 = transform_matrix(3.75, 0, 0)
    for transform in ([boolean]) { false, true } {
        for q in qs {
            let want = image::new_rgba(image::rect(0, 0, 20, 20))
            if transform {
                q.transform(want, m00, src, sr, OVER, nil)
            } else {
                q.scale(want, want.bounds(), src, sr, OVER, nil)
            }
            for delta in deltas {
                let tsrc = &TranslatedImage { m: src, t: delta }
                let got = image::new_rgba(image::rect(0, 0, 20, 20))
                if transform {
                    let m = mat_mul(&m00, (function() -> &f64::Aff3 { let mutable v = f64::Aff3 { 1, 0, -(delta.x as float), 0, 1, -(delta.y as float) }; return &v })())
                    q.transform(got, m, tsrc, sr.add(delta), OVER, nil)
                } else {
                    q.scale(got, got.bounds(), tsrc, sr.add(delta), OVER, nil)
                }
                if not bytes::equal(got.pix, want.pix) {
                    t.errorf("pix differ for delta=%v, transform=%t, q=%T", delta, transform, q)
                }
            }
        }
    }
}

export function test_src_mask(t: &testing::T) {
    let src_mask = image::new_rgba(image::rect(0, 0, 23, 1))
    src_mask.set_rgba(19, 0, color::RGBA { r: 0x00, g: 0x00, b: 0x00, a: 0x7f })
    src_mask.set_rgba(20, 0, color::RGBA { r: 0x00, g: 0x00, b: 0x00, a: 0xff })
    src_mask.set_rgba(21, 0, color::RGBA { r: 0x00, g: 0x00, b: 0x00, a: 0x3f })
    src_mask.set_rgba(22, 0, color::RGBA { r: 0x00, g: 0x00, b: 0x00, a: 0x00 })
    let red = image::new_uniform(color::RGBA { r: 0xff, g: 0x00, b: 0x00, a: 0xff })
    let blue = image::new_uniform(color::RGBA { r: 0x00, g: 0x00, b: 0xff, a: 0xff })
    let dst = image::new_rgba(image::rect(0, 0, 6, 1))
    copy(dst, image::Point {}, blue, dst.bounds(), SRC, nil)
    nearest_neighbor.scale(dst, dst.bounds(), red, image::rect(0, 0, 3, 1), OVER, &Options { src_mask: src_mask, src_mask_p: image::Point { x: 20, y: 0 } })
    let got = ([color::RGBA; 6]) { dst.rgba_at(0, 0), dst.rgba_at(1, 0), dst.rgba_at(2, 0), dst.rgba_at(3, 0), dst.rgba_at(4, 0), dst.rgba_at(5, 0) }
    let want = ([color::RGBA; 6]) { color::RGBA { r: 0xff, g: 0x00, b: 0x00, a: 0xff }, color::RGBA { r: 0xff, g: 0x00, b: 0x00, a: 0xff }, color::RGBA { r: 0x3f, g: 0x00, b: 0xc0, a: 0xff }, color::RGBA { r: 0x3f, g: 0x00, b: 0xc0, a: 0xff }, color::RGBA { r: 0x00, g: 0x00, b: 0xff, a: 0xff }, color::RGBA { r: 0x00, g: 0x00, b: 0xff, a: 0xff } }
    if got != want {
        t.errorf("\ngot  %v\nwant %v", got, want)
    }
}

export function test_dst_mask(t: &testing::T) {
    let dst_mask = image::new_rgba(image::rect(0, 0, 23, 1))
    dst_mask.set_rgba(19, 0, color::RGBA { r: 0x00, g: 0x00, b: 0x00, a: 0x7f })
    dst_mask.set_rgba(20, 0, color::RGBA { r: 0x00, g: 0x00, b: 0x00, a: 0xff })
    dst_mask.set_rgba(21, 0, color::RGBA { r: 0x00, g: 0x00, b: 0x00, a: 0x3f })
    dst_mask.set_rgba(22, 0, color::RGBA { r: 0x00, g: 0x00, b: 0x00, a: 0x00 })
    let red = image::new_rgba(image::rect(0, 0, 1, 1))
    red.set_rgba(0, 0, color::RGBA { r: 0xff, g: 0x00, b: 0x00, a: 0xff })
    let blue = image::new_uniform(color::RGBA { r: 0x00, g: 0x00, b: 0xff, a: 0xff })
    let qs = ([Interpolator]) { nearest_neighbor, approx_bi_linear, catmull_rom }
    for q in qs {
        let dst = image::new_rgba(image::rect(0, 0, 3, 1))
        copy(dst, image::Point {}, blue, dst.bounds(), SRC, nil)
        q.scale(dst, dst.bounds(), red, red.bounds(), OVER, &Options { dst_mask: dst_mask, dst_mask_p: image::Point { x: 20, y: 0 } })
        let got = ([color::RGBA; 3]) { dst.rgba_at(0, 0), dst.rgba_at(1, 0), dst.rgba_at(2, 0) }
        let want = ([color::RGBA; 3]) { color::RGBA { r: 0xff, g: 0x00, b: 0x00, a: 0xff }, color::RGBA { r: 0x3f, g: 0x00, b: 0xc0, a: 0xff }, color::RGBA { r: 0x00, g: 0x00, b: 0xff, a: 0xff } }
        if got != want {
            t.errorf("q=%T:\ngot  %v\nwant %v", q, got, want)
        }
    }
}

export function test_rect_dst_mask(t: &testing::T) {
    let (f, mutable err) = os::open("../testdata/testpattern.png")
    if err != nil {
        t.fatalf("Open: %v", err)
    }
    defer f.close()
    let (src, _, _tmp) = image::decode(f)
    err = _tmp
    if err != nil {
        t.fatalf("Decode: %v", err)
    }
    let m00 = transform_matrix(1, 0, 0)
    let bounds = image::rect(0, 0, 50, 50)
    let dst_outside = image::new_rgba(bounds)
    {
        let mutable y = bounds.min.y
        while y < bounds.max.y {
            {
                let mutable x = bounds.min.x
                while x < bounds.max.x {
                    dst_outside.set_rgba(x, y, color::RGBA { r: ((5 * x) as uint8), g: ((5 * y) as uint8), b: 0x00, a: 0xff })
                    x += 1
                }
            }
            y += 1
        }
    }
    let mk = function(q: Transformer, dst_mask: image::Image, dst_mask_p: image::Point) -> &image::RGBA {
        let m = image::new_rgba(bounds)
        copy(m, bounds.min, dst_outside, bounds, SRC, nil)
        q.transform(m, m00, src, src.bounds(), OVER, &Options { dst_mask: dst_mask, dst_mask_p: dst_mask_p })
        return m
    }
    let qs = ([Interpolator]) { nearest_neighbor, approx_bi_linear, catmull_rom }
    let dst_mask_ps = ([image::Point]) { image::Point { x: 0, y: 0 }, image::Point { x: 5, y: 7 }, image::Point { x: -3, y: 0 } }
    let rect = image::rect(10, 10, 30, 40)
    for q_1 in qs {
        for dst_mask_p_1 in dst_mask_ps {
            let dst_inside = mk(q_1, nil, image::Point {})
            for wrap in ([boolean]) { false, true } {
                let mutable dst_mask_1 = (rect as image::Image)
                if wrap {
                    dst_mask_1 = SrcWrapper { Image: dst_mask_1 }
                }
                let dst = mk(q_1, dst_mask_1, dst_mask_p_1)
                let mutable n_error = 0
                {
                    let mutable y_1 = bounds.min.y
                    label 'loop_:
                    while y_1 < bounds.max.y {
                        {
                            let mutable x_1 = bounds.min.x
                            while x_1 < bounds.max.x {
                                let mutable which = dst_outside
                                if (image::Point { x: x_1, y: y_1 }).add(dst_mask_p_1).in(rect) {
                                    which = dst_inside
                                }
                                {
                                    let (got, want) = (dst.rgba_at(x_1, y_1), which.rgba_at(x_1, y_1))
                                    if got != want {
                                        if n_error == 10 {
                                            t.errorf("q=%T dmp=%v wrap=%v: ...and more errors", q_1, dst_mask_p_1, wrap)
                                            break 'loop_
                                        }
                                        n_error += 1
                                        t.errorf("q=%T dmp=%v wrap=%v: x=%3d y=%3d: got %v, want %v", q_1, dst_mask_p_1, wrap, x_1, y_1, got, want)
                                    }
                                }
                                x_1 += 1
                            }
                        }
                        y_1 += 1
                    }
                }
            }
        }
    }
}

export function test_dst_mask_same_size_copy(t: &testing::T) {
    let bounds = image::rect(0, 0, 42, 42)
    let src = image::opaque
    let dst = image::new_rgba(bounds)
    let mask = image::new_rgba(bounds)
    copy(dst, image::Point {}, src, bounds, SRC, &Options { dst_mask: mask })
}

export function test_scale_rgba64_image_allocations(t: &testing::T) {
    let src = image::new_rgba64(image::rect(0, 0, 16, 32))
    let dst = image::new_rgba64(image::rect(0, 0, 32, 16))
    fill_pix(rand::new(rand::new_source(1)), src.pix, dst.pix)
    t.run("Over", function(t_1: &testing::T) {
        let allocs = testing::allocs_per_run(10, function() {
            catmull_rom.scale(dst, dst.bounds(), src, src.bounds(), OVER, nil)
        })
        if allocs > 8 {
            t_1.errorf("too many allocations: %v", allocs)
        }
    })
    t.run("Src", function(t_2: &testing::T) {
        let allocs_1 = testing::allocs_per_run(10, function() {
            catmull_rom.scale(dst, dst.bounds(), src, src.bounds(), SRC, nil)
        })
        if allocs_1 > 8 {
            t_2.errorf("too many allocations: %v", allocs_1)
        }
    })
}

export function test_transform_rgba64_image_allocations(t: &testing::T) {
    let src = image::new_rgba64(image::rect(0, 0, 16, 32))
    let dst = image::new_rgba64(image::rect(0, 0, 32, 16))
    fill_pix(rand::new(rand::new_source(1)), src.pix, dst.pix)
    let mat = f64::Aff3 { 2, 0, 0, 0, 0.5, 0 }
    t.run("Over", function(t_1: &testing::T) {
        let allocs = testing::allocs_per_run(10, function() {
            catmull_rom.transform(dst, mat, src, src.bounds(), OVER, nil)
        })
        if allocs > 8 {
            t_1.errorf("too many allocations: %v", allocs)
        }
    })
    t.run("Src", function(t_2: &testing::T) {
        let allocs_1 = testing::allocs_per_run(10, function() {
            catmull_rom.transform(dst, mat, src, src.bounds(), SRC, nil)
        })
        if allocs_1 > 8 {
            t_2.errorf("too many allocations: %v", allocs_1)
        }
    })
}

// The fooWrapper types wrap the dst or src image to avoid triggering the
// type-specific fast path implementations.
struct DstWrapper {
    export Image,
}
struct SrcWrapper {
    export image::Image,
}

function src_gray(bounds_hint: image::Rectangle) -> (image::Image, Error) {
    let m = image::new_gray(bounds_hint)
    fill_pix(rand::new(rand::new_source(0)), m.pix)
    return (m, nil)
}

function src_nrgba(bounds_hint: image::Rectangle) -> (image::Image, Error) {
    let m = image::new_nrgba(bounds_hint)
    fill_pix(rand::new(rand::new_source(1)), m.pix)
    return (m, nil)
}

function src_rgba(bounds_hint: image::Rectangle) -> (image::Image, Error) {
    let mutable m = image::new_rgba(bounds_hint)
    fill_pix(rand::new(rand::new_source(2)), m.pix)
    {
        let mutable i = 0
        while i < m.pix.length() {
            m.pix[i + 0] = ((((m.pix[i + 0] as uint32) * (m.pix[i + 3] as uint32)) / 0xff) as uint8)
            m.pix[i + 1] = ((((m.pix[i + 1] as uint32) * (m.pix[i + 3] as uint32)) / 0xff) as uint8)
            m.pix[i + 2] = ((((m.pix[i + 2] as uint32) * (m.pix[i + 3] as uint32)) / 0xff) as uint8)
            i += 4
        }
    }
    return (m, nil)
}

function src_unif(bounds_hint: image::Rectangle) -> (image::Image, Error) {
    return (image::new_uniform(color::RGBA64 { r: 0x1234, g: 0x5555, b: 0x9181, a: 0xbeef }), nil)
}

function src_y_cb_cr(bounds_hint: image::Rectangle) -> (image::Image, Error) {
    let m = image::new_y_cb_cr(bounds_hint, image::Y_CB_CR_SUBSAMPLE_RATIO420)
    fill_pix(rand::new(rand::new_source(3)), m.y, m.cb, m.cr)
    return (m, nil)
}

function src_rgba64(bounds_hint: image::Rectangle) -> (image::Image, Error) {
    let m = image::new_rgba64(bounds_hint)
    fill_pix(rand::new(rand::new_source(4)), m.pix)
    return (m, nil)
}

function src_large(bounds_hint: image::Rectangle) -> (image::Image, Error) {
    return src_y_cb_cr(image::rect(0, 0, 3072, 2304))
}

function src_tux(bounds_hint: image::Rectangle) -> (image::Image, Error) {
    let (f, mutable err) = os::open("../testdata/tux.png")
    if err != nil {
        return (nil, fmt::errorf("Open: %v", err))
    }
    defer f.close()
    let (src, _tmp) = png::decode(f)
    err = _tmp
    if err != nil {
        return (nil, fmt::errorf("Decode: %v", err))
    }
    return (src, nil)
}

function bench_scale(b: &testing::B, w: integer, h: integer, op: Op, srcf: (image::Rectangle) -> (image::Image, Error), q: Interpolator) {
    let dst = image::new_rgba(image::rect(0, 0, w, h))
    let (src, err) = srcf(image::rect(0, 0, 1024, 768))
    if err != nil {
        b.fatal(err)
    }
    let (dr, sr) = (dst.bounds(), src.bounds())
    let mutable scaler = (q as Scaler)
    {
        let (n, ok) = try_as<interface { function new_scaler(integer, integer, integer, integer) -> Scaler }>(q)
        if ok {
            scaler = n.new_scaler(dr.dx(), dr.dy(), sr.dx(), sr.dy())
        }
    }
    b.report_allocs()
    b.reset_timer()
    {
        let mutable i = 0
        while i < b.n {
            scaler.scale(dst, dr, src, sr, op, nil)
            i += 1
        }
    }
}

function bench_tform(b: &testing::B, w: integer, h: integer, op: Op, srcf: (image::Rectangle) -> (image::Image, Error), q: Interpolator) {
    let dst = image::new_rgba(image::rect(0, 0, w, h))
    let (src, err) = srcf(image::rect(0, 0, 1024, 768))
    if err != nil {
        b.fatal(err)
    }
    let sr = src.bounds()
    let m = transform_matrix(3.75, 40, 10)
    b.report_allocs()
    b.reset_timer()
    {
        let mutable i = 0
        while i < b.n {
            q.transform(dst, m, src, sr, op, nil)
            i += 1
        }
    }
}

export function benchmark_scale_nn_large_down(b: &testing::B) {
    bench_scale(b, 200, 150, SRC, src_large, nearest_neighbor)
}

export function benchmark_scale_ab_large_down(b: &testing::B) {
    bench_scale(b, 200, 150, SRC, src_large, approx_bi_linear)
}

export function benchmark_scale_bl_large_down(b: &testing::B) {
    bench_scale(b, 200, 150, SRC, src_large, bi_linear)
}

export function benchmark_scale_cr_large_down(b: &testing::B) {
    bench_scale(b, 200, 150, SRC, src_large, catmull_rom)
}

export function benchmark_scale_nn_down(b: &testing::B) {
    bench_scale(b, 120, 80, SRC, src_tux, nearest_neighbor)
}

export function benchmark_scale_ab_down(b: &testing::B) {
    bench_scale(b, 120, 80, SRC, src_tux, approx_bi_linear)
}

export function benchmark_scale_bl_down(b: &testing::B) {
    bench_scale(b, 120, 80, SRC, src_tux, bi_linear)
}

export function benchmark_scale_cr_down(b: &testing::B) {
    bench_scale(b, 120, 80, SRC, src_tux, catmull_rom)
}

export function benchmark_scale_nn_up(b: &testing::B) {
    bench_scale(b, 800, 600, SRC, src_tux, nearest_neighbor)
}

export function benchmark_scale_ab_up(b: &testing::B) {
    bench_scale(b, 800, 600, SRC, src_tux, approx_bi_linear)
}

export function benchmark_scale_bl_up(b: &testing::B) {
    bench_scale(b, 800, 600, SRC, src_tux, bi_linear)
}

export function benchmark_scale_cr_up(b: &testing::B) {
    bench_scale(b, 800, 600, SRC, src_tux, catmull_rom)
}

export function benchmark_scale_nn_src_rgba(b: &testing::B) {
    bench_scale(b, 200, 150, SRC, src_rgba, nearest_neighbor)
}

export function benchmark_scale_nn_src_unif(b: &testing::B) {
    bench_scale(b, 200, 150, SRC, src_unif, nearest_neighbor)
}

export function benchmark_scale_nn_over_rgba(b: &testing::B) {
    bench_scale(b, 200, 150, OVER, src_rgba, nearest_neighbor)
}

export function benchmark_scale_nn_over_unif(b: &testing::B) {
    bench_scale(b, 200, 150, OVER, src_unif, nearest_neighbor)
}

export function benchmark_tform_nn_src_rgba(b: &testing::B) {
    bench_tform(b, 200, 150, SRC, src_rgba, nearest_neighbor)
}

export function benchmark_tform_nn_src_unif(b: &testing::B) {
    bench_tform(b, 200, 150, SRC, src_unif, nearest_neighbor)
}

export function benchmark_tform_nn_over_rgba(b: &testing::B) {
    bench_tform(b, 200, 150, OVER, src_rgba, nearest_neighbor)
}

export function benchmark_tform_nn_over_unif(b: &testing::B) {
    bench_tform(b, 200, 150, OVER, src_unif, nearest_neighbor)
}

export function benchmark_scale_ab_src_gray(b: &testing::B) {
    bench_scale(b, 200, 150, SRC, src_gray, approx_bi_linear)
}

export function benchmark_scale_ab_src_nrgba(b: &testing::B) {
    bench_scale(b, 200, 150, SRC, src_nrgba, approx_bi_linear)
}

export function benchmark_scale_ab_src_rgba(b: &testing::B) {
    bench_scale(b, 200, 150, SRC, src_rgba, approx_bi_linear)
}

export function benchmark_scale_ab_src_y_cb_cr(b: &testing::B) {
    bench_scale(b, 200, 150, SRC, src_y_cb_cr, approx_bi_linear)
}

export function benchmark_scale_ab_src_rgba64(b: &testing::B) {
    bench_scale(b, 200, 150, SRC, src_rgba64, approx_bi_linear)
}

export function benchmark_scale_ab_over_gray(b: &testing::B) {
    bench_scale(b, 200, 150, OVER, src_gray, approx_bi_linear)
}

export function benchmark_scale_ab_over_nrgba(b: &testing::B) {
    bench_scale(b, 200, 150, OVER, src_nrgba, approx_bi_linear)
}

export function benchmark_scale_ab_over_rgba(b: &testing::B) {
    bench_scale(b, 200, 150, OVER, src_rgba, approx_bi_linear)
}

export function benchmark_scale_ab_over_y_cb_cr(b: &testing::B) {
    bench_scale(b, 200, 150, OVER, src_y_cb_cr, approx_bi_linear)
}

export function benchmark_scale_ab_over_rgba64(b: &testing::B) {
    bench_scale(b, 200, 150, OVER, src_rgba64, approx_bi_linear)
}

export function benchmark_tform_ab_src_gray(b: &testing::B) {
    bench_tform(b, 200, 150, SRC, src_gray, approx_bi_linear)
}

export function benchmark_tform_ab_src_nrgba(b: &testing::B) {
    bench_tform(b, 200, 150, SRC, src_nrgba, approx_bi_linear)
}

export function benchmark_tform_ab_src_rgba(b: &testing::B) {
    bench_tform(b, 200, 150, SRC, src_rgba, approx_bi_linear)
}

export function benchmark_tform_ab_src_y_cb_cr(b: &testing::B) {
    bench_tform(b, 200, 150, SRC, src_y_cb_cr, approx_bi_linear)
}

export function benchmark_tform_ab_src_rgba64(b: &testing::B) {
    bench_tform(b, 200, 150, SRC, src_rgba64, approx_bi_linear)
}

export function benchmark_tform_ab_over_gray(b: &testing::B) {
    bench_tform(b, 200, 150, OVER, src_gray, approx_bi_linear)
}

export function benchmark_tform_ab_over_nrgba(b: &testing::B) {
    bench_tform(b, 200, 150, OVER, src_nrgba, approx_bi_linear)
}

export function benchmark_tform_ab_over_rgba(b: &testing::B) {
    bench_tform(b, 200, 150, OVER, src_rgba, approx_bi_linear)
}

export function benchmark_tform_ab_over_y_cb_cr(b: &testing::B) {
    bench_tform(b, 200, 150, OVER, src_y_cb_cr, approx_bi_linear)
}

export function benchmark_tform_ab_over_rgba64(b: &testing::B) {
    bench_tform(b, 200, 150, OVER, src_rgba64, approx_bi_linear)
}

export function benchmark_scale_cr_src_gray(b: &testing::B) {
    bench_scale(b, 200, 150, SRC, src_gray, catmull_rom)
}

export function benchmark_scale_cr_src_nrgba(b: &testing::B) {
    bench_scale(b, 200, 150, SRC, src_nrgba, catmull_rom)
}

export function benchmark_scale_cr_src_rgba(b: &testing::B) {
    bench_scale(b, 200, 150, SRC, src_rgba, catmull_rom)
}

export function benchmark_scale_cr_src_y_cb_cr(b: &testing::B) {
    bench_scale(b, 200, 150, SRC, src_y_cb_cr, catmull_rom)
}

export function benchmark_scale_cr_src_rgba64(b: &testing::B) {
    bench_scale(b, 200, 150, SRC, src_rgba64, catmull_rom)
}

export function benchmark_scale_cr_over_gray(b: &testing::B) {
    bench_scale(b, 200, 150, OVER, src_gray, catmull_rom)
}

export function benchmark_scale_cr_over_nrgba(b: &testing::B) {
    bench_scale(b, 200, 150, OVER, src_nrgba, catmull_rom)
}

export function benchmark_scale_cr_over_rgba(b: &testing::B) {
    bench_scale(b, 200, 150, OVER, src_rgba, catmull_rom)
}

export function benchmark_scale_cr_over_y_cb_cr(b: &testing::B) {
    bench_scale(b, 200, 150, OVER, src_y_cb_cr, catmull_rom)
}

export function benchmark_scale_cr_over_rgba64(b: &testing::B) {
    bench_scale(b, 200, 150, OVER, src_rgba64, catmull_rom)
}

export function benchmark_tform_cr_src_gray(b: &testing::B) {
    bench_tform(b, 200, 150, SRC, src_gray, catmull_rom)
}

export function benchmark_tform_cr_src_nrgba(b: &testing::B) {
    bench_tform(b, 200, 150, SRC, src_nrgba, catmull_rom)
}

export function benchmark_tform_cr_src_rgba(b: &testing::B) {
    bench_tform(b, 200, 150, SRC, src_rgba, catmull_rom)
}

export function benchmark_tform_cr_src_y_cb_cr(b: &testing::B) {
    bench_tform(b, 200, 150, SRC, src_y_cb_cr, catmull_rom)
}

export function benchmark_tform_cr_src_rgba64(b: &testing::B) {
    bench_tform(b, 200, 150, SRC, src_rgba64, catmull_rom)
}

export function benchmark_tform_cr_over_gray(b: &testing::B) {
    bench_tform(b, 200, 150, OVER, src_gray, catmull_rom)
}

export function benchmark_tform_cr_over_nrgba(b: &testing::B) {
    bench_tform(b, 200, 150, OVER, src_nrgba, catmull_rom)
}

export function benchmark_tform_cr_over_rgba(b: &testing::B) {
    bench_tform(b, 200, 150, OVER, src_rgba, catmull_rom)
}

export function benchmark_tform_cr_over_y_cb_cr(b: &testing::B) {
    bench_tform(b, 200, 150, OVER, src_y_cb_cr, catmull_rom)
}

export function benchmark_tform_cr_over_rgba64(b: &testing::B) {
    bench_tform(b, 200, 150, OVER, src_rgba64, catmull_rom)
}
