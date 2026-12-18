// Copyright 2016 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

module vector

import bytes
import fmt
import math
import math.rand
import runtime
import testing

// TestDivideByFFFF tests that dividing by 0xffff is equivalent to multiplying
// and then shifting by magic constants. The Go compiler itself issues this
// multiply-and-shift for a division by the constant value 0xffff. This trick
// is used in the asm code as the GOARCH=amd64 SIMD instructions have parallel
// multiply but not parallel divide.
//
// There's undoubtedly a justification somewhere in Hacker's Delight chapter 10
// "Integer Division by Constants", but I don't have a more specific link.
//
// http://www.hackersdelight.org/divcMore.pdf and
// http://www.hackersdelight.org/magic.htm
export function test_divide_by_ffff(t: &testing::T) {
    const MUL = 0x80008001
    const SHIFT = 47
    let rng = rand::new(rand::new_source(1))
    {
        let mutable i = 0
        while i < 20000 {
            let u = rng.uint32()
            let got = ((((u as uint64) * MUL) >> SHIFT) as uint32)
            let want = u / 0xffff
            if got != want {
                t.fatalf("i=%d, u=%#08x: got %#08x, want %#08x", i, u, got, want)
            }
            i += 1
        }
    }
}

export function test_fixed_accumulate_simd_unaligned(t: &testing::T) {
    if not HAVE_ACCUMULATE_SIMD {
        t.skip("No SIMD implemention")
    }
    let dst = ([uint8])::with_length(64)
    let src = ([uint32])::with_length(64)
    {
        let mutable d = 0
        while d < 16 {
            {
                let mutable s = 0
                while s < 16 {
                    fixed_accumulate_op_src_simd(dst[d..<d + 32], src[s..<s + 32])
                    s += 1
                }
            }
            d += 1
        }
    }
}

export function test_floating_accumulate_simd_unaligned(t: &testing::T) {
    if not HAVE_ACCUMULATE_SIMD {
        t.skip("No SIMD implemention")
    }
    let dst = ([uint8])::with_length(64)
    let src = ([float32])::with_length(64)
    {
        let mutable d = 0
        while d < 16 {
            {
                let mutable s = 0
                while s < 16 {
                    floating_accumulate_op_src_simd(dst[d..<d + 32], src[s..<s + 32])
                    s += 1
                }
            }
            d += 1
        }
    }
}

export function test_fixed_accumulate_simd_short_dst(t: &testing::T) {
    if not HAVE_ACCUMULATE_SIMD {
        t.skip("No SIMD implemention")
    }
    const ONE_QUARTER = (((FX_ONE * FX_ONE) as Int2ϕ) as uint32) / 4
    let src = ([uint32]) { ONE_QUARTER, ONE_QUARTER, ONE_QUARTER, ONE_QUARTER }
    {
        let mutable i = 0
        while i < 4 {
            let dst = ([uint8])::with_length(4)
            fixed_accumulate_op_src_simd(dst[..<i], src[..<i])
            for j in 0..<dst.length() {
                if j < i {
                    {
                        let got = dst[j]
                        if got == 0 {
                            t.errorf("i=%d, j=%d: got %#02x, want non-zero", i, j, got)
                        }
                    }
                } else {
                    {
                        let got_1 = dst[j]
                        if got_1 != 0 {
                            t.errorf("i=%d, j=%d: got %#02x, want zero", i, j, got_1)
                        }
                    }
                }
            }
            i += 1
        }
    }
}

export function test_floating_accumulate_simd_short_dst(t: &testing::T) {
    if not HAVE_ACCUMULATE_SIMD {
        t.skip("No SIMD implemention")
    }
    const ONE_QUARTER = 0.25
    let src = ([float32]) { ONE_QUARTER, ONE_QUARTER, ONE_QUARTER, ONE_QUARTER }
    {
        let mutable i = 0
        while i < 4 {
            let dst = ([uint8])::with_length(4)
            floating_accumulate_op_src_simd(dst[..<i], src[..<i])
            for j in 0..<dst.length() {
                if j < i {
                    {
                        let got = dst[j]
                        if got == 0 {
                            t.errorf("i=%d, j=%d: got %#02x, want non-zero", i, j, got)
                        }
                    }
                } else {
                    {
                        let got_1 = dst[j]
                        if got_1 != 0 {
                            t.errorf("i=%d, j=%d: got %#02x, want zero", i, j, got_1)
                        }
                    }
                }
            }
            i += 1
        }
    }
}

export function test_fixed_accumulate_op_over_short(t: &testing::T) {
    test_acc(t, fx_in_short, fx_mask_short, "over")
}

