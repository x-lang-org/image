// Copyright 2015 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

module fixed

import math
import math.rand
import testing

let test_cases = ([struct { x: float, s26_6: string, s52_12: string, floor: integer, round: integer, ceil: integer }]) { struct { x: float, s26_6: string, s52_12: string, floor: integer, round: integer, ceil: integer } { x: 0, s26_6: "0:00", s52_12: "0:0000", floor: 0, round: 0, ceil: 0 }, struct { x: float, s26_6: string, s52_12: string, floor: integer, round: integer, ceil: integer } { x: 1, s26_6: "1:00", s52_12: "1:0000", floor: 1, round: 1, ceil: 1 }, struct { x: float, s26_6: string, s52_12: string, floor: integer, round: integer, ceil: integer } { x: 1.25, s26_6: "1:16", s52_12: "1:1024", floor: 1, round: 1, ceil: 2 }, struct { x: float, s26_6: string, s52_12: string, floor: integer, round: integer, ceil: integer } { x: 2.5, s26_6: "2:32", s52_12: "2:2048", floor: 2, round: 3, ceil: 3 }, struct { x: float, s26_6: string, s52_12: string, floor: integer, round: integer, ceil: integer } { x: 63 / 64.0, s26_6: "0:63", s52_12: "0:4032", floor: 0, round: 1, ceil: 1 }, struct { x: float, s26_6: string, s52_12: string, floor: integer, round: integer, ceil: integer } { x: -0.5, s26_6: "-0:32", s52_12: "-0:2048", floor: -1, round: +0, ceil: +0 }, struct { x: float, s26_6: string, s52_12: string, floor: integer, round: integer, ceil: integer } { x: -4.125, s26_6: "-4:08", s52_12: "-4:0512", floor: -5, round: -4, ceil: -4 }, struct { x: float, s26_6: string, s52_12: string, floor: integer, round: integer, ceil: integer } { x: -7.75, s26_6: "-7:48", s52_12: "-7:3072", floor: -8, round: -8, ceil: -7 } }

export function test_int26_6(t: &testing::T) {
    const ONE = ((1 << 6) as Int26_6)
    for tc in test_cases {
        let x = ((tc.x * (1 << 6)) as Int26_6)
        {
            let (got, want) = (x.string(), tc.s26_6)
            if got != want {
                t.errorf("tc.x=%v: String: got %q, want %q", tc.x, got, want)
            }
        }
        {
            let (got_1, want_1) = (x.floor(), tc.floor)
            if got_1 != want_1 {
                t.errorf("tc.x=%v: Floor: got %v, want %v", tc.x, got_1, want_1)
            }
        }
        {
            let (got_2, want_2) = (x.round(), tc.round)
            if got_2 != want_2 {
                t.errorf("tc.x=%v: Round: got %v, want %v", tc.x, got_2, want_2)
            }
        }
        {
            let (got_3, want_3) = (x.ceil(), tc.ceil)
            if got_3 != want_3 {
                t.errorf("tc.x=%v: Ceil: got %v, want %v", tc.x, got_3, want_3)
            }
        }
        {
            let (got_4, want_4) = (x.mul(ONE), x)
            if got_4 != want_4 {
                t.errorf("tc.x=%v: Mul by one: got %v, want %v", tc.x, got_4, want_4)
            }
        }
        {
            let (got_5, want_5) = (x.mul_1(ONE), x)
            if got_5 != want_5 {
                t.errorf("tc.x=%v: mul by one: got %v, want %v", tc.x, got_5, want_5)
            }
        }
    }
}

export function test_int52_12(t: &testing::T) {
    const ONE = ((1 << 12) as Int52_12)
    for tc in test_cases {
        let x = ((tc.x * (1 << 12)) as Int52_12)
        {
            let (got, want) = (x.string(), tc.s52_12)
            if got != want {
                t.errorf("tc.x=%v: String: got %q, want %q", tc.x, got, want)
            }
        }
        {
            let (got_1, want_1) = (x.floor(), tc.floor)
            if got_1 != want_1 {
                t.errorf("tc.x=%v: Floor: got %v, want %v", tc.x, got_1, want_1)
            }
        }
        {
            let (got_2, want_2) = (x.round(), tc.round)
            if got_2 != want_2 {
                t.errorf("tc.x=%v: Round: got %v, want %v", tc.x, got_2, want_2)
            }
        }
        {
            let (got_3, want_3) = (x.ceil(), tc.ceil)
            if got_3 != want_3 {
                t.errorf("tc.x=%v: Ceil: got %v, want %v", tc.x, got_3, want_3)
            }
        }
        {
            let (got_4, want_4) = (x.mul(ONE), x)
            if got_4 != want_4 {
                t.errorf("tc.x=%v: Mul by one: got %v, want %v", tc.x, got_4, want_4)
            }
        }
    }
}

