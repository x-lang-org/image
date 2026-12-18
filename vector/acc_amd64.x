// Copyright 2016 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

//x:build !appengine && gc && !noasm

module vector

import "golang.org/x/sys/cpu"

let HAVE_ACCUMULATE_SIMD = cpu::x86.has_sse41

//x:noescape
extern function fixed_accumulate_op_over_simd(dst: [uint8], src: [uint32])

//x:noescape
extern function fixed_accumulate_op_src_simd(dst: [uint8], src: [uint32])

//x:noescape
extern function fixed_accumulate_mask_simd(buf: [uint32])

//x:noescape
extern function floating_accumulate_op_over_simd(dst: [uint8], src: [float32])

//x:noescape
extern function floating_accumulate_op_src_simd(dst: [uint8], src: [float32])

//x:noescape
extern function floating_accumulate_mask_simd(dst: [uint32], src: [float32])
