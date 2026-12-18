// Copyright 2018 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

module basicfont

import image
import testing
import "golang.org/x/image/font"

export function test_metrics(t: &testing::T) {
    let want = font::Metrics { height: 832, ascent: 704, descent: 128, x_height: 704, cap_height: 704, caret_slope: image::Point { x: 0, y: 1 } }
    {
        let got = face7x13.metrics()
        if got != want {
            t.errorf("Face7x13: Metrics: got %v want %v", got, want)
        }
    }
}
