// Copyright 2016 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

module riff

import bytes
import testing

function encode_u32(u: uint32) -> [byte] {
    return ([byte]) { ((u >> 0) as byte), ((u >> 8) as byte), ((u >> 16) as byte), ((u >> 24) as byte) }
}

export function test_short_chunks(t: &testing::T) {
    for m in ([uint32]) { 0, 8, 15, 200, 300 } {
        for n in ([integer]) { 0, 1, 2, 7 } {
            let mutable s = ("RIFF\x00\x01\x00\x00ABCDabcd" as [byte])
            s = s.extend(encode_u32(m))
            s = s.extend(([byte])::with_length(n))
            let (_, r, err) = new_reader(bytes::new_reader(s))
            if err != nil {
                t.errorf("m=%d, n=%d: NewReader: %v", m, n, err)
                continue
            }
            let (_, _, _, err0) = r.next()
            if (m + 12) > 256 {
                if err0 != err_list_subchunk_too_long {
                    t.errorf("m=%d, n=%d: Next #0: got %v, want %v", m, n, err0, err_list_subchunk_too_long)
                }
                continue
            }
            if err0 != nil {
                t.errorf("m=%d, n=%d: Next #0: %v", m, n, err0)
                continue
            }
            let (_, _, _, err1) = r.next()
            let mutable want = err_short_chunk_data
            if m == 0 {
                want = err_short_chunk_header
            }
            if err1 != want {
                t.errorf("m=%d, n=%d: Next #1: got %v, want %v", m, n, err1, want)
                continue
            }
        }
    }
}