export function test_fixed_accumulate_op_src_short(t: &testing::T) {
    test_acc(t, fx_in_short, fx_mask_short, "src")
}

export function test_fixed_accumulate_mask_short(t: &testing::T) {
    test_acc(t, fx_in_short, fx_mask_short, "mask")
}

export function test_floating_accumulate_op_over_short(t: &testing::T) {
    test_acc(t, fl_in_short, fl_mask_short, "over")
}

export function test_floating_accumulate_op_src_short(t: &testing::T) {
    test_acc(t, fl_in_short, fl_mask_short, "src")
}

export function test_floating_accumulate_mask_short(t: &testing::T) {
    test_acc(t, fl_in_short, fl_mask_short, "mask")
}

export function test_fixed_accumulate_op_over16(t: &testing::T) {
    test_acc(t, fx_in16, fx_mask16, "over")
}

export function test_fixed_accumulate_op_src16(t: &testing::T) {
    test_acc(t, fx_in16, fx_mask16, "src")
}

export function test_fixed_accumulate_mask16(t: &testing::T) {
    test_acc(t, fx_in16, fx_mask16, "mask")
}

export function test_floating_accumulate_op_over16(t: &testing::T) {
    test_acc(t, fl_in16, fl_mask16, "over")
}

export function test_floating_accumulate_op_src16(t: &testing::T) {
    test_acc(t, fl_in16, fl_mask16, "src")
}

export function test_floating_accumulate_mask16(t: &testing::T) {
    test_acc(t, fl_in16, fl_mask16, "mask")
}

function test_acc(t: &testing::T, in: any, mask: [uint32], op: string) {
    for simd in ([boolean]) { false, true } {
        let mutable max_n = 0
        when in is {
            [uint32] as in_1 => {
                if simd and not HAVE_ACCUMULATE_SIMD {
                    continue
                }
                max_n = in_1.length()
            }
            [float32] as in_1 => {
                if simd and not HAVE_ACCUMULATE_SIMD {
                    continue
                }
                max_n = in_1.length()
            }
        }
        for n in ([integer]) { 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 33, 55, 79, 96, 120, 165, 256, max_n } {
            if n > max_n {
                continue
            }
            let mutable got8: [uint8] = nil
            let mutable want8: [uint8] = nil
            let mutable got32: [uint32] = nil
            let mutable want32: [uint32] = nil
            when op is {
                "over" => {
                    const BACKGROUND = 0x40
                    got8 = ([uint8])::with_length(n)
                    for i in 0..<got8.length() {
                        got8[i] = BACKGROUND
                    }
                    want8 = ([uint8])::with_length(n)
                    for i_1 in 0..<want8.length() {
                        let dst_a = ((BACKGROUND * 0x101) as uint32)
                        let mask_a = mask[i_1]
                        let out_a = ((dst_a * (0xffff - mask_a)) / 0xffff) + mask_a
                        want8[i_1] = ((out_a >> 8) as uint8)
                    }
                }
                "src" => {
                    got8 = ([uint8])::with_length(n)
                    want8 = ([uint8])::with_length(n)
                    for i_2 in 0..<want8.length() {
                        want8[i_2] = ((mask[i_2] >> 8) as uint8)
                    }
                }
                "mask" => {
                    got32 = ([uint32])::with_length(n)
                    want32 = mask[..<n]
                }
            }
            when in is {
                [uint32] as in_2 => {
                    when op is {
                        "over" => {
                            if simd {
                                fixed_accumulate_op_over_simd(got8, in_2[..<n])
                            } else {
                                fixed_accumulate_op_over(got8, in_2[..<n])
                            }
                        }
                        "src" => {
                            if simd {
                                fixed_accumulate_op_src_simd(got8, in_2[..<n])
                            } else {
                                fixed_accumulate_op_src(got8, in_2[..<n])
                            }
                        }
                        "mask" => {
                            got32.copy_from(in_2[..<n])
                            if simd {
                                fixed_accumulate_mask_simd(got32)
                            } else {
                                fixed_accumulate_mask(got32)
                            }
                        }
                    }
                }
                [float32] as in_2 => {
                    when op is {
                        "over" => {
                            if simd {
                                floating_accumulate_op_over_simd(got8, in_2[..<n])
                            } else {
                                floating_accumulate_op_over(got8, in_2[..<n])
                            }
                        }
                        "src" => {
                            if simd {
                                floating_accumulate_op_src_simd(got8, in_2[..<n])
                            } else {
                                floating_accumulate_op_src(got8, in_2[..<n])
                            }
                        }
                        "mask" => {
                            if simd {
                                floating_accumulate_mask_simd(got32, in_2[..<n])
                            } else {
                                floating_accumulate_mask(got32, in_2[..<n])
                            }
                        }
                    }
                }
            }
            if op != "mask" {
                if not bytes::equal(got8, want8) {
                    t.errorf("simd=%t, n=%d:\ngot:  % x\nwant: % x", simd, n, got8, want8)
                }
            } else {
                if not uint32s_match(got32, want32) {
                    t.errorf("simd=%t, n=%d:\ngot:  % x\nwant: % x", simd, n, got32, want32)
                }
            }
        }
    }
}

