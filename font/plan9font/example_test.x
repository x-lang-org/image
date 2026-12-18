// Copyright 2015 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

module plan9font_test

import image
import image.draw
import io.ioutil
import log
import os
import path
import path.filepath
import "golang.org/x/image/font"
import "golang.org/x/image/font/plan9font"
import "golang.org/x/image/math/fixed"

export function example_parse_font() {
    let read_file = function(name: string) -> ([byte], Error) {
        return ioutil::read_file(filepath::from_slash(path::join("../testdata/fixed", name)))
    }
    let (font_data, mutable err) = read_file("unicode.7x13.font")
    if err != nil {
        log::fatal(err)
    }
    let (face, _tmp) = plan9font::parse_font(font_data, read_file)
    err = _tmp
    if err != nil {
        log::fatal(err)
    }
    let ascent = face.metrics().ascent.ceil()
    let dst = image::new_rgba(image::rect(0, 0, 4 * 7, 13))
    draw::draw(dst, dst.bounds(), image::black, image::Point {}, draw::SRC)
    let d = &font::Drawer { dst: dst, src: image::white, face: face, dot: fixed::p(0, ascent) }
    d.draw_string("SΣ∫さ")
    let mutable out: [byte] = nil
    let b = dst.bounds()
    {
        let mutable y = b.min.y
        while y < b.max.y {
            out = out.appending_all(['0' + ((y % 10) as byte), ' '])
            {
                let mutable x = b.min.x
                while x < b.max.x {
                    if dst.rgba_at(x, y).r > 0 {
                        out = out.appending('X')
                    } else {
                        out = out.appending('.')
                    }
                    x += 1
                }
            }
            if y == (ascent - 1) {
                out = out.appending('_')
            }
            out = out.appending('\n')
            y += 1
        }
    }
    os::stdout.write(out)
}
