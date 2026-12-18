// Copyright 2019 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

module ccitt

import bytes
import fmt
import image
import image.png
import io
import io.ioutil
import math.rand
import os
import path.filepath
import reflect
import strings
import testing
import unsafe

function compare_images(t: &testing::T, img0: image::Image, img1: image::Image) {
    t.helper()
    let b0 = img0.bounds()
    let b1 = img1.bounds()
    if b0 != b1 {
        t.fatalf("bounds differ: %v vs %v", b0, b1)
    }
    {
        let mutable y = b0.min.y
        while y < b0.max.y {
            {
                let mutable x = b0.min.x
                while x < b0.max.x {
                    let c0 = img0.at(x, y)
                    let c1 = img1.at(x, y)
                    if c0 != c1 {
                        t.fatalf("pixel at (%d, %d) differs: %v vs %v", x, y, c0, c1)
                    }
                    x += 1
                }
            }
            y += 1
        }
    }
}

function decode_png(file_name: string) -> (image::Image, Error) {
    let (f, err) = os::open(file_name)
    if err != nil {
        return (nil, err)
    }
    defer f.close()
    return png::decode(f)
}

// simpleHB is a simple implementation of highBits.
function simple_hb(mutable dst: [byte], src: [byte], invert: boolean) -> (integer, integer) {
    let mutable d: integer = 0
    _ = d
    let mutable s: integer = 0
    _ = s
    while d < dst.length() {
        let mutable num_to_pack = src.length() - s
        if num_to_pack <= 0 {
            break
        } else if num_to_pack > 8 {
            num_to_pack = 8
        }
        let mutable byte_value = (0 as byte)
        if invert {
            byte_value = 0xFF >> (num_to_pack as uint)
        }
        {
            let mutable n = 0
            while n < num_to_pack {
                byte_value |= (src[s] & 0x80) >> (n as uint)
                s += 1
                n += 1
            }
        }
        dst[d] = byte_value
        d += 1
    }
    return (d, s)
}

export function test_high_bits(t: &testing::T) {
    let rng = rand::new(rand::new_source(1))
    let mutable dst0 = ([byte])::with_length(3)
    let mutable dst1 = ([byte])::with_length(3)
    let mutable src = ([byte])::with_length(20)
    {
        let mutable r = 0
        while r < 1000 {
            let num_dst = rng.intn(dst0.length() + 1)
            let random_byte = (rng.intn(256) as byte)
            {
                let mutable i = 0
                while i < num_dst {
                    dst0[i] = random_byte
                    dst1[i] = random_byte
                    i += 1
                }
            }
            let num_src = rng.intn(src.length() + 1)
            {
                let mutable i_1 = 0
                while i_1 < num_src {
                    src[i_1] = (rng.intn(256) as byte)
                    i_1 += 1
                }
            }
            let invert = rng.intn(2) == 0
            let (d0, s0) = high_bits(dst0[..<num_dst], src[..<num_src], invert)
            let (d1, s1) = simple_hb(dst1[..<num_dst], src[..<num_src], invert)
            if (d0 != d1) or (s0 != s1) or not bytes::equal(dst0[..<num_dst], dst1[..<num_dst]) {
                let mutable src_high_bits = ([byte])::with_length(num_src)
                for i_2 in 0..<src_high_bits.length() {
                    src_high_bits[i_2] = src[i_2] >> 7
                }
                t.fatalf("r=%d, numDst=%d, numSrc=%d, invert=%t:\nsrcHighBits=%d\n" + "got  d=%d, s=%d, bytes=[% 02X]\n" + "want d=%d, s=%d, bytes=[% 02X]", r, num_dst, num_src, invert, src_high_bits, d0, s0, dst0[..<num_dst], d1, s1, dst1[..<num_dst])
            }
            r += 1
        }
    }
}

