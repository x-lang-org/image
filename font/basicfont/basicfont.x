// Copyright 2015 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

//x:generate go run gen.go

// Package basicfont provides fixed-size font faces.

module basicfont

import image
import "golang.org/x/image/font"
import "golang.org/x/image/math/fixed"

// Range maps a contiguous range of runes to vertically adjacent sub-images of
// a Face's Mask image. The rune range is inclusive on the low end and
// exclusive on the high end.
//
// If Low <= r && r < High, then the rune r is mapped to the sub-image of
// Face.Mask whose bounds are image.Rect(0, y*h, Face.Width, (y+1)*h),
// where y = (int(r-Low) + Offset) and h = (Face.Ascent + Face.Descent).
export struct Range {
    export low: character `json:"Low" xml:"Low,xdefault"`,
    export high: character `json:"High" xml:"High,xdefault"`,
    export offset: integer `json:"Offset" xml:"Offset,xdefault"`,
}

// Face7x13 is a Face derived from the public domain X11 misc-fixed font files.
//
// At the moment, it holds the printable characters in ASCII starting with
// space, and the Unicode replacement character U+FFFD.
//
// Its data is entirely self-contained and does not require loading from
// separate files.
export let face7x13 = &Face { advance: 7, width: 6, height: 13, ascent: 11, descent: 2, mask: mask7x13, ranges: ([Range]) { Range { low: '\u0020', high: '\u007f', offset: 0 }, Range { low: '\ufffd', high: '\ufffe', offset: 95 } } }

// Face is a basic font face whose glyphs all have the same metrics.
//
// It is safe to use concurrently.
export struct Face {
    export advance: integer `json:"Advance" xml:"Advance,xdefault"`,
    export width: integer `json:"Width" xml:"Width,xdefault"`,
    export height: integer `json:"Height" xml:"Height,xdefault"`,
    export ascent: integer `json:"Ascent" xml:"Ascent,xdefault"`,
    export descent: integer `json:"Descent" xml:"Descent,xdefault"`,
    export left: integer `json:"Left" xml:"Left,xdefault"`,
    export mask: image::Image `json:"Mask" xml:"Mask,xdefault"`,
    export ranges: [Range] `json:"Ranges" xml:"Ranges,xdefault"`,
}

export function (f: &Face).close() -> Error {
    return nil
}

export function (f: &Face).kern(r0: character, r1: character) -> fixed::Int26_6 {
    return 0
}

export function (f: &Face).metrics() -> font::Metrics {
    return font::Metrics { height: fixed::i(f.height), ascent: fixed::i(f.ascent), descent: fixed::i(f.descent), x_height: fixed::i(f.ascent), cap_height: fixed::i(f.ascent), caret_slope: image::Point { x: 0, y: 1 } }
}

export function (f: &Face).glyph(dot: fixed::Point26_6, r: character) -> (image::Rectangle, image::Image, image::Point, fixed::Int26_6, boolean) {
    let mutable dr: image::Rectangle = image::Rectangle {}
    _ = dr
    let mutable maskp: image::Point = image::Point {}
    _ = maskp
    {
        let (found, rng) = f.find(r)
        if rng != nil {
            maskp.y = (((found - rng.low) as integer) + rng.offset) * (f.ascent + f.descent)
            let x = (((dot.x + 32) as integer) >> 6) + f.left
            let y = ((dot.y + 32) as integer) >> 6
            dr = image::Rectangle { min: image::Point { x: x, y: y - f.ascent }, max: image::Point { x: x + f.width, y: y + f.descent } }
            return (dr, f.mask, maskp, fixed::i(f.advance), r == found)
        }
    }
    return (image::Rectangle {}, nil, image::Point {}, 0, false)
}

export function (f: &Face).glyph_bounds(r: character) -> (fixed::Rectangle26_6, fixed::Int26_6, boolean) {
    {
        let (found, rng) = f.find(r)
        if rng != nil {
            return (fixed::r(0, -f.ascent, f.width, +f.descent), fixed::i(f.advance), r == found)
        }
    }
    return (fixed::Rectangle26_6 {}, 0, false)
}

export function (f: &Face).glyph_advance(r: character) -> (fixed::Int26_6, boolean) {
    {
        let (found, rng) = f.find(r)
        if rng != nil {
            return (fixed::i(f.advance), r == found)
        }
    }
    return (0, false)
}

function (f: &Face).find(mutable r: character) -> (character, &Range) {
    loop {
        for (i, rng) in f.ranges {
            if (rng.low <= r) and (r < rng.high) {
                return (r, &f.ranges[i])
            }
        }
        if r == '\ufffd' {
            return (0, nil)
        }
        r = '\ufffd'
    }
}
