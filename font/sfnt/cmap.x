// Copyright 2017 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

module sfnt

import "golang.org/x/text/encoding/charmap"

// Platform IDs and Platform Specific IDs as per
// https://www.microsoft.com/typography/otspec/name.htm
const PID_UNICODE = 0
const PID_MACINTOSH = 1
const PID_WINDOWS = 3
const PSID_UNICODE2_BMP_ONLY = 3
const PSID_UNICODE2_FULL_REPERTOIRE = 4
const PSID_MACINTOSH_ROMAN = 0
const PSID_WINDOWS_SYMBOL = 0
const PSID_WINDOWS_UCS2 = 1
const PSID_WINDOWS_UCS4 = 10

// platformEncodingWidth returns the number of bytes per character assumed by
// the given Platform ID and Platform Specific ID.
//
// Very old fonts, from before Unicode was widely adopted, assume only 1 byte
// per character: a character map.
//
// Old fonts, from when Unicode meant the Basic Multilingual Plane (BMP),
// assume that 2 bytes per character is sufficient.
//
// Recent fonts naturally support the full range of Unicode code points, which
// can take up to 4 bytes per character. Such fonts might still choose one of
// the legacy encodings if e.g. their repertoire is limited to the BMP, for
// greater compatibility with older software, or because the resultant file
// size can be smaller.
function platform_encoding_width(pid: uint16, psid: uint16) -> integer {
    when pid is {
        PID_UNICODE => {
            when psid is {
                PSID_UNICODE2_BMP_ONLY => {
                    return 2
                }
                PSID_UNICODE2_FULL_REPERTOIRE => {
                    return 4
                }
            }
        }
        PID_MACINTOSH => {
            when psid is {
                PSID_MACINTOSH_ROMAN => {
                    return 1
                }
            }
        }
        PID_WINDOWS => {
            when psid is {
                PSID_WINDOWS_SYMBOL => {
                    return 2
                }
                PSID_WINDOWS_UCS2 => {
                    return 2
                }
                PSID_WINDOWS_UCS4 => {
                    return 4
                }
            }
        }
    }
    return 0
}

let mutable supported_cmap_format = function(format: uint16, pid_1: uint16, psid_1: uint16) -> boolean {
    when format is {
        0 => {
            return (pid_1 == PID_MACINTOSH) and (psid_1 == PSID_MACINTOSH_ROMAN)
        }
        4 => {
            return true
        }
        6 => {
            return true
        }
        12 => {
            return true
        }
    }
    return false
}

function (f: &Font).make_cached_glyph_index(buf: [byte], offset: uint32, length: uint32, format: uint16) -> ([byte], GlyphIndexFunc, Error) {
    when format is {
        0 => {
            return f.make_cached_glyph_index_format0(buf, offset, length)
        }
        4 => {
            return f.make_cached_glyph_index_format4(buf, offset, length)
        }
        6 => {
            return f.make_cached_glyph_index_format6(buf, offset, length)
        }
        12 => {
            return f.make_cached_glyph_index_format12(buf, offset, length)
        }
    }
    panic("unreachable")
}

function (f: &Font).make_cached_glyph_index_format0(mutable buf: [byte], offset: uint32, length: uint32) -> ([byte], GlyphIndexFunc, Error) {
    if (length != (6 + 256)) or ((offset + length) > f.cmap.length) {
        return (nil, nil, err_invalid_cmap_table)
    }
    let mutable err: Error = nil
    (buf, err) = f.src.view(buf, ((f.cmap.offset + offset) as integer), (length as integer))
    if err != nil {
        return (nil, nil, err)
    }
    let table: [byte; 256] = ([byte; 256])::zero()
    table[..].copy_from(buf[6..])
    return (buf, function(f_1: &Font, b: &Buffer, r: character) -> (GlyphIndex, Error) {
        let (x, ok) = charmap::macintosh.encode_rune(r)
        if not ok {
            return (0, nil)
        }
        return ((table[x] as GlyphIndex), nil)
    }, nil)
}

function (f: &Font).make_cached_glyph_index_format4(mutable buf: [byte], mutable offset: uint32, length: uint32) -> ([byte], GlyphIndexFunc, Error) {
    const HEADER_SIZE = 14
    if (offset + HEADER_SIZE) > f.cmap.length {
        return (nil, nil, err_invalid_cmap_table)
    }
    let mutable err: Error = nil
    (buf, err) = f.src.view(buf, ((f.cmap.offset + offset) as integer), HEADER_SIZE)
    if err != nil {
        return (nil, nil, err)
    }
    offset += HEADER_SIZE
    let mutable seg_count = u16(buf[6..])
    if (seg_count & 1) != 0 {
        return (nil, nil, err_invalid_cmap_table)
    }
    seg_count /= 2
    if seg_count > MAX_CMAP_SEGMENTS {
        return (nil, nil, err_unsupported_number_of_cmap_segments)
    }
    let e_length = (8 * (seg_count as uint32)) + 2
    if (offset + e_length) > f.cmap.length {
        return (nil, nil, err_invalid_cmap_table)
    }
    (buf, err) = f.src.view(buf, ((f.cmap.offset + offset) as integer), (e_length as integer))
    if err != nil {
        return (nil, nil, err)
    }
    offset += e_length
    let mutable entries = ([CmapEntry16])::with_length(seg_count)
    for i in 0..<entries.length() {
        entries[i] = CmapEntry16 { end: u16(buf[(0 * entries.length()) + 0 + (2 * i)..]), start: u16(buf[(2 * entries.length()) + 2 + (2 * i)..]), delta: u16(buf[(4 * entries.length()) + 2 + (2 * i)..]), offset: u16(buf[(6 * entries.length()) + 2 + (2 * i)..]) }
    }
    let indexes_base = f.cmap.offset + offset
    let indexes_length = f.cmap.length - offset
    return (buf, function(f_1: &Font, mutable b: &Buffer, r: character) -> (GlyphIndex, Error) {
        if (r as uint32) > 0xffff {
            return (0, nil)
        }
        let c = (r as uint16)
        {
            let (mutable i_1, mutable j) = (0, entries.length())
            while i_1 < j {
                let h = i_1 + ((j - i_1) / 2)
                let entry = &entries[h]
                if c < entry.start {
                    j = h
                } else if entry.end < c {
                    i_1 = h + 1
                } else if entry.offset == 0 {
                    return (((c + entry.delta) as GlyphIndex), nil)
                } else {
                    let offset_1 = (entry.offset as uint32) + (2 * (((h - entries.length()) + ((c - entry.start) as integer)) as uint32))
                    if (offset_1 > indexes_length) or ((offset_1 + 2) > indexes_length) {
                        return (0, err_invalid_cmap_table)
                    }
                    if b == nil {
                        b = &Buffer {}
                    }
                    let (x, err_1) = b.view(&f_1.src, ((indexes_base + offset_1) as integer), 2)
                    if err_1 != nil {
                        return (0, err_1)
                    }
                    return ((u16(x) as GlyphIndex), nil)
                }
            }
        }
        return (0, nil)
    }, nil)
}

