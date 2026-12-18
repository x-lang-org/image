// Copyright 2016 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

module plan9font

import image
import io.ioutil
import path
import path.filepath
import testing
import "golang.org/x/image/font"

export function test_metrics(t: &testing::T) {
    let read_file = function(name: string) -> ([byte], Error) {
        return ioutil::read_file(filepath::from_slash(path::join("../testdata/fixed", name)))
    }
    let (data, mutable err) = read_file("unicode.7x13.font")
    if err != nil {
        t.fatal(err)
    }
    let (face, _tmp) = parse_font(data, read_file)
    err = _tmp
    if err != nil {
        t.fatal(err)
    }
    let want = font::Metrics { height: 832, ascent: 704, descent: 128, x_height: 704, cap_height: 704, caret_slope: image::Point { x: 0, y: 1 } }
    {
        let got = face.metrics()
        if got != want {
            t.errorf("unicode.7x13.font: Metrics: got %v, want %v", got, want)
        }
    }
    let (sub_data, _tmp_1) = read_file("7x13.0000")
    err = _tmp_1
    if err != nil {
        t.fatal(err)
    }
    let (sub_face, _tmp_2) = parse_subfont(sub_data, 0)
    err = _tmp_2
    if err != nil {
        t.fatal(err)
    }
    {
        let got_1 = sub_face.metrics()
        if got_1 != want {
            t.errorf("7x13.0000: Metrics: got %v, want %v", got_1, want)
        }
    }
}

export function benchmark_parse_subfont(b: &testing::B) {
    let (subfont_data, err) = ioutil::read_file(filepath::from_slash("../testdata/fixed/7x13.0000"))
    if err != nil {
        b.fatal(err)
    }
    b.reset_timer()
    {
        let mutable i = 0
        while i < b.n {
            {
                let (_, err_1) = parse_subfont(subfont_data, 0)
                if err_1 != nil {
                    b.fatal(err_1)
                }
            }
            i += 1
        }
    }
}
