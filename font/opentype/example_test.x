// Copyright 2020 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

module opentype_test

import fmt
import image
import image.color
import log
import os
import "golang.org/x/image/font"
import "golang.org/x/image/font/gofont/goitalic"
import "golang.org/x/image/font/opentype"
import "golang.org/x/image/math/fixed"

export function example_new_face() {
    const WIDTH = 72
    const HEIGHT = 36
    const STARTING_DOT_X = 6
    const STARTING_DOT_Y = 28
    let (f, mutable err) = opentype::parse(goitalic::ttf)
    if err != nil {
        log::fatalf("Parse: %v", err)
    }
    let (face, _tmp) = opentype::new_face(f, &opentype::FaceOptions { size: 32, dpi: 72, hinting: font::HINTING_NONE })
    err = _tmp
    if err != nil {
        log::fatalf("NewFace: %v", err)
    }
    let dst = image::new_gray(image::rect(0, 0, WIDTH, HEIGHT))
    let mutable d = font::Drawer { dst: dst, src: image::white, face: face, dot: fixed::p(STARTING_DOT_X, STARTING_DOT_Y) }
    fmt::printf("The dot is at %v\n", d.dot)
    d.draw_string("jel")
    fmt::printf("The dot is at %v\n", d.dot)
    d.src = image::new_uniform(color::Gray { y: 0x7F })
    d.draw_string("ly")
    fmt::printf("The dot is at %v\n", d.dot)
    const ASCII_ART = ".++8"
    let mutable buf = ([byte])::with_capacity(HEIGHT * (WIDTH + 1))
    {
        let mutable y = 0
        while y < HEIGHT {
            {
                let mutable x = 0
                while x < WIDTH {
                    let mutable c = ASCII_ART[dst.gray_at(x, y).y >> 6]
                    if c != '.' {
                    } else if x == (STARTING_DOT_X - 1) {
                        c = ']'
                    } else if y == (STARTING_DOT_Y - 1) {
                        c = '_'
                    }
                    buf = buf.appending(c)
                    x += 1
                }
            }
            buf = buf.appending('\n')
            y += 1
        }
    }
    os::stdout.write(buf)
}