// approxEquals returns whether got is within 0.1% of want.
function approx_equals(got: float, want: float) -> boolean {
    const TOLERANCE = 0.001
    return math::abs(got - want) <= (math::abs(want) * TOLERANCE)
}

// sixteen is used by TestFloat32ArithmeticWithinTolerance, below. It needs to
// be a package-level variable so that the compiler does not replace the
// calculation with a single constant.
let sixteen: float32 = 16

// TestFloat32ArithmeticWithinTolerance checks that approxEquals' tolerance is
// sufficiently high so that the results of two separate ways of computing the
// arbitrary fraction 16 / 1122 are deemed "approximately equal" even if they
// aren't "exactly equal".
//
// We're not testing whether the computation on amd64 or wasm is "right" or
// "wrong". We're testing that we cope with them being different.
//
// On GOARCH=amd64, printing x and y gives:
//
//	0.0142602495543672
//	0.014260249212384224
//
// On GOARCH=wasm, printing x and y gives:
//
//	0.0142602495543672
//	0.0142602495543672
//
// The infinitely precise (mathematical) answer is:
//
//	0.014260249554367201426024955436720142602495543672recurring...
//
// See https://play.golang.org/p/RxzKSdD_suE
//
// This test establishes a lower bound on approxEquals' tolerance constant.
// Passing this one test (on all of the various supported GOARCH's) is a
// necessary but not a sufficient condition on that value. Other tests in this
// package that call uint32sMatch or float32sMatch (such as TestMakeFxInXxx,
// TestMakeFlInXxx or anything calling testAcc) also require a sufficiently
// large tolerance. But those tests are more complicated, and if there is a
// problem with the tolerance constant, debugging this test can be simpler.
export function test_float32_arithmetic_within_tolerance(t: &testing::T) {
    let x = (sixteen as float) / 1122
    let y = ((sixteen / 1122) as float)
    if not approx_equals(x, y) {
        t.errorf("x and y were not approximately equal:\nx = %v\ny = %v", x, y)
    }
}

function uint32s_match(xs: [uint32], ys: [uint32]) -> boolean {
    if xs.length() != ys.length() {
        return false
    }
    if runtime::GOARCH == "wasm" {
        for i in 0..<xs.length() {
            if not approx_equals((xs[i] as float), (ys[i] as float)) {
                return false
            }
        }
    } else {
        for i_1 in 0..<xs.length() {
            if xs[i_1] != ys[i_1] {
                return false
            }
        }
    }
    return true
}

function float32s_match(xs: [float32], ys: [float32]) -> boolean {
    if xs.length() != ys.length() {
        return false
    }
    if runtime::GOARCH == "wasm" {
        for i in 0..<xs.length() {
            if not approx_equals((xs[i] as float), (ys[i] as float)) {
                return false
            }
        }
    } else {
        for i_1 in 0..<xs.length() {
            if xs[i_1] != ys[i_1] {
                return false
            }
        }
    }
    return true
}

export function benchmark_fixed_accumulate_op_over16(b: &testing::B) {
    bench_acc(b, fx_in16, "over", false)
}

export function benchmark_fixed_accumulate_op_over_simd16(b: &testing::B) {
    bench_acc(b, fx_in16, "over", true)
}

export function benchmark_fixed_accumulate_op_src16(b: &testing::B) {
    bench_acc(b, fx_in16, "src", false)
}

export function benchmark_fixed_accumulate_op_src_simd16(b: &testing::B) {
    bench_acc(b, fx_in16, "src", true)
}

export function benchmark_fixed_accumulate_mask16(b: &testing::B) {
    bench_acc(b, fx_in16, "mask", false)
}

export function benchmark_fixed_accumulate_mask_simd16(b: &testing::B) {
    bench_acc(b, fx_in16, "mask", true)
}

export function benchmark_floating_accumulate_op_over16(b: &testing::B) {
    bench_acc(b, fl_in16, "over", false)
}

