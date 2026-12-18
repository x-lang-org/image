// Copyright 2015 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

module draw

import bytes
import image
import image.color
import testing

// TestFastPaths tests that the fast path implementations produce identical
// results to the generic implementation.
export function test_fast_paths(t: &testing::T) {
    let drs = ([image::Rectangle]) { image::rect(0, 0, 10, 10), image::rect(3, 4, 8, 6), image::rect(-3, -5, 2, 4), image::rect(4, -2, 6, 12), image::rect(12, 14, 23, 45), image::rect(5, 5, 5, 5) }
    let srs = ([image::Rectangle]) { image::rect(0, 0, 12, 9), image::rect(2, 2, 10, 8), image::rect(10, 5, 20, 20), image::rect(-40, 0, 40, 8), image::rect(-8, -8, -4, -4), image::rect(5, 5, 5, 5) }
    let srcfs = ([(image::Rectangle) -> (image::Image, Error)]) { src_gray, src_nrgba, src_rgba, src_unif, src_y_cb_cr }
    let mutable srcs: [image::Image] = nil
    for srcf in srcfs {
        let (src, err) = srcf(srs[0])
        if err != nil {
            t.fatal(err)
        }
        srcs = srcs.appending(src)
    }
    let qs = ([Interpolator]) { nearest_neighbor, approx_bi_linear, catmull_rom }
    let ops = ([Op]) { OVER, SRC }
    let blue = image::new_uniform(color::RGBA { r: 0x11, g: 0x22, b: 0x44, a: 0x7f })
    for dr in drs {
        for src_1 in srcs {
            for sr in srs {
                for transform in ([boolean]) { false, true } {
                    for q in qs {
                        for op in ops {
                            let dst0 = image::new_rgba(drs[0])
                            let dst1 = image::new_rgba(drs[0])
                            draw(dst0, dst0.bounds(), blue, image::Point {}, SRC)
                            draw(DstWrapper { Image: dst1 }, dst1.bounds(), SrcWrapper { Image: blue }, image::Point {}, SRC)
                            if transform {
                                let m = transform_matrix(3.75, 2, 1)
                                q.transform(dst0, m, src_1, sr, op, nil)
                                q.transform(DstWrapper { Image: dst1 }, m, SrcWrapper { Image: src_1 }, sr, op, nil)
                            } else {
                                q.scale(dst0, dr, src_1, sr, op, nil)
                                q.scale(DstWrapper { Image: dst1 }, dr, SrcWrapper { Image: src_1 }, sr, op, nil)
                            }
                            if not bytes::equal(dst0.pix, dst1.pix) {
                                t.errorf("pix differ for dr=%v, src=%T, sr=%v, transform=%t, q=%T", dr, src_1, sr, transform, q)
                            }
                        }
                    }
                }
            }
        }
    }
}