let mul_test_cases = ([struct { x: float, y: float, z26_6: float, z52_12: float, s26_6: string, s52_12: string }]) { struct { x: float, y: float, z26_6: float, z52_12: float, s26_6: string, s52_12: string } { x: 0, y: 1.5, z26_6: 0, z52_12: 0, s26_6: "0:00", s52_12: "0:0000" }, struct { x: float, y: float, z26_6: float, z52_12: float, s26_6: string, s52_12: string } { x: +1.25, y: +4, z26_6: +5, z52_12: +5, s26_6: "5:00", s52_12: "5:0000" }, struct { x: float, y: float, z26_6: float, z52_12: float, s26_6: string, s52_12: string } { x: +1.25, y: -4, z26_6: -5, z52_12: -5, s26_6: "-5:00", s52_12: "-5:0000" }, struct { x: float, y: float, z26_6: float, z52_12: float, s26_6: string, s52_12: string } { x: -1.25, y: +4, z26_6: -5, z52_12: -5, s26_6: "-5:00", s52_12: "-5:0000" }, struct { x: float, y: float, z26_6: float, z52_12: float, s26_6: string, s52_12: string } { x: -1.25, y: -4, z26_6: +5, z52_12: +5, s26_6: "5:00", s52_12: "5:0000" }, struct { x: float, y: float, z26_6: float, z52_12: float, s26_6: string, s52_12: string } { x: 1.25, y: 1.5, z26_6: 1.875, z52_12: 1.875, s26_6: "1:56", s52_12: "1:3584" }, struct { x: float, y: float, z26_6: float, z52_12: float, s26_6: string, s52_12: string } { x: 1234.5, y: -8888.875, z26_6: -10973316.1875, z52_12: -10973316.1875, s26_6: "-10973316:12", s52_12: "-10973316:0768" }, struct { x: float, y: float, z26_6: float, z52_12: float, s26_6: string, s52_12: string } { x: 1.515625, y: 1.531250, z26_6: 2.32080078125, z52_12: 2.32080078125, s26_6: "2:21", s52_12: "2:1314" }, struct { x: float, y: float, z26_6: float, z52_12: float, s26_6: string, s52_12: string } { x: 0.500244140625, y: 0.500732421875, z26_6: 0.25, z52_12: 0.2504884600639343, s26_6: "0:16", s52_12: "0:1026" }, struct { x: float, y: float, z26_6: float, z52_12: float, s26_6: string, s52_12: string } { x: 0.015625, y: 0.000244140625, z26_6: 0.0, z52_12: 0.000003814697265625, s26_6: "0:00", s52_12: "0:0000" }, struct { x: float, y: float, z26_6: float, z52_12: float, s26_6: string, s52_12: string } { x: 1.44140625, y: 1.44140625, z26_6: 2.06640625, z52_12: 2.0776519775390625, s26_6: "2:04", s52_12: "2:0318" }, struct { x: float, y: float, z26_6: float, z52_12: float, s26_6: string, s52_12: string } { x: 1.44140625, y: 1.441650390625, z26_6: 2.06640625, z52_12: 2.0780038833618164, s26_6: "2:04", s52_12: "2:0320" } }

export function test_int26_6_mul(t: &testing::T) {
    for tc in mul_test_cases {
        let x = ((tc.x * (1 << 6)) as Int26_6)
        let y = ((tc.y * (1 << 6)) as Int26_6)
        {
            let z = ((x as float) * (y as float)) / (1 << 12)
            if z != tc.z26_6 {
                t.errorf("tc.x=%v, tc.y=%v: z: got %v, want %v", tc.x, tc.y, z, tc.z26_6)
                continue
            }
        }
        {
            let (got, want) = (x.mul(y).string(), tc.s26_6)
            if got != want {
                t.errorf("tc.x=%v: Mul: got %q, want %q", tc.x, got, want)
            }
        }
    }
}

