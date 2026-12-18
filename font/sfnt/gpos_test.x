// Copyright 2026 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

module sfnt_test

import encoding.binary
import fmt
import testing
import "golang.org/x/image/font"
import "golang.org/x/image/font/gofont/goregular"
import "golang.org/x/image/font/sfnt"
import "golang.org/x/image/math/fixed"

function make_font_with_gpos_subtable(subtable_data: [byte]) -> ([byte], Error) {
    let gpos_header = ([byte]) { 0x00, 0x01, 0x00, 0x00, 0x00, 0x0a, 0x00, 0x1e, 0x00, 0x2c, 0x00, 0x01, 0x44, 0x46, 0x4c, 0x54, 0x00, 0x08, 0x00, 0x04, 0x00, 0x00, 0x00, 0x00, 0xff, 0xff, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01, 0x6b, 0x65, 0x72, 0x6e, 0x00, 0x08, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01, 0x00, 0x04, 0x00, 0x02, 0x00, 0x00, 0x00, 0x01, 0x00, 0x08 }
    let gpos_data = gpos_header.extend(subtable_data)
    let base = goregular::ttf
    if base.length() < 236 {
        return (nil, fmt::errorf("base font too small"))
    }
    let num_tables = binary::big_endian.uint16(base[4..<6])
    if num_tables != 14 {
        return (nil, fmt::errorf("expected 14 tables, got %d", num_tables))
    }
    let gpos_offset = (base.length() + 16 + 3) & ~(3 as integer)
    let padding = gpos_offset - (base.length() + 16)
    let mutable new_font = ([byte])::with_length(gpos_offset + gpos_data.length())
    new_font[0..<12].copy_from(base[0..<12])
    binary::big_endian.put_uint16(new_font[4..<6], 15)
    binary::big_endian.put_uint16(new_font[6..<8], 128)
    binary::big_endian.put_uint16(new_font[8..<10], 3)
    binary::big_endian.put_uint16(new_font[10..<12], 112)
    binary::big_endian.put_uint32(new_font[12..<16], 0x47504f53)
    binary::big_endian.put_uint32(new_font[16..<20], 0)
    binary::big_endian.put_uint32(new_font[20..<24], (gpos_offset as uint32))
    binary::big_endian.put_uint32(new_font[24..<28], (gpos_data.length() as uint32))
    for i in 0..<14 {
        let orig_record_offset = 12 + (i * 16)
        let new_record_offset = 28 + (i * 16)
        new_font[new_record_offset..<new_record_offset + 16].copy_from(base[orig_record_offset..<orig_record_offset + 16])
        let orig_offset = binary::big_endian.uint32(base[orig_record_offset + 8..<orig_record_offset + 12])
        binary::big_endian.put_uint32(new_font[new_record_offset + 8..<new_record_offset + 12], orig_offset + 16)
    }
    new_font[252..].copy_from(base[236..])
    for i_1 in 0..<padding {
        new_font[(gpos_offset - padding) + i_1] = 0
    }
    new_font[gpos_offset..].copy_from(gpos_data)
    return (new_font, nil)
}

export function test_gpos_format_errors(t: &testing::T) {
    for test in ([struct { desc: string, subtable: [byte] }]) { struct { desc: string, subtable: [byte] } { desc: "PairPos format 1", subtable: ([byte]) { 0x00, 0x01, 0x00, 0x0e, 0x00, 0x04, 0x00, 0x00, 0x00, 0x02, 0x00, 0x16, 0x00, 0x18, 0x00, 0x01, 0x00, 0x02, 0x00, 0x00, 0x00, 0x01, 0x03, 0xe8, 0x00, 0x00 } }, struct { desc: string, subtable: [byte] } { desc: "PairPos format 2", subtable: ([byte]) { 0x00, 0x02, 0x00, 0x18, 0x00, 0x04, 0x00, 0x00, 0x00, 0x22, 0x00, 0x2a, 0x00, 0x02, 0x00, 0x02, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x01, 0x00, 0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01, 0x03, 0xe7, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01, 0x03, 0xe7 } } } {
        let (font_data, mutable err) = make_font_with_gpos_subtable(test.subtable)
        if err != nil {
            t.fatalf("failed to construct font: %v", err)
        }
        let (f, _tmp) = sfnt::parse(font_data)
        err = _tmp
        if err != nil {
            t.fatalf("failed to parse font: %v", err)
        }
        (_, err) = f.kern(nil, 0, 0, fixed::i(20), font::HINTING_NONE)
        if err == nil {
            t.fatalf("f.Kern(nil, 0, 0, fixed.I(20), font.HintingNone): succeeded, want error")
        }
    }
}