export function benchmark_floating_accumulate_op_over_simd16(b: &testing::B) {
    bench_acc(b, fl_in16, "over", true)
}

export function benchmark_floating_accumulate_op_src16(b: &testing::B) {
    bench_acc(b, fl_in16, "src", false)
}

export function benchmark_floating_accumulate_op_src_simd16(b: &testing::B) {
    bench_acc(b, fl_in16, "src", true)
}

export function benchmark_floating_accumulate_mask16(b: &testing::B) {
    bench_acc(b, fl_in16, "mask", false)
}

export function benchmark_floating_accumulate_mask_simd16(b: &testing::B) {
    bench_acc(b, fl_in16, "mask", true)
}

export function benchmark_fixed_accumulate_op_over64(b: &testing::B) {
    bench_acc(b, fx_in64, "over", false)
}

export function benchmark_fixed_accumulate_op_over_simd64(b: &testing::B) {
    bench_acc(b, fx_in64, "over", true)
}

export function benchmark_fixed_accumulate_op_src64(b: &testing::B) {
    bench_acc(b, fx_in64, "src", false)
}

export function benchmark_fixed_accumulate_op_src_simd64(b: &testing::B) {
    bench_acc(b, fx_in64, "src", true)
}

export function benchmark_fixed_accumulate_mask64(b: &testing::B) {
    bench_acc(b, fx_in64, "mask", false)
}

export function benchmark_fixed_accumulate_mask_simd64(b: &testing::B) {
    bench_acc(b, fx_in64, "mask", true)
}

export function benchmark_floating_accumulate_op_over64(b: &testing::B) {
    bench_acc(b, fl_in64, "over", false)
}

export function benchmark_floating_accumulate_op_over_simd64(b: &testing::B) {
    bench_acc(b, fl_in64, "over", true)
}

export function benchmark_floating_accumulate_op_src64(b: &testing::B) {
    bench_acc(b, fl_in64, "src", false)
}

export function benchmark_floating_accumulate_op_src_simd64(b: &testing::B) {
    bench_acc(b, fl_in64, "src", true)
}

export function benchmark_floating_accumulate_mask64(b: &testing::B) {
    bench_acc(b, fl_in64, "mask", false)
}

export function benchmark_floating_accumulate_mask_simd64(b: &testing::B) {
    bench_acc(b, fl_in64, "mask", true)
}

function bench_acc(b: &testing::B, in: any, op: string, simd: boolean) {
    let mutable f: () -> unit = nil
    when in is {
        [uint32] as in_1 => {
            if simd and not HAVE_ACCUMULATE_SIMD {
                b.skip("No SIMD implemention")
            }
            when op is {
                "over" => {
                    let dst = ([uint8])::with_length(in_1.length())
                    if simd {
                        f = function() {
                            fixed_accumulate_op_over_simd(dst, in_1)
                        }
                    } else {
                        f = function() {
                            fixed_accumulate_op_over(dst, in_1)
                        }
                    }
                }
                "src" => {
                    let dst_1 = ([uint8])::with_length(in_1.length())
                    if simd {
                        f = function() {
                            fixed_accumulate_op_src_simd(dst_1, in_1)
                        }
                    } else {
                        f = function() {
                            fixed_accumulate_op_src(dst_1, in_1)
                        }
                    }
                }
                "mask" => {
                    let buf = ([uint32])::with_length(in_1.length())
                    buf.copy_from(in_1)
                    if simd {
                        f = function() {
                            fixed_accumulate_mask_simd(buf)
                        }
                    } else {
                        f = function() {
                            fixed_accumulate_mask(buf)
                        }
                    }
                }
            }
        }
        [float32] as in_1 => {
            if simd and not HAVE_ACCUMULATE_SIMD {
                b.skip("No SIMD implemention")
            }
            when op is {
                "over" => {
                    let dst_2 = ([uint8])::with_length(in_1.length())
                    if simd {
                        f = function() {
                            floating_accumulate_op_over_simd(dst_2, in_1)
                        }
                    } else {
                        f = function() {
                            floating_accumulate_op_over(dst_2, in_1)
                        }
                    }
                }
                "src" => {
                    let dst_3 = ([uint8])::with_length(in_1.length())
                    if simd {
                        f = function() {
                            floating_accumulate_op_src_simd(dst_3, in_1)
                        }
                    } else {
                        f = function() {
                            floating_accumulate_op_src(dst_3, in_1)
                        }
                    }
                }
                "mask" => {
                    let dst_4 = ([uint32])::with_length(in_1.length())
                    if simd {
                        f = function() {
                            floating_accumulate_mask_simd(dst_4, in_1)
                        }
                    } else {
                        f = function() {
                            floating_accumulate_mask(dst_4, in_1)
                        }
                    }
                }
            }
        }
    }
    b.reset_timer()
    {
        let mutable i = 0
        while i < b.n {
            f()
            i += 1
        }
    }
}