export function test_int52_12_mul(t: &testing::T) {
    for tc in mul_test_cases {
        let x = ((tc.x * (1 << 12)) as Int52_12)
        let y = ((tc.y * (1 << 12)) as Int52_12)
        {
            let z = ((x as float) * (y as float)) / (1 << 24)
            if z != tc.z52_12 {
                t.errorf("tc.x=%v, tc.y=%v: z: got %v, want %v", tc.x, tc.y, z, tc.z52_12)
                continue
            }
        }
        {
            let (got, want) = (x.mul(y).string(), tc.s52_12)
            if got != want {
                t.errorf("tc.x=%v: Mul: got %q, want %q", tc.x, got, want)
            }
        }
    }
}

export function test_int26_6_mul_by_one_minus_iota(t: &testing::T) {
    const TOTAL_BITS = 32
    const FRAC_BITS = 6
    const ONE_MINUS_IOTA = ((1 << FRAC_BITS) as Int26_6) - 1
    const ONE_MINUS_IOTA_F = (ONE_MINUS_IOTA as float) / (1 << FRAC_BITS)
    for neg in ([boolean]) { false, true } {
        {
            let mutable i_1 = (0 as uint)
            while i_1 < TOTAL_BITS {
                let mutable x = ((1 << i_1) as Int26_6)
                if neg {
                    x = -x
                } else if i_1 == (TOTAL_BITS - 1) {
                    i_1 += 1
                    continue
                }
                let mutable want = (0 as Int26_6)
                if ((-1 << FRAC_BITS) < x) and (x < (1 << FRAC_BITS)) {
                    let x_f = (x as float) / (1 << FRAC_BITS)
                    let want_f = x_f * ONE_MINUS_IOTA_F * (1 << FRAC_BITS)
                    want = (math::floor(want_f + 0.5) as Int26_6)
                } else {
                    want = ONE_MINUS_IOTA << (i_1 - FRAC_BITS)
                    if neg {
                        want = -want
                    }
                }
                {
                    let got = x.mul(ONE_MINUS_IOTA)
                    if got != want {
                        t.errorf("neg=%t, i=%d, x=%v, Mul: got %v, want %v", neg, i_1, x, got, want)
                    }
                }
                {
                    let got_1 = x.mul_1(ONE_MINUS_IOTA)
                    if got_1 != want {
                        t.errorf("neg=%t, i=%d, x=%v, mul: got %v, want %v", neg, i_1, x, got_1, want)
                    }
                }
                i_1 += 1
            }
        }
    }
}

export function test_int52_12_mul_by_one_minus_iota(t: &testing::T) {
    const TOTAL_BITS = 64
    const FRAC_BITS = 12
    const ONE_MINUS_IOTA = ((1 << FRAC_BITS) as Int52_12) - 1
    const ONE_MINUS_IOTA_F = (ONE_MINUS_IOTA as float) / (1 << FRAC_BITS)
    for neg in ([boolean]) { false, true } {
        {
            let mutable i_1 = (0 as uint)
            while i_1 < TOTAL_BITS {
                let mutable x = ((1 << i_1) as Int52_12)
                if neg {
                    x = -x
                } else if i_1 == (TOTAL_BITS - 1) {
                    i_1 += 1
                    continue
                }
                let mutable want = (0 as Int52_12)
                if ((-1 << FRAC_BITS) < x) and (x < (1 << FRAC_BITS)) {
                    let x_f = (x as float) / (1 << FRAC_BITS)
                    let want_f = x_f * ONE_MINUS_IOTA_F * (1 << FRAC_BITS)
                    want = (math::floor(want_f + 0.5) as Int52_12)
                } else {
                    want = ONE_MINUS_IOTA << (i_1 - FRAC_BITS)
                    if neg {
                        want = -want
                    }
                }
                {
                    let got = x.mul(ONE_MINUS_IOTA)
                    if got != want {
                        t.errorf("neg=%t, i=%d, x=%v, Mul: got %v, want %v", neg, i_1, x, got, want)
                    }
                }
                i_1 += 1
            }
        }
    }
}

