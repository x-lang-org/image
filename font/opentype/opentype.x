// Copyright 2017 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

// Package opentype implements a glyph rasterizer for TTF (TrueType Fonts) and
// OTF (OpenType Fonts).
//
// This package provides a high-level API, centered on the NewFace function,
// implementing the golang.org/x/image/font.Face interface.
//
// The sibling golang.org/x/image/font/sfnt package provides a low-level API.
//
// # Security Considerations
//
// This package is not hardened against malicious inputs.
// Crashes, excessive CPU or memory consumption, or similar misbehavior
// caused by malicious or corrupt inputs will be handled as ordinary bugs,
// not vulnerabilities.

module opentype

import image
import image.draw
import io
import "golang.org/x/image/font"
import "golang.org/x/image/font/sfnt"
import "golang.org/x/image/math/fixed"
import "golang.org/x/image/vector"

// ParseCollection parses an OpenType font collection, such as TTC or OTC data,
// from a []byte data source.
//
// If passed data for a single font, a TTF or OTF instead of a TTC or OTC, it
// will return a collection containing 1 font.
export function parse_collection(src: [byte]) -> (&Collection, Error) {
    return sfnt::parse_collection(src)
}

// ParseCollectionReaderAt parses an OpenType collection, such as TTC or OTC
// data, from an io.ReaderAt data source.
//
// If passed data for a single font, a TTF or OTF instead of a TTC or OTC, it
// will return a collection containing 1 font.
export function parse_collection_reader_at(src: io::ReaderAt) -> (&Collection, Error) {
    return sfnt::parse_collection_reader_at(src)
}

// Collection is a collection of one or more fonts.
//
// All of the Collection methods are safe to call concurrently.
export alias Collection = sfnt::Collection

// Parse parses an OpenType font, such as TTF or OTF data, from a []byte data
// source.
export function parse(src: [byte]) -> (&Font, Error) {
    return sfnt::parse(src)
}

// ParseReaderAt parses an OpenType font, such as TTF or OTF data, from an
// io.ReaderAt data source.
export function parse_reader_at(src: io::ReaderAt) -> (&Font, Error) {
    return sfnt::parse_reader_at(src)
}

// Font is an OpenType font, also known as an SFNT font.
//
// All of the Font methods are safe to call concurrently, as long as each call
// has a different *sfnt.Buffer (or nil).
//
// The Font methods that don't take a *sfnt.Buffer argument are always safe to
// call concurrently.
export alias Font = sfnt::Font

// FaceOptions describes the possible options given to NewFace when
// creating a new font.Face from a Font.
export struct FaceOptions {
    export size: float `json:"Size" xml:"Size,xdefault"`,
    export dpi: float `json:"DPI" xml:"DPI,xdefault"`,
    export hinting: font::Hinting `json:"Hinting" xml:"Hinting,xdefault"`,
}

function default_face_options() -> &FaceOptions {
    return &FaceOptions { size: 12, dpi: 72, hinting: font::HINTING_NONE }
}

// Face implements the font.Face interface for Font values.
//
// A Face is not safe to use concurrently.
export struct Face {
    f: &Font,
    hinting: font::Hinting,
    scale: fixed::Int26_6,
    metrics_field: font::Metrics,
    metrics_set: boolean,
    buf: sfnt::Buffer,
    rast: vector::Rasterizer,
    mask: image::Alpha,
}

// NewFace returns a new font.Face for the given Font.
//
// If opts is nil, sensible defaults will be used.
export function new_face(f: &Font, mutable opts: &FaceOptions) -> (font::Face, Error) {
    if opts == nil {
        opts = default_face_options()
    }
    let face = &Face { f: f, hinting: opts.hinting, scale: ((0.5 + ((opts.size * opts.dpi * 64) / 72)) as fixed::Int26_6) }
    return (face, nil)
}

// Close satisfies the font.Face interface.
export function (f: &Face).close() -> Error {
    return nil
}

// Metrics satisfies the font.Face interface.
export function (mutable f: &Face).metrics() -> font::Metrics {
    if not f.metrics_set {
        let mutable err: Error = nil
        (f.metrics_field, err) = f.f.metrics(&f.buf, f.scale, f.hinting)
        if err != nil {
            f.metrics_field = font::Metrics {}
        }
        f.metrics_set = true
    }
    return f.metrics_field
}

// Kern satisfies the font.Face interface.
export function (f: &Face).kern(r0: character, r1: character) -> fixed::Int26_6 {
    let (x0, _) = f.f.glyph_index(&f.buf, r0)
    let (x1, _) = f.f.glyph_index(&f.buf, r1)
    let (k, err) = f.f.kern(&f.buf, x0, x1, (f.f.units_per_em() as fixed::Int26_6), f.hinting)
    if err != nil {
        return 0
    }
    return k
}