// itou exists because "uint32(int2ϕ(-1))" doesn't compile: constant -1
// overflows uint32.
function itou(i: Int2ϕ) -> uint32 {
    return (i as uint32)
}

let fx_in_short = ([uint32]) { itou(+0x08000), itou(-0x20000), itou(+0x10000), itou(+0x18000), itou(+0x08000), itou(+0x00000), itou(-0x40000), itou(-0x20000), itou(+0x10000), itou(+0x38000), itou(+0x10000), itou(+0x30000) }

let fl_in_short = ([float32]) { +0.125, -0.500, +0.250, +0.375, +0.125, +0.000, -1.000, -0.500, +0.250, +0.875, +0.250, +0.750 }

let fx_mask_short = ([uint32]) { 0x2000, 0x6000, 0x2000, 0x4000, 0x6000, 0x6000, 0xa000, 0xffff, 0xe000, 0x0000, 0x4000, 0xffff }

let fl_mask_short = ([uint32]) { 0x1fff, 0x5fff, 0x1fff, 0x3fff, 0x5fff, 0x5fff, 0x9fff, 0xffff, 0xdfff, 0x0000, 0x3fff, 0xffff }

export function test_make_fx_in_xxx(t: &testing::T) {
    let dump = function(us: [uint32]) -> string {
        let b: bytes::Buffer = bytes::Buffer {}
        for (i, u) in us {
            if (i % 8) == 0 {
                b.write_byte('\n')
            }
            fmt::fprintf(&b, "%#08x, ", u)
        }
        return b.string()
    }
    if not uint32s_match(fx_in16, hard_coded_fx_in16) {
        t.errorf("height 16: got:%v\nwant:%v", dump(fx_in16), dump(hard_coded_fx_in16))
    }
}

export function test_make_fl_in_xxx(t: &testing::T) {
    let dump = function(fs: [float32]) -> string {
        let b: bytes::Buffer = bytes::Buffer {}
        for (i, f) in fs {
            if (i % 8) == 0 {
                b.write_byte('\n')
            }
            fmt::fprintf(&b, "%v, ", f)
        }
        return b.string()
    }
    if not float32s_match(fl_in16, hard_coded_fl_in16) {
        t.errorf("height 16: got:%v\nwant:%v", dump(fl_in16), dump(hard_coded_fl_in16))
    }
}

function make_in_xxx(height: integer, use_floating_point_math: boolean) -> &Rasterizer {
    let (width, data) = scaled_benchmark_glyph_data(height)
    let z = new_rasterizer(width, height)
    z.set_use_floating_point_math(use_floating_point_math)
    for d in data {
        when d.n is {
            0 => {
                z.move_to(d.px, d.py)
            }
            1 => {
                z.line_to(d.px, d.py)
            }
            2 => {
                z.quad_to(d.px, d.py, d.qx, d.qy)
            }
        }
    }
    return z
}

function make_fx_in_xxx(height: integer) -> [uint32] {
    let z = make_in_xxx(height, false)
    return z.buf_u32
}

function make_fl_in_xxx(height: integer) -> [float32] {
    let z = make_in_xxx(height, true)
    return z.buf_f32
}

let fx_in16 = make_fx_in_xxx(16)
let fx_in64 = make_fx_in_xxx(64)
let fl_in16 = make_fl_in_xxx(16)
let fl_in64 = make_fl_in_xxx(64)

