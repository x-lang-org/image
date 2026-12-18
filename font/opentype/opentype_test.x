// Copyright 2017 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

module opentype

import image
import testing
import "golang.org/x/image/font"
import "golang.org/x/image/font/gofont/goregular"
import "golang.org/x/image/font/sfnt"
import "golang.org/x/image/math/fixed"

let mutable regular: font::Face

function init() {
    let (font_1, mutable err) = sfnt::parse(goregular::ttf)
    if err != nil {
        panic(err)
    }
    (regular, err) = new_face(font_1, default_face_options())
    if err != nil {
        panic(err)
    }
}

let rune_tests = ([struct { r: character, advance: fixed::Int26_6, dr: image::Rectangle }]) { struct { r: character, advance: fixed::Int26_6, dr: image::Rectangle } { r: ' ', advance: 213, dr: image::rect(0, 0, 0, 0) }, struct { r: character, advance: fixed::Int26_6, dr: image::Rectangle } { r: 'A', advance: 512, dr: image::rect(0, -9, 8, 0) }, struct { r: character, advance: fixed::Int26_6, dr: image::Rectangle } { r: 'Á', advance: 512, dr: image::rect(0, -12, 8, 0) }, struct { r: character, advance: fixed::Int26_6, dr: image::Rectangle } { r: 'Æ', advance: 768, dr: image::rect(0, -9, 12, 0) }, struct { r: character, advance: fixed::Int26_6, dr: image::Rectangle } { r: 'i', advance: 189, dr: image::rect(0, -9, 3, 0) }, struct { r: character, advance: fixed::Int26_6, dr: image::Rectangle } { r: 'x', advance: 384, dr: image::rect(0, -7, 6, 0) } }

export function test_face_glyph_advance(t: &testing::T) {
    for test in rune_tests {
        let (got, ok) = regular.glyph_advance(test.r)
        if not ok {
            t.errorf("could not get glyph advance width for %q", test.r)
            continue
        }
        if got != test.advance {
            t.errorf("%q: glyph advance width=%d. want=%d", test.r, got, test.advance)
            continue
        }
    }
}

export function test_face_glyph_bounds(t: &testing::T) {
    for test in rune_tests {
        let (bounds, advance, ok) = regular.glyph_bounds(test.r)
        if not ok {
            t.errorf("could not get glyph bounds for %q", test.r)
            continue
        }
        let test_fixed_bounds = fixed::r(test.dr.min.x, test.dr.min.y, test.dr.max.x, test.dr.max.y)
        if not bounds.in(test_fixed_bounds) {
            t.errorf("%q: glyph bounds %v must be inside %v", test.r, bounds, test_fixed_bounds)
            continue
        }
        if advance != test.advance {
            t.errorf("%q: glyph advance width=%d. want=%d", test.r, advance, test.advance)
            continue
        }
    }
}

export function test_face_glyph(t: &testing::T) {
    let dot = image::pt(200, 500)
    let fixed_dot = fixed::p(dot.x, dot.y)
    for test in rune_tests {
        let (dr, mask, maskp, advance, ok) = regular.glyph(fixed_dot, test.r)
        if not ok {
            t.errorf("could not get glyph for %q", test.r)
            continue
        }
        {
            let (got, want) = (dr, test.dr.add(dot))
            if got != want {
                t.errorf("%q: glyph draw rectangle=%d. want=%d", test.r, got, want)
                continue
            }
        }
        {
            let (got_1, want_1) = (mask.bounds(), image::rect(0, 0, dr.dx(), dr.dy()))
            if got_1 != want_1 {
                t.errorf("%q: glyph mask rectangle=%d. want=%d", test.r, got_1, want_1)
                continue
            }
        }
        if maskp != (image::Point {}) {
            t.errorf("%q: glyph maskp=%d. want=%d", test.r, maskp, image::Point {})
            continue
        }
        if advance != test.advance {
            t.errorf("%q: glyph advance width=%d. want=%d", test.r, advance, test.advance)
            continue
        }
    }
}

export function benchmark_face_glyph(b: &testing::B) {
    let fixed_dot = fixed::p(200, 500)
    let r = 'A'
    b.report_allocs()
    b.reset_timer()
    {
        let mutable i = 0
        while i < b.n {
            let (_, _, _, _, ok) = regular.glyph(fixed_dot, r)
            if not ok {
                b.fatalf("could not get glyph for %q", r)
            }
            i += 1
        }
    }
}

export function test_face_kern(t: &testing::T) {
    for test in ([struct { r1: character, r2: character, want: fixed::Int26_6 }]) { struct { r1: character, r2: character, want: fixed::Int26_6 } { r1: 'A', r2: 'A', want: 0 }, struct { r1: character, r2: character, want: fixed::Int26_6 } { r1: 'A', r2: 'V', want: 0 }, struct { r1: character, r2: character, want: fixed::Int26_6 } { r1: 'V', r2: 'A', want: 0 }, struct { r1: character, r2: character, want: fixed::Int26_6 } { r1: 'A', r2: 'v', want: 0 }, struct { r1: character, r2: character, want: fixed::Int26_6 } { r1: 'W', r2: 'a', want: 0 }, struct { r1: character, r2: character, want: fixed::Int26_6 } { r1: 'W', r2: 'i', want: 0 }, struct { r1: character, r2: character, want: fixed::Int26_6 } { r1: 'Y', r2: 'i', want: 0 }, struct { r1: character, r2: character, want: fixed::Int26_6 } { r1: 'f', r2: '(', want: 0 }, struct { r1: character, r2: character, want: fixed::Int26_6 } { r1: 'f', r2: 'f', want: 0 }, struct { r1: character, r2: character, want: fixed::Int26_6 } { r1: 'f', r2: 'i', want: 0 }, struct { r1: character, r2: character, want: fixed::Int26_6 } { r1: 'T', r2: 'a', want: 0 }, struct { r1: character, r2: character, want: fixed::Int26_6 } { r1: 'T', r2: 'e', want: 0 } } {
        let got = regular.kern(test.r1, test.r2)
        if got != test.want {
            t.errorf("(%q, %q): glyph kerning=%d. want=%d", test.r1, test.r2, got, test.want)
            continue
        }
    }
}

export function test_face_metrics(t: &testing::T) {
    let want = font::Metrics { height: 888, ascent: 726, descent: 162, x_height: 407, cap_height: 555, caret_slope: image::Point { x: 0, y: 1 } }
    let got = regular.metrics()
    if got != want {
        t.fatalf("metrics failed. got=%#v. want=%#v", got, want)
    }
}
