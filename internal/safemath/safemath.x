// Copyright 2026 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

// Package safemath contains overflow-safe math functions.

module safemath

import math.bits

// Mul3 returns (x * y * z), unless at least one argument is negative or if the
// computation overflows the int type.
export function mul3(x: integer, y: integer, z: integer) -> (integer, boolean) {
    if (x < 0) or (y < 0) or (z < 0) {
        return (-1, false)
    }
    let (mutable hi, mutable lo) = bits::mul64((x as uint64), (y as uint64))
    if hi != 0 {
        return (-1, false)
    }
    (hi, lo) = bits::mul64(lo, (z as uint64))
    if hi != 0 {
        return (-1, false)
    }
    let a = (lo as integer)
    if (a < 0) or ((a as uint64) != lo) {
        return (-1, false)
    }
    return (a, true)
}
