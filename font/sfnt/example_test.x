// Copyright 2017 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

module sfnt_test

import image
import image.draw
import log
import os
import "golang.org/x/image/font/gofont/goregular"
import "golang.org/x/image/font/sfnt"
import "golang.org/x/image/math/fixed"
import "golang.org/x/image/vector"

export function example_rasterize_glyph() {
    const PPEM = 32
    const WIDTH = 24
    const HEIGHT = 36
    const ORIGIN_X = 0
    const ORIGIN_Y = 32
    let (f, mutable err) = sfnt::parse(goregular::ttf)
    if err != nil {
        log::fatalf("Parse: %v", err)
    }
    let b: sfnt::Buffer = sfnt::Buffer {}
    let (mutable x, _tmp) = f.glyph_index(&b, 'Ġ')
    err = _tmp
    if err != nil {
        log::fatalf("GlyphIndex: %v", err)
    }
    if x == 0 {
        log::fatalf("GlyphIndex: no glyph index found for the rune 'Ġ'")
    }
    let (segments, _tmp_1) = f.load_glyph(&b, x, fixed::i(PPEM), nil)
    err = _tmp_1
    if err != nil {
        log::fatalf("LoadGlyph: %v", err)
    }
    let mutable r = vector::new_rasterizer(WIDTH, HEIGHT)
    r.draw_op = draw::SRC
    for seg in segments {
        when seg.op is {
            sfnt::SEGMENT_OP_MOVE_TO => {
                r.move_to(ORIGIN_X + ((seg.args[0].x as float32) / 64), ORIGIN_Y + ((seg.args[0].y as float32) / 64))
            }
            sfnt::SEGMENT_OP_LINE_TO => {
                r.line_to(ORIGIN_X + ((seg.args[0].x as float32) / 64), ORIGIN_Y + ((seg.args[0].y as float32) / 64))
            }
            sfnt::SEGMENT_OP_QUAD_TO => {
                r.quad_to(ORIGIN_X + ((seg.args[0].x as float32) / 64), ORIGIN_Y + ((seg.args[0].y as float32) / 64), ORIGIN_X + ((seg.args[1].x as float32) / 64), ORIGIN_Y + ((seg.args[1].y as float32) / 64))
            }
            sfnt::SEGMENT_OP_CUBE_TO => {
                r.cube_to(ORIGIN_X + ((seg.args[0].x as float32) / 64), ORIGIN_Y + ((seg.args[0].y as float32) / 64), ORIGIN_X + ((seg.args[1].x as float32) / 64), ORIGIN_Y + ((seg.args[1].y as float32) / 64), ORIGIN_X + ((seg.args[2].x as float32) / 64), ORIGIN_Y + ((seg.args[2].y as float32) / 64))
            }
        }
    }
    let dst = image::new_alpha(image::rect(0, 0, WIDTH, HEIGHT))
    r.draw(dst, dst.bounds(), image::opaque, image::Point {})
    const ASCII_ART = ".++8"
    let mutable buf = ([byte])::with_capacity(HEIGHT * (WIDTH + 1))
    {
        let mutable y = 0
        while y < HEIGHT {
            {
                let mutable x_1 = 0
                while x_1 < WIDTH {
                    let a = dst.alpha_at(x_1, y).a
                    buf = buf.appending(ASCII_ART[a >> 6])
                    x_1 += 1
                }
            }
            buf = buf.appending('\n')
            y += 1
        }
    }
    os::stdout.write(buf)
}
