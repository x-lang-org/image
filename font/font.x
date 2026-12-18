// Copyright 2015 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

// Package font defines an interface for font faces, for drawing text on an
// image.
//
// Other packages provide font face implementations. For example, a truetype
// package would provide one based on .ttf font files.

module font

import image
import image.draw
import io
import unicode.utf8
import "golang.org/x/image/math/fixed"

// Face is a font face. Its glyphs are often derived from a font file, such as
// "Comic_Sans_MS.ttf", but a face has a specific size, style, weight and
// hinting. For example, the 12pt and 18pt versions of Comic Sans are two
// different faces, even if derived from the same font file.
//
// A Face is not safe for concurrent use by multiple goroutines, as its methods
// may re-use implementation-specific caches and mask image buffers.
//
// To create a Face, look to other packages that implement specific font file
// formats.
export interface Face extends io::Closer {
    function glyph(dot: fixed::Point26_6, r: character) -> (image::Rectangle, image::Image, image::Point, fixed::Int26_6, boolean)
    function glyph_bounds(r: character) -> (fixed::Rectangle26_6, fixed::Int26_6, boolean)
    function glyph_advance(r: character) -> (fixed::Int26_6, boolean)
    function kern(r0: character, r1: character) -> fixed::Int26_6
    function metrics() -> Metrics
}

// Metrics holds the metrics for a Face. A visual depiction is at
// https://developer.apple.com/library/mac/documentation/TextFonts/Conceptual/CocoaTextArchitecture/Art/glyph_metrics_2x.png
export struct Metrics {
    export height: fixed::Int26_6 `json:"Height" xml:"Height,xdefault"`,
    export ascent: fixed::Int26_6 `json:"Ascent" xml:"Ascent,xdefault"`,
    export descent: fixed::Int26_6 `json:"Descent" xml:"Descent,xdefault"`,
    export x_height: fixed::Int26_6 `json:"XHeight" xml:"XHeight,xdefault"`,
    export cap_height: fixed::Int26_6 `json:"CapHeight" xml:"CapHeight,xdefault"`,
    export caret_slope: image::Point `json:"CaretSlope" xml:"CaretSlope,xdefault"`,
}

// Drawer draws text on a destination image.
//
// A Drawer is not safe for concurrent use by multiple goroutines, since its
// Face is not.
export struct Drawer {
    export dst: draw::Image `json:"Dst" xml:"Dst,xdefault"`,
    export src: image::Image `json:"Src" xml:"Src,xdefault"`,
    export face: Face `json:"Face" xml:"Face,xdefault"`,
    export dot: fixed::Point26_6 `json:"Dot" xml:"Dot,xdefault"`,
}

// DrawBytes draws s at the dot and advances the dot's location.
//
// It is equivalent to DrawString(string(s)) but may be more efficient.
export function (mutable d: &Drawer).draw_bytes(mutable s: [byte]) {
    let mutable prev_c = ((-1) as character)
    while s.length() > 0 {
        let (c, size) = utf8::decode_rune(s)
        s = s[size..]
        if prev_c >= 0 {
            d.dot.x += d.face.kern(prev_c, c)
        }
        let (dr, mask, maskp, advance, _) = d.face.glyph(d.dot, c)
        if not dr.empty() {
            draw::draw_mask(d.dst, dr, d.src, image::Point {}, mask, maskp, draw::OVER)
        }
        d.dot.x += advance
        prev_c = c
    }
}

// DrawString draws s at the dot and advances the dot's location.
export function (mutable d: &Drawer).draw_string(s: string) {
    let mutable prev_c = ((-1) as character)
    for c in s {
        if prev_c >= 0 {
            d.dot.x += d.face.kern(prev_c, c)
        }
        let (dr, mask, maskp, advance, _) = d.face.glyph(d.dot, c)
        if not dr.empty() {
            draw::draw_mask(d.dst, dr, d.src, image::Point {}, mask, maskp, draw::OVER)
        }
        d.dot.x += advance
        prev_c = c
    }
}

// BoundBytes returns the bounding box of s, drawn at the drawer dot, as well as
// the advance.
//
// It is equivalent to BoundBytes(string(s)) but may be more efficient.
export function (d: &Drawer).bound_bytes(s: [byte]) -> (fixed::Rectangle26_6, fixed::Int26_6) {
    let mutable bounds: fixed::Rectangle26_6 = fixed::Rectangle26_6 {}
    _ = bounds
    let mutable advance: fixed::Int26_6 = 0
    _ = advance
    (bounds, advance) = bound_bytes(d.face, s)
    bounds.min = bounds.min.add(d.dot)
    bounds.max = bounds.max.add(d.dot)
    return (bounds, advance)
}

// BoundString returns the bounding box of s, drawn at the drawer dot, as well
// as the advance.
export function (d: &Drawer).bound_string(s: string) -> (fixed::Rectangle26_6, fixed::Int26_6) {
    let mutable bounds: fixed::Rectangle26_6 = fixed::Rectangle26_6 {}
    _ = bounds
    let mutable advance: fixed::Int26_6 = 0
    _ = advance
    (bounds, advance) = bound_string(d.face, s)
    bounds.min = bounds.min.add(d.dot)
    bounds.max = bounds.max.add(d.dot)
    return (bounds, advance)
}

