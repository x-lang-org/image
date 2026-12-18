// Copyright 2021 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

module vector_test

import image
import image.draw
import os
import "golang.org/x/image/vector"

export function example_draw() {
    const WIDTH = 30
    const HEIGHT = 20
    let mutable r = vector::new_rasterizer(WIDTH, HEIGHT)
    r.draw_op = draw::SRC
    r.move_to(1, 2)
    r.line_to(20, 2)
    r.quad_to(40.5, 15, 10, 20)
    r.close_path()
    let dst = image::new_alpha(image::rect(0, 0, WIDTH, HEIGHT))
    r.draw(dst, dst.bounds(), image::opaque, image::Point {})
    const ASCII_ART = ".++8"
    let mutable buf = ([byte])::with_capacity(HEIGHT * (WIDTH + 1))
    {
        let mutable y = 0
        while y < HEIGHT {
            {
                let mutable x = 0
                while x < WIDTH {
                    let a = dst.alpha_at(x, y).a
                    buf = buf.appending(ASCII_ART[a >> 6])
                    x += 1
                }
            }
            buf = buf.appending('\n')
            y += 1
        }
    }
    os::stdout.write(buf)
}