let hard_coded_fx_in16 = ([uint32]) { 0x00000000, 0x00000000, 0xffffe91d, 0xfffe7c4a, 0xfffeaa9f, 0xffff4e33, 0xffffc1c5, 0x00007782, 0x00009619, 0x0001a857, 0x000129e9, 0x00000028, 0x00000000, 0x00000000, 0xffff6e70, 0xfffd3199, 0xffff5ff8, 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00014b29, 0x0002acf3, 0x000007e2, 0xffffca5a, 0xfffcab73, 0xffff8a34, 0x00001b55, 0x0001b334, 0x0001449e, 0x0000434d, 0xffff62ec, 0xfffe1443, 0xffff325d, 0x00000000, 0x0002234a, 0x0001dcb6, 0xfffe2948, 0xfffdd6b8, 0x00000000, 0x00028cc0, 0x00017340, 0x00000000, 0x00000000, 0x00000000, 0xffffd2d6, 0xfffcadd0, 0xffff7f5c, 0x00007400, 0x00038c00, 0xfffe9260, 0xffff2da0, 0x0000023a, 0x0002259b, 0x0000182a, 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0xfffdc600, 0xfffe3a00, 0x00000059, 0x0003a44d, 0x00005b59, 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0xfffe33f3, 0xfffdcc0d, 0x00000000, 0x00033c02, 0x0000c3fe, 0x00000000, 0x00000000, 0xffffa13d, 0xfffeeec8, 0xffff8c02, 0xffff8c48, 0xffffc7b5, 0x00000000, 0xffff5b68, 0xffff3498, 0x00000000, 0x00033c00, 0x0000c400, 0xffff9bc4, 0xfffdf4a3, 0xfffe8df3, 0xffffe1a8, 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00033c00, 0x000092c7, 0xfffcf373, 0xffff3dc7, 0x00000fcc, 0x00011ae7, 0x000130c3, 0x0000680d, 0x00004a59, 0x00000a20, 0xfffe9dc4, 0xfffe4a3c, 0x00000000, 0x00033c00, 0xfffe87ef, 0xfffe3c11, 0x0000105e, 0x0002b9c4, 0x000135dc, 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0xfffe3600, 0xfffdca00, 0x00000000, 0x00033c00, 0xfffd9000, 0xffff3400, 0x0000e400, 0x00031c00, 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0xfffe3600, 0xfffdca00, 0x00000000, 0x00033c00, 0xfffcf9a5, 0xffffca5b, 0x000120e6, 0x0002df1a, 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0xfffdb195, 0xfffe4e6b, 0x00000000, 0x00033c00, 0xfffd9e00, 0xffff2600, 0x00002f0e, 0x00033ea3, 0x0000924d, 0x00000000, 0x00000000, 0x00000000, 0xfffe83b3, 0xfffd881d, 0xfffff431, 0x00000000, 0x00031f60, 0xffff297a, 0xfffdb726, 0x00000000, 0x000053a7, 0x0001b506, 0x0000a24b, 0xffffa32d, 0xfffead9b, 0xffff0479, 0xffffffc9, 0x00000000, 0x00000000, 0x0002d800, 0x0001249d, 0xfffd67bb, 0xfffe9baa, 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x0000ac03, 0x0001448b, 0xfffe0f70, 0x00000000, 0x000229ea, 0x0001d616, 0xffffff8c, 0xfffebf76, 0xfffe54d9, 0xffff5d9e, 0xffffd3eb, 0x0000c65e, 0x0000fc15, 0x0001d491, 0xffffb566, 0xfffd9433, 0x00000000, 0x0000e4ec }

let hard_coded_fl_in16 = ([float32]) { 0, 0, -0.022306755, -0.3782405, -0.33334962, -0.1741521, -0.0607556, 0.11660573, 0.14664596, 0.41462868, 0.2907673, 0.0001568835, 0, 0, -0.14239307, -0.7012868, -0.15632017, 0, 0, 0, 0, 0, 0, 0.3230303, 0.6690931, 0.007876594, -0.05189419, -0.832786, -0.11531975, 0.026225802, 0.42518616, 0.3154636, 0.06598757, -0.15304244, -0.47969276, -0.20012794, 0, 0.5327272, 0.46727282, -0.45950258, -0.5404974, 0, 0.63484025, 0.36515975, 0, 0, 0, -0.04351709, -0.8293345, -0.12714837, 0.11087036, 0.88912964, -0.35792422, -0.2053554, 0.0022513224, 0.5374398, 0.023588525, 0, 0, 0, 0, -0.55346966, -0.44653034, 0.0002531938, 0.9088273, 0.090919495, 0, 0, 0, 0, 0, 0, 0, 0, -0.44745448, -0.5525455, 0, 0.80748945, 0.19251058, 0, 0, -0.092476256, -0.2661464, -0.11322958, -0.11298219, -0.055094406, 0, -0.16045958, -0.1996116, 0, 0.80748653, 0.19251347, -0.09804727, -0.51129663, -0.3610403, -0.029615778, 0, 0, 0, 0, 0, 0, 0, 0.80748653, 0.14411622, -0.76251525, -0.1890875, 0.01527351, 0.27528667, 0.29730347, 0.101477206, 0.07259522, 0.009900213, -0.34395567, -0.42788061, 0, 0.80748653, -0.3648737, -0.44261283, 0.015778137, 0.6826565, 0.30156538, 0, 0, 0, 0, -0.44563293, -0.55436707, 0, 0.80748653, -0.60703933, -0.20044717, 0.22371745, 0.77628255, 0, 0, 0, 0, 0, -0.44563293, -0.55436707, 0, 0.80748653, -0.7550391, -0.05244744, 0.2797074, 0.72029257, 0, 0, 0, 0, 0, -0.57440215, -0.42559785, 0, 0.80748653, -0.59273535, -0.21475118, 0.04544862, 0.81148535, 0.14306602, 0, 0, 0, -0.369642, -0.61841226, -0.011945802, 0, 0.7791623, -0.20691396, -0.57224834, 0, 0.08218567, 0.42637306, 0.1586175, -0.089709565, -0.32935485, -0.24788953, -0.00022224105, 0, 0, 0.7085409, 0.28821066, -0.64765793, -0.34909368, 0, 0, 0, 0, 0, 0.16679136, 0.31914657, -0.48593786, 0, 0.537915, 0.462085, -0.00041967133, -0.3120329, -0.41914812, -0.15886839, -0.042683028, 0.19370951, 0.24624406, 0.45803425, -0.07049577, -0.6091341, 0, 0.22253075 }