export function test_int26_6_mul_vs_mul(t: &testing::T) {
    let rng = rand::new(rand::new_source(1))
    {
        let mutable i_1 = 0
        while i_1 < 10000 {
            let u = (rng.uint32() as Int26_6)
            let v = (rng.uint32() as Int26_6)
            let mul = u.mul(v)
            let mul_1 = u.mul_1(v)
            if mul != mul_1 {
                t.errorf("u=%#08x, v=%#08x: Mul=%#08x and mul=%#08x differ", (u as uint32), (v as uint32), (mul as uint32), (mul_1 as uint32))
            }
            i_1 += 1
        }
    }
}

export function test_muli32(t: &testing::T) {
    let rng = rand::new(rand::new_source(2))
    {
        let mutable i_1 = 0
        while i_1 < 10000 {
            let u = (rng.uint32() as int32)
            let v = (rng.uint32() as int32)
            let (lo, hi) = muli32(u, v)
            let got = (lo as uint64) | ((hi as uint64) << 32)
            let want = (((u as int64) * (v as int64)) as uint64)
            if got != want {
                t.errorf("u=%#08x, v=%#08x: got %#016x, want %#016x", (u as uint32), (v as uint32), got, want)
            }
            i_1 += 1
        }
    }
}

export function test_mulu32(t: &testing::T) {
    let rng = rand::new(rand::new_source(3))
    {
        let mutable i_1 = 0
        while i_1 < 10000 {
            let u = rng.uint32()
            let v = rng.uint32()
            let (lo, hi) = mulu32(u, v)
            let got = (lo as uint64) | ((hi as uint64) << 32)
            let want = (u as uint64) * (v as uint64)
            if got != want {
                t.errorf("u=%#08x, v=%#08x: got %#016x, want %#016x", u, v, got, want)
            }
            i_1 += 1
        }
    }
}

// mul (with a lower case 'm') is an alternative implementation of Int26_6.Mul
// (with an upper case 'M'). It has the same structure as the Int52_12.Mul
// implementation, but Int26_6.mul is easier to test since Go has built-in
// 64-bit integers.
function (x: Int26_6).mul_1(y: Int26_6) -> Int26_6 {
    const M = 26
    const N = 6
    let (lo, hi) = muli32((x as int32), (y as int32))
    let mutable ret = (((hi << M) | (lo >> N)) as Int26_6)
    ret += (((lo >> (N - 1)) & 1) as Int26_6)
    return ret
}

// muli32 multiplies two int32 values, returning the 64-bit signed integer
// result as two uint32 values.
//
// muli32 isn't used directly by this package, but it has the same structure as
// muli64, and muli32 is easier to test since Go has built-in 64-bit integers.
function muli32(u: int32, v: int32) -> (uint32, uint32) {
    const S = 16
    const MASK = (1 << S) - 1
    let u1 = ((u >> S) as uint32)
    let u0 = ((u & MASK) as uint32)
    let v1 = ((v >> S) as uint32)
    let v0 = ((v & MASK) as uint32)
    let w0 = u0 * v0
    let t = (u1 * v0) + (w0 >> S)
    let mutable w1 = t & MASK
    let w2 = (((t as int32) >> S) as uint32)
    w1 += u0 * v1
    return ((u as uint32) * (v as uint32), (u1 * v1) + w2 + (((w1 as int32) >> S) as uint32))
}

// mulu32 is like muli32, except that it multiplies unsigned instead of signed
// values.
//
// This implementation comes from $GOROOT/src/runtime/softfloat64.go's mullu
// function, which is in turn adapted from Hacker's Delight.
//
// mulu32 (and its corresponding test, TestMulu32) isn't used directly by this
// package. It is provided in this test file as a reference point to compare
// the muli32 (and TestMuli32) implementations against.
function mulu32(u: uint32, v: uint32) -> (uint32, uint32) {
    const S = 16
    const MASK = (1 << S) - 1
    let u0 = u & MASK
    let u1 = u >> S
    let v0 = v & MASK
    let v1 = v >> S
    let w0 = u0 * v0
    let t = (u1 * v0) + (w0 >> S)
    let mutable w1 = t & MASK
    let w2 = t >> S
    w1 += u0 * v1
    return (u * v, (u1 * v1) + w2 + (w1 >> S))
}
