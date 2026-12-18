// Copyright 2016 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

module font

import image
import strings
import testing
import "golang.org/x/image/math/fixed"

const TOY_ADVANCE = ((10 << 6) as fixed::Int26_6)

struct ToyFace {
}

export function (self_recv: ToyFace).close() -> Error {
    return nil
}

export function (self_recv: ToyFace).glyph(dot: fixed::Point26_6, r: character) -> (image::Rectangle, image::Image, image::Point, fixed::Int26_6, boolean) {
    panic("unimplemented")
}

export function (self_recv: ToyFace).glyph_bounds(r: character) -> (fixed::Rectangle26_6, fixed::Int26_6, boolean) {
    return (fixed::Rectangle26_6 { min: fixed::p(2, 0), max: fixed::p(6, 1) }, TOY_ADVANCE, true)
}

export function (self_recv: ToyFace).glyph_advance(r: character) -> (fixed::Int26_6, boolean) {
    return (TOY_ADVANCE, true)
}

export function (self_recv: ToyFace).kern(r0: character, r1: character) -> fixed::Int26_6 {
    return 0
}

export function (self_recv: ToyFace).metrics() -> Metrics {
    return Metrics {}
}

export function test_bound(t: &testing::T) {
    let want_bounds = ([fixed::Rectangle26_6]) { fixed::Rectangle26_6 { min: fixed::p(0, 0), max: fixed::p(0, 0) }, fixed::Rectangle26_6 { min: fixed::p(2, 0), max: fixed::p(6, 1) }, fixed::Rectangle26_6 { min: fixed::p(2, 0), max: fixed::p(16, 1) }, fixed::Rectangle26_6 { min: fixed::p(2, 0), max: fixed::p(26, 1) } }
    for (i, want_bound) in want_bounds {
        let s = strings::repeat("x", i)
        let (got_bound, got_advance) = bound_string(ToyFace {}, s)
        if got_bound != want_bound {
            t.errorf("i=%d: bound: got %v, want %v", i, got_bound, want_bound)
        }
        let want_advance = TOY_ADVANCE * (i as fixed::Int26_6)
        if got_advance != want_advance {
            t.errorf("i=%d: advance: got %v, want %v", i, got_advance, want_advance)
        }
    }
}
