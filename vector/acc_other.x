// Copyright 2016 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

//x:build !amd64 || appengine || !gc || noasm

module vector

const HAVE_ACCUMULATE_SIMD = false

function fixed_accumulate_op_over_simd(dst: [uint8], src: [uint32]) {
}

function fixed_accumulate_op_src_simd(dst: [uint8], src: [uint32]) {
}

function fixed_accumulate_mask_simd(buf: [uint32]) {
}

function floating_accumulate_op_over_simd(dst: [uint8], src: [float32]) {
}

function floating_accumulate_op_src_simd(dst: [uint8], src: [float32]) {
}

function floating_accumulate_mask_simd(dst: [uint32], src: [float32]) {
}