// Glyph satisfies the font.Face interface.
export function (mutable f: &Face).glyph(dot: fixed::Point26_6, r: character) -> (image::Rectangle, image::Image, image::Point, fixed::Int26_6, boolean) {
    let mutable dr: image::Rectangle = image::Rectangle {}
    _ = dr
    let mutable advance: fixed::Int26_6 = 0
    _ = advance
    let (x, mutable err) = f.f.glyph_index(&f.buf, r)
    if err != nil {
        return (image::Rectangle {}, nil, image::Point {}, 0, false)
    }
    (advance, err) = f.f.glyph_advance(&f.buf, x, f.scale, f.hinting)
    if err != nil {
        return (image::Rectangle {}, nil, image::Point {}, 0, false)
    }
    let (segments, _tmp) = f.f.load_glyph(&f.buf, x, f.scale, nil)
    err = _tmp
    if err != nil {
        return (image::Rectangle {}, nil, image::Point {}, 0, false)
    }
    let d_bounds = segments.bounds().add(dot)
    dr.min.x = d_bounds.min.x.floor()
    dr.min.y = d_bounds.min.y.floor()
    dr.max.x = d_bounds.max.x.ceil()
    dr.max.y = d_bounds.max.y.ceil()
    let width = dr.dx()
    let height = dr.dy()
    if (width < 0) or (height < 0) {
        return (image::Rectangle {}, nil, image::Point {}, 0, false)
    }
    let bias_x = dot.x - ((dr.min.x << 6) as fixed::Int26_6)
    let bias_y = dot.y - ((dr.min.y << 6) as fixed::Int26_6)
    let n_pixels = width * height
    if f.mask.pix.capacity() < n_pixels {
        f.mask.pix = ([uint8])::with_length(2 * n_pixels)
    }
    f.mask.pix = f.mask.pix[..<n_pixels]
    f.mask.stride = width
    f.mask.rect.min.x = 0
    f.mask.rect.min.y = 0
    f.mask.rect.max.x = width
    f.mask.rect.max.y = height
    f.rast.reset(width, height)
    f.rast.draw_op = draw::SRC
    for seg in segments {
        when seg.op is {
            sfnt::SEGMENT_OP_MOVE_TO => {
                f.rast.move_to(((seg.args[0].x + bias_x) as float32) / 64, ((seg.args[0].y + bias_y) as float32) / 64)
            }
            sfnt::SEGMENT_OP_LINE_TO => {
                f.rast.line_to(((seg.args[0].x + bias_x) as float32) / 64, ((seg.args[0].y + bias_y) as float32) / 64)
            }
            sfnt::SEGMENT_OP_QUAD_TO => {
                f.rast.quad_to(((seg.args[0].x + bias_x) as float32) / 64, ((seg.args[0].y + bias_y) as float32) / 64, ((seg.args[1].x + bias_x) as float32) / 64, ((seg.args[1].y + bias_y) as float32) / 64)
            }
            sfnt::SEGMENT_OP_CUBE_TO => {
                f.rast.cube_to(((seg.args[0].x + bias_x) as float32) / 64, ((seg.args[0].y + bias_y) as float32) / 64, ((seg.args[1].x + bias_x) as float32) / 64, ((seg.args[1].y + bias_y) as float32) / 64, ((seg.args[2].x + bias_x) as float32) / 64, ((seg.args[2].y + bias_y) as float32) / 64)
            }
        }
    }
    f.rast.draw(&f.mask, f.mask.bounds(), image::opaque, image::Point {})
    return (dr, &f.mask, f.mask.rect.min, advance, x != 0)
}

// GlyphBounds satisfies the font.Face interface.
export function (f: &Face).glyph_bounds(r: character) -> (fixed::Rectangle26_6, fixed::Int26_6, boolean) {
    let mutable bounds: fixed::Rectangle26_6 = fixed::Rectangle26_6 {}
    _ = bounds
    let mutable advance: fixed::Int26_6 = 0
    _ = advance
    let (x, _) = f.f.glyph_index(&f.buf, r)
    let (_tmp, _tmp_1, err) = f.f.glyph_bounds(&f.buf, x, f.scale, f.hinting)
    bounds = _tmp
    advance = _tmp_1
    return (bounds, advance, (err == nil) and (x != 0))
}

// GlyphAdvance satisfies the font.Face interface.
export function (f: &Face).glyph_advance(r: character) -> (fixed::Int26_6, boolean) {
    let mutable advance: fixed::Int26_6 = 0
    _ = advance
    let (x, _) = f.f.glyph_index(&f.buf, r)
    let (_tmp, err) = f.f.glyph_advance(&f.buf, x, f.scale, f.hinting)
    advance = _tmp
    return (advance, (err == nil) and (x != 0))
}
