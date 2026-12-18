// Copyright 2015 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

module draw_test

import fmt
import image
import image.color
import image.png
import log
import math
import os
import "golang.org/x/image/draw"
import "golang.org/x/image/math/f64"

export function example_draw() {
    let (f_src, mutable err) = os::open("../testdata/blue-purple-pink.png")
    if err != nil {
        log::fatal(err)
    }
    defer f_src.close()
    let (src, _tmp) = png::decode(f_src)
    err = _tmp
    if err != nil {
        log::fatal(err)
    }
    let dst = image::new_rgba(image::rect(0, 0, 400, 300))
    let green = image::new_uniform(color::RGBA { r: 0x00, g: 0x1f, b: 0x00, a: 0xff })
    draw::copy(dst, image::Point {}, green, dst.bounds(), draw::SRC, nil)
    let qs = ([draw::Interpolator]) { draw::nearest_neighbor, draw::approx_bi_linear, draw::catmull_rom }
    const COS60 = 0.5
    const SIN60 = 0.866025404
    let t = f64::Aff3 { +2 * COS60, -2 * SIN60, 100, +2 * SIN60, +2 * COS60, 100 }
    draw::copy(dst, image::Point { x: 20, y: 30 }, src, src.bounds(), draw::OVER, nil)
    for (i, q) in qs {
        q.scale(dst, image::rect(200 + (10 * i), 100 * i, 600 + (10 * i), 150 + (100 * i)), src, src.bounds(), draw::OVER, nil)
    }
    draw::nearest_neighbor.transform(dst, t, src, src.bounds(), draw::OVER, nil)
    let red = image::new_nrgba(image::rect(0, 0, 16, 16))
    {
        let mutable y = 0
        while y < 16 {
            {
                let mutable x = 0
                while x < 16 {
                    red.set_nrgba(x, y, color::NRGBA { r: ((x * 0x11) as uint8), a: ((y * 0x11) as uint8) })
                    x += 1
                }
            }
            y += 1
        }
    }
    red.set_nrgba(0, 0, color::NRGBA { r: 0xff, g: 0xff, b: 0x00, a: 0xff })
    red.set_nrgba(15, 15, color::NRGBA { r: 0xff, g: 0xff, b: 0x00, a: 0xff })
    let ops = ([draw::Op]) { draw::OVER, draw::SRC }
    for (i_1, op) in ops {
        let dr = image::rect(120 + (10 * i_1), 150 + (60 * i_1), 170 + (10 * i_1), 200 + (60 * i_1))
        draw::nearest_neighbor.scale(dst, dr, red, red.bounds(), op, nil)
        let t_1 = f64::Aff3 { +COS60, -SIN60, ((190 + (10 * i_1)) as float), +SIN60, +COS60, ((140 + (50 * i_1)) as float) }
        draw::nearest_neighbor.transform(dst, t_1, red, red.bounds(), op, nil)
    }
    let dr_1 = image::rect(0, 0, 128, 128)
    let checkerboard = image::new_alpha(dr_1)
    {
        let mutable y_1 = dr_1.min.y
        while y_1 < dr_1.max.y {
            {
                let mutable x_1 = dr_1.min.x
                while x_1 < dr_1.max.x {
                    if ((x_1 / 20) % 2) == ((y_1 / 20) % 2) {
                        checkerboard.set_alpha(x_1, y_1, color::Alpha { a: 0xff })
                    }
                    x_1 += 1
                }
            }
            y_1 += 1
        }
    }
    let sr = image::rect(0, 0, 16, 16)
    let circle = image::new_alpha(sr)
    {
        let mutable y_2 = sr.min.y
        while y_2 < sr.max.y {
            {
                let mutable x_2 = sr.min.x
                while x_2 < sr.max.x {
                    let (dx, dy) = (x_2 - 10, y_2 - 8)
                    {
                        let d = 32 * math::sqrt(((dx * dx) as float) + ((dy * dy) as float))
                        if d < 0xff {
                            circle.set_alpha(x_2, y_2, color::Alpha { a: 0xff - (d as uint8) })
                        }
                    }
                    x_2 += 1
                }
            }
            y_2 += 1
        }
    }
    let cyan = image::new_uniform(color::RGBA { r: 0x00, g: 0xff, b: 0xff, a: 0xff })
    draw::nearest_neighbor.scale(dst, dr_1, cyan, sr, draw::OVER, &draw::Options { dst_mask: checkerboard, src_mask: circle })
    if false {
        let (f_dst, mutable err_1) = os::create("out.png")
        if err_1 != nil {
            log::fatal(err_1)
        }
        defer f_dst.close()
        err_1 = png::encode(f_dst, dst)
        if err_1 != nil {
            log::fatal(err_1)
        }
    }
    fmt::printf("dst has bounds %v.\n", dst.bounds())
}
