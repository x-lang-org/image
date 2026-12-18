// Copyright 2019 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

module ccitt

import bytes
import reflect
import testing

function test_encode(t: &testing::T, o: Order) {
    t.helper()
    let values = ([uint32]) { 0, 1, 256, 7, 128, 3, 2560, 2240, 2368, 2048 }
    let dec_table = white_decode_table[..]
    let enc_table_small = white_encode_table2[..]
    let enc_table_big = white_encode_table3[..]
    let bb: bytes::Buffer = bytes::Buffer {}
    let w = &BitWriter { w: &bb, order: o }
    for v in values {
        let mutable enc_table = enc_table_small
        if v < 64 {
        } else if (v & 63) != 0 {
            t.fatalf("writeCode: cannot encode %d: large but not a multiple of 64", v)
        } else {
            enc_table = enc_table_big
            v = (v / 64) - 1
        }
        {
            let err = w.write_code(enc_table[v])
            if err != nil {
                t.fatalf("writeCode: %v", err)
            }
        }
    }
    {
        let err_1 = w.close()
        if err_1 != nil {
            t.fatalf("close: %v", err_1)
        }
    }
    let mutable got = (nil as [uint32])
    let r = &BitReader { r: bytes::new_reader(bb.bytes()), order: o }
    let final_value = values[values.length() - 1]
    loop {
        let (mutable v_1, err_2) = decode(r, dec_table)
        if err_2 != nil {
            t.fatalf("after got=%d: %v", got, err_2)
        }
        got = got.appending(v_1)
        if v_1 == final_value {
            break
        }
    }
    if not reflect::deep_equal(got, values) {
        t.fatalf("\ngot:  %v\nwant: %v", got, values)
    }
}

export function test_encode_lsb(t: &testing::T) {
    test_encode(t, LSB)
}

export function test_encode_msb(t: &testing::T) {
    test_encode(t, MSB)
}
