// Copyright 2011 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

module vp8

let lut_shift = ([uint8; 127]) { 7, 6, 6, 5, 5, 5, 5, 4, 4, 4, 4, 4, 4, 4, 4, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1 }
let lut_range_m1 = ([uint8; 127]) { 127, 127, 191, 127, 159, 191, 223, 127, 143, 159, 175, 191, 207, 223, 239, 127, 135, 143, 151, 159, 167, 175, 183, 191, 199, 207, 215, 223, 231, 239, 247, 127, 131, 135, 139, 143, 147, 151, 155, 159, 163, 167, 171, 175, 179, 183, 187, 191, 195, 199, 203, 207, 211, 215, 219, 223, 227, 231, 235, 239, 243, 247, 251, 127, 129, 131, 133, 135, 137, 139, 141, 143, 145, 147, 149, 151, 153, 155, 157, 159, 161, 163, 165, 167, 169, 171, 173, 175, 177, 179, 181, 183, 185, 187, 189, 191, 193, 195, 197, 199, 201, 203, 205, 207, 209, 211, 213, 215, 217, 219, 221, 223, 225, 227, 229, 231, 233, 235, 237, 239, 241, 243, 245, 247, 249, 251, 253 }

// uniformProb represents a 50% probability that the next bit is 0.
const UNIFORM_PROB = 128

// partition holds arithmetic-coded bits.
struct Partition {
    buf: [byte],
    r: integer,
    range_m1: uint32,
    bits: uint32,
    n_bits: uint8,
    unexpected_eof: boolean,
}

// init initializes the partition.
function (mutable p: &Partition).init_1(buf: [byte]) {
    p.buf = buf
    p.r = 0
    p.range_m1 = 254
    p.bits = 0
    p.n_bits = 0
    p.unexpected_eof = false
}

// readBit returns the next bit.
function (mutable p: &Partition).read_bit(prob: uint8) -> boolean {
    if p.n_bits < 8 {
        if p.r >= p.buf.length() {
            p.unexpected_eof = true
            return false
        }
        let x = (p.buf[p.r] as uint32)
        p.bits |= x << (8 - p.n_bits)
        p.r += 1
        p.n_bits += 8
    }
    let split = ((p.range_m1 * (prob as uint32)) >> 8) + 1
    let bit = p.bits >= (split << 8)
    if bit {
        p.range_m1 -= split
        p.bits -= split << 8
    } else {
        p.range_m1 = split - 1
    }
    if p.range_m1 < 127 {
        let shift = lut_shift[p.range_m1]
        p.range_m1 = (lut_range_m1[p.range_m1] as uint32)
        p.bits <<= shift
        p.n_bits -= shift
    }
    return bit
}

// readUint returns the next n-bit unsigned integer.
function (p: &Partition).read_uint(prob: uint8, mutable n: uint8) -> uint32 {
    let mutable u: uint32 = 0
    while n > 0 {
        n -= 1
        if p.read_bit(prob) {
            u |= 1 << n
        }
    }
    return u
}

// readInt returns the next n-bit signed integer.
function (p: &Partition).read_int(prob: uint8, n: uint8) -> int32 {
    let u = p.read_uint(prob, n)
    let b = p.read_bit(prob)
    if b {
        return -(u as int32)
    }
    return (u as int32)
}

// readOptionalInt returns the next n-bit signed integer in an encoding
// where the likely result is zero.
function (p: &Partition).read_optional_int(prob: uint8, n: uint8) -> int32 {
    if not p.read_bit(prob) {
        return 0
    }
    return p.read_int(prob, n)
}