export function benchmark_high_bits(b: &testing::B) {
    let rng = rand::new(rand::new_source(1))
    let dst = ([byte])::with_length(1024)
    let mutable src = ([byte])::with_length(7777)
    for i in 0..<src.length() {
        src[i] = (rng.intn(256) as uint8)
    }
    b.reset_timer()
    {
        let mutable n = 0
        while n < b.n {
            high_bits(dst, src, false)
            high_bits(dst, src, true)
            n += 1
        }
    }
}

export function test_max_code_length(t: &testing::T) {
    let br = BitReader {}
    let mutable size = unsafe::sizeof(br.bits)
    size *= 8
    if size < NEXT_BIT_MAX_N_BITS {
        t.fatalf("size: got %d, want >= %d", size, NEXT_BIT_MAX_N_BITS)
    }
    {
        let want = size - NEXT_BIT_MAX_N_BITS
        if MAX_CODE_LENGTH > want {
            t.fatalf("maxCodeLength: got %d, want <= %d", MAX_CODE_LENGTH, want)
        }
    }
    if MAX_CODE_LENGTH > 32 {
        t.fatalf("maxCodeLength: got %d, want <= %d", MAX_CODE_LENGTH, 32)
    }
}

function test_decode_table(t: &testing::T, decode_table: [[int16; 2]], codes: [Code], values: [uint32]) {
    let mutable m = ({uint32: string})::new()
    for code in codes {
        m[code.val] = code.str
    }
    let mutable enc = (nil as [byte])
    let mutable bits = (0 as uint8)
    let mutable n_bits = (0 as uint32)
    for v in values {
        let code_1 = m[v]
        if code_1 == "" {
            panic("unmapped code")
        }
        for c in code_1 {
            bits |= ((c & 1) as uint8) << (7 - n_bits)
            n_bits += 1
            if n_bits == 8 {
                enc = enc.appending(bits)
                bits = 0
                n_bits = 0
                continue
            }
        }
    }
    if n_bits > 0 {
        enc = enc.appending(bits)
    }
    let mutable got = (nil as [uint32])
    let r = &BitReader { r: bytes::new_reader(enc), order: MSB }
    let final_value = values[values.length() - 1]
    loop {
        let (v_1, err) = decode(r, decode_table)
        if err != nil {
            t.fatalf("after got=%d: %v", got, err)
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

export function test_mode_decode_table(t: &testing::T) {
    test_decode_table(t, mode_decode_table[..], mode_codes, ([uint32]) { MODE_PASS, MODE_V0, MODE_V0, MODE_VL1, MODE_VR3, MODE_VL2, MODE_EXT, MODE_VL1, MODE_H, MODE_VL1, MODE_VL1, MODE_VL3 })
}

export function test_white_decode_table(t: &testing::T) {
    test_decode_table(t, white_decode_table[..], white_codes, ([uint32]) { 0, 1, 256, 7, 128, 3, 2560 })
}

export function test_black_decode_table(t: &testing::T) {
    test_decode_table(t, black_decode_table[..], black_codes, ([uint32]) { 63, 64, 63, 64, 64, 63, 22, 1088, 2048, 7, 6, 5, 4, 3, 2, 1, 0 })
}

export function test_decode_invalid_code(t: &testing::T) {
    let src = ([byte]) { 0x05, 0xD8 }
    let decode_table = mode_decode_table[..]
    let r = &BitReader { r: bytes::new_reader(src) }
    {
        let (v, err) = decode(r, decode_table)
        if (v != 2) or (err != nil) {
            t.fatalf("decode #0: got (%v, %v), want (2, nil)", v, err)
        }
    }
    {
        let (v_1, err_1) = decode(r, decode_table)
        if (v_1 != 6) or (err_1 != nil) {
            t.fatalf("decode #0: got (%v, %v), want (6, nil)", v_1, err_1)
        }
    }
    {
        let (v_2, err_2) = decode(r, decode_table)
        if (v_2 != 0) or (err_2 != err_invalid_code) {
            t.fatalf("decode #0: got (%v, %v), want (0, %v)", v_2, err_2, err_invalid_code)
        }
    }
    let mutable remaining = (nil as [byte])
    loop {
        let (bit, err_3) = r.next_bit()
        if err_3 == io::eof {
            break
        } else if err_3 != nil {
            t.fatalf("nextBit: %v", err_3)
        }
        remaining = remaining.appending((('0' + bit) as uint8))
    }
    {
        let (got, want) = ((remaining as string), "000000011011")
        if got != want {
            t.fatalf("remaining bits: got %q, want %q", got, want)
        }
    }
}

function test_read_1(t: &testing::T, file_name: string, sf: SubFormat, align: boolean, invert: boolean, truncated: boolean) {
    t.helper()
    const WIDTH = 153
    const HEIGHT = 55
    let opts = &Options { align: align, invert: invert }
    let mutable got = ""
    {
        let (f, mutable err) = os::open(file_name)
        if err != nil {
            t.fatalf("Open: %v", err)
        }
        defer f.close()
        let (got_bytes, _tmp) = ioutil::read_all(new_reader(f, MSB, sf, WIDTH, HEIGHT, opts))
        err = _tmp
        if err != nil {
            t.fatalf("ReadAll: %v", err)
        }
        got = (got_bytes as string)
    }
    let mutable want = ""
    {
        let (img, mutable err_1) = decode_png("testdata/bw-gopher.png")
        if err_1 != nil {
            t.fatalf("decodePNG: %v", err_1)
        }
        let (gray, ok) = try_as<&image::Gray>(img)
        if not ok {
            t.fatalf("decodePNG: got %T, want *image.Gray", img)
        }
        let bounds = gray.bounds()
        {
            let w = bounds.dx()
            if w != WIDTH {
                t.fatalf("width: got %d, want %d", w, WIDTH)
            }
        }
        {
            let h = bounds.dy()
            if h != HEIGHT {
                t.fatalf("height: got %d, want %d", h, HEIGHT)
            }
        }
        let extended = ([byte])::with_length((WIDTH + 7) & ~(7 as integer))
        let mutable want_bytes = (nil as [byte])
        {
            let mutable y = bounds.min.y
            while y < bounds.max.y {
                let mutable row_pix = gray.pix[(y - bounds.min.y) * gray.stride..]
                row_pix = row_pix[..<WIDTH]
                extended.copy_from(row_pix)
                let mutable byte_value = (0 as uint8)
                for (x, pixel) in extended {
                    byte_value |= (pixel & 0x80) >> ((x & 7) as uint)
                    if (x & 7) == 7 {
                        want_bytes = want_bytes.appending(byte_value)
                        byte_value = 0
                    }
                }
                y += 1
            }
        }
        want = (want_bytes as string)
    }
    {
        let n = want.length()
        if n != (20 * HEIGHT) {
            t.fatalf("len(want): got %d, want %d", n, 20 * HEIGHT)
        }
    }
    let format = function(mutable s: string) -> string {
        let mutable b = (nil as [byte])
        {
            let mutable row = 0
            while s.length() >= 20 {
                b = b.extend(fmt::sprintf("row%02d: %02X\n", row, s[..<20]))
                s = s[20..]
                row += 1
            }
        }
        if s.length() > 0 {
            b = b.extend(fmt::sprintf("%02X\n", s))
        }
        return (b as string)
    }
    if got != want {
        t.fatalf("got:\n%s\nwant:\n%s", format(got), format(want))
    }
    if not truncated {
        let (f_1, mutable err_2) = os::open(file_name)
        if err_2 != nil {
            t.fatalf("Open: %v", err_2)
        }
        defer f_1.close()
        let (adh_bytes, _tmp_1) = ioutil::read_all(new_reader(f_1, MSB, sf, WIDTH, AUTO_DETECT_HEIGHT, opts))
        err_2 = _tmp_1
        if err_2 != nil {
            t.fatalf("ReadAll: %v", err_2)
        }
        {
            let mutable s_1 = (adh_bytes as string)
            if s_1 != want {
                t.fatalf("AutoDetectHeight produced different output.\n" + "height=%d:\n%s\nheight=%d:\n%s", AUTO_DETECT_HEIGHT, format(s_1), HEIGHT, format(want))
            }
        }
    }
}

export function test_read(t: &testing::T) {
    for file_name in ([string]) { "testdata/bw-gopher.ccitt_group3", "testdata/bw-gopher-aligned.ccitt_group3", "testdata/bw-gopher-inverted.ccitt_group3", "testdata/bw-gopher-inverted-aligned.ccitt_group3", "testdata/bw-gopher.ccitt_group4", "testdata/bw-gopher-aligned.ccitt_group4", "testdata/bw-gopher-inverted.ccitt_group4", "testdata/bw-gopher-inverted-aligned.ccitt_group4", "testdata/bw-gopher-truncated0.ccitt_group3", "testdata/bw-gopher-truncated0.ccitt_group4", "testdata/bw-gopher-truncated1.ccitt_group3", "testdata/bw-gopher-truncated1.ccitt_group4" } {
        let mutable sub_format = GROUP3
        if strings::has_suffix(file_name, "group4") {
            sub_format = GROUP4
        }
        let align = strings::contains(file_name, "aligned")
        let invert = strings::contains(file_name, "inverted")
        let truncated = strings::contains(file_name, "truncated")
        test_read_1(t, file_name, sub_format, align, invert, truncated)
    }
}

export function test_decode_into_gray(t: &testing::T) {
    for tt in ([struct { file_name: string, sf: SubFormat, w: integer, h: integer }]) { struct { file_name: string, sf: SubFormat, w: integer, h: integer } { file_name: "testdata/bw-gopher.ccitt_group3", sf: GROUP3, w: 153, h: 55 }, struct { file_name: string, sf: SubFormat, w: integer, h: integer } { file_name: "testdata/bw-gopher.ccitt_group4", sf: GROUP4, w: 153, h: 55 }, struct { file_name: string, sf: SubFormat, w: integer, h: integer } { file_name: "testdata/bw-gopher-truncated0.ccitt_group3", sf: GROUP3, w: 153, h: 55 }, struct { file_name: string, sf: SubFormat, w: integer, h: integer } { file_name: "testdata/bw-gopher-truncated0.ccitt_group4", sf: GROUP4, w: 153, h: 55 }, struct { file_name: string, sf: SubFormat, w: integer, h: integer } { file_name: "testdata/bw-gopher-truncated1.ccitt_group3", sf: GROUP3, w: 153, h: 55 }, struct { file_name: string, sf: SubFormat, w: integer, h: integer } { file_name: "testdata/bw-gopher-truncated1.ccitt_group4", sf: GROUP4, w: 153, h: 55 } } {
        t.run(tt.file_name, function(t_1: &testing::T) {
            test_decode_into_gray_1(t_1, tt.file_name, MSB, tt.sf, tt.w, tt.h, nil)
        })
    }
}

function test_decode_into_gray_1(t: &testing::T, file_name: string, order: Order, sf: SubFormat, width: integer, height: integer, opts: &Options) {
    t.helper()
    let (f, mutable err) = os::open(filepath::from_slash(file_name))
    if err != nil {
        t.fatalf("Open: %v", err)
    }
    defer f.close()
    let got = image::new_gray(image::rect(0, 0, width, height))
    {
        let mutable err_1 = decode_into_gray(got, f, order, sf, opts)
        if err_1 != nil {
            t.fatalf("DecodeIntoGray: %v", err_1)
        }
    }
    let (want, _tmp) = decode_png("testdata/bw-gopher.png")
    err = _tmp
    if err != nil {
        t.fatal(err)
    }
    compare_images(t, got, want)
}