function (f: &Font).make_cached_glyph_index_format6(mutable buf: [byte], mutable offset: uint32, length: uint32) -> ([byte], GlyphIndexFunc, Error) {
    const HEADER_SIZE = 10
    if (offset + HEADER_SIZE) > f.cmap.length {
        return (nil, nil, err_invalid_cmap_table)
    }
    let mutable err: Error = nil
    (buf, err) = f.src.view(buf, ((f.cmap.offset + offset) as integer), HEADER_SIZE)
    if err != nil {
        return (nil, nil, err)
    }
    offset += HEADER_SIZE
    let first_code = u16(buf[6..])
    let entry_count = u16(buf[8..])
    let e_length = 2 * (entry_count as uint32)
    if (offset + e_length) > f.cmap.length {
        return (nil, nil, err_invalid_cmap_table)
    }
    if entry_count != 0 {
        (buf, err) = f.src.view(buf, ((f.cmap.offset + offset) as integer), (e_length as integer))
        if err != nil {
            return (nil, nil, err)
        }
        offset += e_length
    }
    let mutable entries = ([uint16])::with_length(entry_count)
    for i in 0..<entries.length() {
        entries[i] = u16(buf[2 * i..])
    }
    return (buf, function(f_1: &Font, b: &Buffer, r: character) -> (GlyphIndex, Error) {
        if (r as uint16) < first_code {
            return (0, nil)
        }
        let c = (((r as uint16) - first_code) as integer)
        if c >= entries.length() {
            return (0, nil)
        }
        return ((entries[c] as GlyphIndex), nil)
    }, nil)
}

function (f: &Font).make_cached_glyph_index_format12(mutable buf: [byte], mutable offset: uint32, _: uint32) -> ([byte], GlyphIndexFunc, Error) {
    const HEADER_SIZE = 16
    if (offset + HEADER_SIZE) > f.cmap.length {
        return (nil, nil, err_invalid_cmap_table)
    }
    let mutable err: Error = nil
    (buf, err) = f.src.view(buf, ((f.cmap.offset + offset) as integer), HEADER_SIZE)
    if err != nil {
        return (nil, nil, err)
    }
    let length = u32(buf[4..])
    if (f.cmap.length < offset) or (length > (f.cmap.length - offset)) {
        return (nil, nil, err_invalid_cmap_table)
    }
    offset += HEADER_SIZE
    let num_groups = u32(buf[12..])
    if num_groups > MAX_CMAP_SEGMENTS {
        return (nil, nil, err_unsupported_number_of_cmap_segments)
    }
    let e_length = 12 * num_groups
    if (HEADER_SIZE + e_length) != length {
        return (nil, nil, err_invalid_cmap_table)
    }
    (buf, err) = f.src.view(buf, ((f.cmap.offset + offset) as integer), (e_length as integer))
    if err != nil {
        return (nil, nil, err)
    }
    offset += e_length
    let mutable entries = ([CmapEntry32])::with_length(num_groups)
    for i in 0..<entries.length() {
        entries[i] = CmapEntry32 { start: u32(buf[0 + (12 * i)..]), end: u32(buf[4 + (12 * i)..]), delta: u32(buf[8 + (12 * i)..]) }
    }
    return (buf, function(f_1: &Font, b: &Buffer, r: character) -> (GlyphIndex, Error) {
        let c = (r as uint32)
        {
            let (mutable i_1, mutable j) = (0, entries.length())
            while i_1 < j {
                let h = i_1 + ((j - i_1) / 2)
                let entry = &entries[h]
                if c < entry.start {
                    j = h
                } else if entry.end < c {
                    i_1 = h + 1
                } else {
                    return ((((c - entry.start) + entry.delta) as GlyphIndex), nil)
                }
            }
        }
        return (0, nil)
    }, nil)
}

struct CmapEntry16 {
    end: uint16,
    start: uint16,
    delta: uint16,
    offset: uint16,
}

struct CmapEntry32 {
    start: uint32,
    end: uint32,
    delta: uint32,
}