let fx_mask16 = ([uint32]) { 0x0000, 0x0000, 0x05b8, 0x66a6, 0xbbfe, 0xe871, 0xf800, 0xda20, 0xb499, 0x4a84, 0x0009, 0x0000, 0x0000, 0x0000, 0x2463, 0xd7fd, 0xffff, 0xffff, 0xffff, 0xffff, 0xffff, 0xffff, 0xffff, 0xad35, 0x01f8, 0x0000, 0x0d69, 0xe28c, 0xffff, 0xf92a, 0x8c5d, 0x3b36, 0x2a62, 0x51a7, 0xcc97, 0xffff, 0xffff, 0x772d, 0x0000, 0x75ad, 0xffff, 0xffff, 0x5ccf, 0x0000, 0x0000, 0x0000, 0x0000, 0x0b4a, 0xdfd6, 0xffff, 0xe2ff, 0x0000, 0x5b67, 0x8fff, 0x8f70, 0x060a, 0x0000, 0x0000, 0x0000, 0x0000, 0x0000, 0x8e7f, 0xffff, 0xffe9, 0x16d6, 0x0000, 0x0000, 0x0000, 0x0000, 0x0000, 0x0000, 0x0000, 0x0000, 0x0000, 0x7303, 0xffff, 0xffff, 0x30ff, 0x0000, 0x0000, 0x0000, 0x17b0, 0x5bfe, 0x78fe, 0x95ec, 0xa3fe, 0xa3fe, 0xcd24, 0xfffe, 0xfffe, 0x30fe, 0x0001, 0x190d, 0x9be5, 0xf868, 0xfffe, 0xfffe, 0xfffe, 0xfffe, 0xfffe, 0xfffe, 0xfffe, 0xfffe, 0x30fe, 0x0c4c, 0xcf6f, 0xfffe, 0xfc0b, 0xb551, 0x6920, 0x4f1d, 0x3c87, 0x39ff, 0x928e, 0xffff, 0xffff, 0x30ff, 0x8f03, 0xffff, 0xfbe7, 0x4d76, 0x0000, 0x0000, 0x0000, 0x0000, 0x0000, 0x727f, 0xffff, 0xffff, 0x30ff, 0xccff, 0xffff, 0xc6ff, 0x0000, 0x0000, 0x0000, 0x0000, 0x0000, 0x0000, 0x727f, 0xffff, 0xffff, 0x30ff, 0xf296, 0xffff, 0xb7c6, 0x0000, 0x0000, 0x0000, 0x0000, 0x0000, 0x0000, 0x939a, 0xffff, 0xffff, 0x30ff, 0xc97f, 0xffff, 0xf43c, 0x2493, 0x0000, 0x0000, 0x0000, 0x0000, 0x5f13, 0xfd0c, 0xffff, 0xffff, 0x3827, 0x6dc9, 0xffff, 0xffff, 0xeb16, 0x7dd4, 0x5541, 0x6c76, 0xc10f, 0xfff1, 0xffff, 0xffff, 0xffff, 0x49ff, 0x00d8, 0xa6e9, 0xfffe, 0xfffe, 0xfffe, 0xfffe, 0xfffe, 0xfffe, 0xd4fe, 0x83db, 0xffff, 0xffff, 0x7584, 0x0000, 0x001c, 0x503e, 0xbb08, 0xe3a1, 0xeea6, 0xbd0e, 0x7e09, 0x08e5, 0x1b8b, 0xb67f, 0xb67f, 0x7d44 }

