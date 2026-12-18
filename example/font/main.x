// Copyright 2015 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

//x:build example

// This build tag means that "go install golang.org/x/image/..." doesn't
// install this example program. Use "go run main.go" to run it or "go install
// -tags=example" to install it.

// Font is a basic example of using fonts.

module main

import flag
import image
import image.color
import image.draw
import image.png
import io.ioutil
import log
import os
import path.filepath
import strings
import "golang.org/x/image/font"
import "golang.org/x/image/font/plan9font"
import "golang.org/x/image/math/fixed"

let font_flag = flag::string_val("font", "", "filename of the Plan 9 font or subfont file, such as \"lucsans/unicode.8.font\" or \"lucsans/lsr.14\"")
let first_rune_flag = flag::int_val("firstrune", 0, "the Unicode code point of the first rune in the subfont file")

function pt(p: fixed::Point26_6) -> image::Point {
    return image::Point { x: ((p.x + 32) as integer) >> 6, y: ((p.y + 32) as integer) >> 6 }
}

function main() {
    flag::parse()
    if *font_flag == "" {
        flag::usage()
        log::fatal("no font specified")
    }
    let mutable face: font::Face = nil
    if strings::has_suffix(*font_flag, ".font") {
        let (font_data, mutable err) = ioutil::read_file(*font_flag)
        if err != nil {
            log::fatal(err)
        }
        let dir = filepath::dir(*font_flag)
        (face, err) = plan9font::parse_font(font_data, function(name: string) -> ([byte], Error) {
            return ioutil::read_file(filepath::join(dir, filepath::from_slash(name)))
        })
        if err != nil {
            log::fatal(err)
        }
    } else {
        let (font_data_1, mutable err_1) = ioutil::read_file(*font_flag)
        if err_1 != nil {
            log::fatal(err_1)
        }
        (face, err_1) = plan9font::parse_subfont(font_data_1, ((*first_rune_flag) as character))
        if err_1 != nil {
            log::fatal(err_1)
        }
    }
    let dst = image::new_rgba(image::rect(0, 0, 800, 300))
    draw::draw(dst, dst.bounds(), image::black, image::Point {}, draw::SRC)
    let mutable d = &font::Drawer { dst: dst, src: image::white, face: face }
    let ss = ([string]) { "The quick brown fox jumps over the lazy dog.", "Hello, 世界.", "U+FFFD is \ufffd." }
    for (i, s) in ss {
        d.dot = fixed::p(20, (100 * i) + 80)
        let dot0 = pt(d.dot)
        d.draw_string(s)
        let dot1 = pt(d.dot)
        dst.set_rgba(dot0.x, dot0.y, color::RGBA { r: 0xff, g: 0x00, b: 0x00, a: 0xff })
        dst.set_rgba(dot1.x, dot1.y, color::RGBA { r: 0x00, g: 0x00, b: 0xff, a: 0xff })
    }
    let (out, mutable err_2) = os::create("out.png")
    if err_2 != nil {
        log::fatal(err_2)
    }
    defer out.close()
    {
        let mutable err_3 = png::encode(out, dst)
        if err_3 != nil {
            log::fatal(err_3)
        }
    }
}
