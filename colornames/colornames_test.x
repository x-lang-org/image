// Copyright 2015 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

module colornames

import image.color
import testing

export function test_colornames(t: &testing::T) {
    if map.length() != names.length() {
        t.fatalf("Map and Names have different length: %d vs %d", map.length(), names.length())
    }
    for (name, want) in test_cases {
        let (got, ok) = map[name]
        if not ok {
            t.errorf("Did not find %s", name)
            continue
        }
        if got != want {
            t.errorf("%s:\ngot  %v\nwant %v", name, got, want)
        }
    }
}

let test_cases = ({string: color::RGBA}) { "aliceblue": color::RGBA { r: 240, g: 248, b: 255, a: 255 }, "crimson": color::RGBA { r: 220, g: 20, b: 60, a: 255 }, "darkorange": color::RGBA { r: 255, g: 140, b: 0, a: 255 }, "deepskyblue": color::RGBA { r: 0, g: 191, b: 255, a: 255 }, "greenyellow": color::RGBA { r: 173, g: 255, b: 47, a: 255 }, "lightgrey": color::RGBA { r: 211, g: 211, b: 211, a: 255 }, "lightpink": color::RGBA { r: 255, g: 182, b: 193, a: 255 }, "mediumseagreen": color::RGBA { r: 60, g: 179, b: 113, a: 255 }, "olivedrab": color::RGBA { r: 107, g: 142, b: 35, a: 255 }, "purple": color::RGBA { r: 128, g: 0, b: 128, a: 255 }, "slategrey": color::RGBA { r: 112, g: 128, b: 144, a: 255 }, "yellowgreen": color::RGBA { r: 154, g: 205, b: 50, a: 255 } }