// MeasureBytes returns how far dot would advance by drawing s.
//
// It is equivalent to MeasureString(string(s)) but may be more efficient.
export function (d: &Drawer).measure_bytes(s: [byte]) -> fixed::Int26_6 {
    return measure_bytes(d.face, s)
}

// MeasureString returns how far dot would advance by drawing s.
export function (d: &Drawer).measure_string(s: string) -> fixed::Int26_6 {
    return measure_string(d.face, s)
}

// BoundBytes returns the bounding box of s with f, drawn at a dot equal to the
// origin, as well as the advance.
//
// It is equivalent to BoundString(string(s)) but may be more efficient.
export function bound_bytes(f: Face, mutable s: [byte]) -> (fixed::Rectangle26_6, fixed::Int26_6) {
    let mutable bounds: fixed::Rectangle26_6 = fixed::Rectangle26_6 {}
    _ = bounds
    let mutable advance: fixed::Int26_6 = 0
    _ = advance
    let mutable prev_c = ((-1) as character)
    while s.length() > 0 {
        let (c, size) = utf8::decode_rune(s)
        s = s[size..]
        if prev_c >= 0 {
            advance += f.kern(prev_c, c)
        }
        let (mutable b, a, _) = f.glyph_bounds(c)
        if not b.empty() {
            b.min.x += advance
            b.max.x += advance
            bounds = bounds.union(b)
        }
        advance += a
        prev_c = c
    }
    return (bounds, advance)
}

// BoundString returns the bounding box of s with f, drawn at a dot equal to the
// origin, as well as the advance.
export function bound_string(f: Face, s: string) -> (fixed::Rectangle26_6, fixed::Int26_6) {
    let mutable bounds: fixed::Rectangle26_6 = fixed::Rectangle26_6 {}
    _ = bounds
    let mutable advance: fixed::Int26_6 = 0
    _ = advance
    let mutable prev_c = ((-1) as character)
    for c in s {
        if prev_c >= 0 {
            advance += f.kern(prev_c, c)
        }
        let (mutable b, a, _) = f.glyph_bounds(c)
        if not b.empty() {
            b.min.x += advance
            b.max.x += advance
            bounds = bounds.union(b)
        }
        advance += a
        prev_c = c
    }
    return (bounds, advance)
}

// MeasureBytes returns how far dot would advance by drawing s with f.
//
// It is equivalent to MeasureString(string(s)) but may be more efficient.
export function measure_bytes(f: Face, mutable s: [byte]) -> fixed::Int26_6 {
    let mutable advance: fixed::Int26_6 = 0
    _ = advance
    let mutable prev_c = ((-1) as character)
    while s.length() > 0 {
        let (c, size) = utf8::decode_rune(s)
        s = s[size..]
        if prev_c >= 0 {
            advance += f.kern(prev_c, c)
        }
        let (a, _) = f.glyph_advance(c)
        advance += a
        prev_c = c
    }
    return advance
}

// MeasureString returns how far dot would advance by drawing s with f.
export function measure_string(f: Face, s: string) -> fixed::Int26_6 {
    let mutable advance: fixed::Int26_6 = 0
    _ = advance
    let mutable prev_c = ((-1) as character)
    for c in s {
        if prev_c >= 0 {
            advance += f.kern(prev_c, c)
        }
        let (a, _) = f.glyph_advance(c)
        advance += a
        prev_c = c
    }
    return advance
}

// Hinting selects how to quantize a vector font's glyph nodes.
//
// Not all fonts support hinting.
export type Hinting = integer

export const HINTING_NONE: Hinting = 0
export const HINTING_VERTICAL: Hinting = 1
export const HINTING_FULL: Hinting = 2

// Stretch selects a normal, condensed, or expanded face.
//
// Not all fonts support stretches.
export type Stretch = integer

export const STRETCH_ULTRA_CONDENSED: Stretch = -4
export const STRETCH_EXTRA_CONDENSED: Stretch = -3
export const STRETCH_CONDENSED: Stretch = -2
export const STRETCH_SEMI_CONDENSED: Stretch = -1
export const STRETCH_NORMAL: Stretch = +0
export const STRETCH_SEMI_EXPANDED: Stretch = +1
export const STRETCH_EXPANDED: Stretch = +2
export const STRETCH_EXTRA_EXPANDED: Stretch = +3
export const STRETCH_ULTRA_EXPANDED: Stretch = +4

// Style selects a normal, italic, or oblique face.
//
// Not all fonts support styles.
export type Style = integer

export const STYLE_NORMAL: Style = 0
export const STYLE_ITALIC: Style = 1
export const STYLE_OBLIQUE: Style = 2

// Weight selects a normal, light or bold face.
//
// Not all fonts support weights.
//
// The named Weight constants (e.g. WeightBold) correspond to CSS' common
// weight names (e.g. "Bold"), but the numerical values differ, so that in Go,
// the zero value means to use a normal weight. For the CSS names and values,
// see https://developer.mozilla.org/en/docs/Web/CSS/font-weight
export type Weight = integer

export const WEIGHT_THIN: Weight = -3
export const WEIGHT_EXTRA_LIGHT: Weight = -2
export const WEIGHT_LIGHT: Weight = -1
export const WEIGHT_NORMAL: Weight = +0
export const WEIGHT_MEDIUM: Weight = +1
export const WEIGHT_SEMI_BOLD: Weight = +2
export const WEIGHT_BOLD: Weight = +3
export const WEIGHT_EXTRA_BOLD: Weight = +4
export const WEIGHT_BLACK: Weight = +5
