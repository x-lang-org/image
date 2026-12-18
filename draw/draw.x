// Copyright 2015 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

// Package draw provides image composition functions.
//
// See "The Go image/draw package" for an introduction to this package:
// http://golang.org/doc/articles/image_draw.html
//
// This package is a superset of and a drop-in replacement for the image/draw
// package in the standard library.

module draw

import image
import image.draw as draw_pkg

// Draw calls DrawMask with a nil mask.
export function draw(dst: Image, r: image::Rectangle, src: image::Image, sp: image::Point, op: Op) {
    draw_pkg::draw(dst, r, src, sp, (op as draw_pkg::Op))
}

// DrawMask aligns r.Min in dst with sp in src and mp in mask and then
// replaces the rectangle r in dst with the result of a Porter-Duff
// composition. A nil mask is treated as opaque.
export function draw_mask(dst: Image, r: image::Rectangle, src: image::Image, sp: image::Point, mask: image::Image, mp: image::Point, op: Op) {
    draw_pkg::draw_mask(dst, r, src, sp, mask, mp, (op as draw_pkg::Op))
}

// Drawer contains the Draw method.
export alias Drawer = draw_pkg::Drawer

// FloydSteinberg is a Drawer that is the Src Op with Floyd-Steinberg error
// diffusion.
export let floyd_steinberg: Drawer = FloydSteinberg {}

struct FloydSteinberg {
}

export function (self_recv: FloydSteinberg).draw(dst: Image, r: image::Rectangle, src: image::Image, sp: image::Point) {
    draw_pkg::floyd_steinberg.draw(dst, r, src, sp)
}

// Image is an image.Image with a Set method to change a single pixel.
export alias Image = draw_pkg::Image

// RGBA64Image extends both the Image and image.RGBA64Image interfaces with a
// SetRGBA64 method to change a single pixel. SetRGBA64 is equivalent to
// calling Set, but it can avoid allocations from converting concrete color
// types to the color.Color interface type.
export alias RGBA64Image = draw_pkg::RGBA64Image

// Op is a Porter-Duff compositing operator.
export alias Op = draw_pkg::Op

// Over specifies ``(src in mask) over dst''.
export const OVER: Op = draw_pkg::OVER
// Src specifies ``src in mask''.
export const SRC: Op = draw_pkg::SRC

// Quantizer produces a palette for an image.
export alias Quantizer = draw_pkg::Quantizer