let fl_mask16 = ([uint32]) { 0x0000, 0x0000, 0x05b5, 0x668a, 0xbbe0, 0xe875, 0xf803, 0xda29, 0xb49f, 0x4a7a, 0x000a, 0x0000, 0x0000, 0x0000, 0x2473, 0xd7fb, 0xffff, 0xffff, 0xffff, 0xffff, 0xffff, 0xffff, 0xffff, 0xad4d, 0x0204, 0x0000, 0x0d48, 0xe27a, 0xffff, 0xf949, 0x8c70, 0x3bae, 0x2ac9, 0x51f7, 0xccc4, 0xffff, 0xffff, 0x779f, 0x0000, 0x75a1, 0xffff, 0xffff, 0x5d7b, 0x0000, 0x0000, 0x0000, 0x0000, 0x0b23, 0xdf73, 0xffff, 0xe39d, 0x0000, 0x5ba0, 0x9033, 0x8f9f, 0x0609, 0x0000, 0x0000, 0x0000, 0x0000, 0x0000, 0x8db0, 0xffff, 0xffef, 0x1746, 0x0000, 0x0000, 0x0000, 0x0000, 0x0000, 0x0000, 0x0000, 0x0000, 0x0000, 0x728c, 0xffff, 0xffff, 0x3148, 0x0000, 0x0000, 0x0000, 0x17ac, 0x5bce, 0x78cb, 0x95b7, 0xa3d2, 0xa3d2, 0xcce6, 0xffff, 0xffff, 0x3148, 0x0000, 0x1919, 0x9bfd, 0xf86b, 0xffff, 0xffff, 0xffff, 0xffff, 0xffff, 0xffff, 0xffff, 0xffff, 0x3148, 0x0c63, 0xcf97, 0xffff, 0xfc17, 0xb59d, 0x6981, 0x4f87, 0x3cf1, 0x3a68, 0x9276, 0xffff, 0xffff, 0x3148, 0x8eb0, 0xffff, 0xfbf5, 0x4d33, 0x0000, 0x0000, 0x0000, 0x0000, 0x0000, 0x7214, 0xffff, 0xffff, 0x3148, 0xccaf, 0xffff, 0xc6ba, 0x0000, 0x0000, 0x0000, 0x0000, 0x0000, 0x0000, 0x7214, 0xffff, 0xffff, 0x3148, 0xf292, 0xffff, 0xb865, 0x0000, 0x0000, 0x0000, 0x0000, 0x0000, 0x0000, 0x930c, 0xffff, 0xffff, 0x3148, 0xc906, 0xffff, 0xf45d, 0x249f, 0x0000, 0x0000, 0x0000, 0x0000, 0x5ea0, 0xfcf1, 0xffff, 0xffff, 0x3888, 0x6d81, 0xffff, 0xffff, 0xeaf5, 0x7dcf, 0x5533, 0x6c2b, 0xc07b, 0xfff1, 0xffff, 0xffff, 0xffff, 0x4a9d, 0x00d4, 0xa6a1, 0xffff, 0xffff, 0xffff, 0xffff, 0xffff, 0xffff, 0xd54d, 0x8399, 0xffff, 0xffff, 0x764b, 0x0000, 0x001b, 0x4ffc, 0xbb4a, 0xe3f5, 0xeee3, 0xbd4c, 0x7e42, 0x0900, 0x1b0c, 0xb6fc, 0xb6fc, 0x7e04 }

// TestFixedFloatingCloseness compares the closeness of the fixed point and
// floating point rasterizer.
export function test_fixed_floating_closeness(t: &testing::T) {
    if fx_mask16.length() != fl_mask16.length() {
        t.fatalf("len(fxMask16) != len(flMask16)")
    }
    let mutable total = (0 as uint32)
    for i in 0..<fx_mask16.length() {
        let a = fx_mask16[i]
        let b = fl_mask16[i]
        if a > b {
            total += a - b
        } else {
            total += b - a
        }
    }
    let n = fx_mask16.length()
    let percent = ((total * 100) as float) / ((n * 65535) as float)
    t.logf("Comparing closeness of the fixed point and floating point rasterizer.\n" + "Specifically, the elements of fxMask16 and flMask16.\n" + "Total diff = %d, n = %d, avg = %.5f out of 65535, or %.5f%%.\n", total, n, (total as float) / (n as float), percent)
    const THRESHOLD_PERCENT = 1.0
    if percent > THRESHOLD_PERCENT {
        t.errorf("average difference: got %.5f%%, want <= %.5f%%", percent, THRESHOLD_PERCENT)
    }
}
