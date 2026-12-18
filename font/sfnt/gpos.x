// Copyright 2019 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

module sfnt

import sort

const HEX_SCRIPT_LATN = (0x6c61746e as uint32)
const HEX_SCRIPT_DFLT = (0x44464c54 as uint32)
const HEX_FEATURE_KERN = (0x6b65726e as uint32)

// kernFunc returns the unscaled kerning value for kerning pair a+b.
// Returns ErrNotFound if no kerning is specified for this pair.
type KernFunc = (a: GlyphIndex, b: GlyphIndex) -> (int16, Error)

function (f: &Font).parse_gpos_kern(mutable buf: [byte]) -> ([byte], [KernFunc], Error) {
    if f.gpos.length == 0 {
        return (buf, nil, nil)
    }
    const HEADER_SIZE = 10
    if f.gpos.length < HEADER_SIZE {
        return (buf, nil, err_invalid_gpos_table)
    }
    let (_tmp, mutable err) = f.src.view(buf, (f.gpos.offset as integer), HEADER_SIZE)
    buf = _tmp
    if err != nil {
        return (buf, nil, err)
    }
    if (u16(buf) != 1) or (u16(buf[2..]) > 1) {
        return (buf, nil, err_unsupported_gpos_table)
    }
    let script_list_offset = u16(buf[4..])
    let feature_list_offset = u16(buf[6..])
    let lookup_list_offset = u16(buf[8..])
    let (_tmp_1, mutable feature_idxs, _tmp_2) = f.parse_gpos_script_features(buf, (f.gpos.offset as integer) + (script_list_offset as integer), HEX_SCRIPT_LATN)
    buf = _tmp_1
    err = _tmp_2
    if err != nil {
        return (buf, nil, err)
    }
    if feature_idxs.length() == 0 {
        (buf, feature_idxs, err) = f.parse_gpos_script_features(buf, (f.gpos.offset as integer) + (script_list_offset as integer), HEX_SCRIPT_DFLT)
        if err != nil {
            return (buf, nil, err)
        }
        if feature_idxs.length() == 0 {
            return (buf, nil, nil)
        }
    }
    let (_tmp_3, lookup_idx, _tmp_4) = f.parse_gpos_features_lookup(buf, (f.gpos.offset as integer) + (feature_list_offset as integer), feature_idxs, HEX_FEATURE_KERN)
    buf = _tmp_3
    err = _tmp_4
    if err != nil {
        return (buf, nil, err)
    }
    let (_tmp_5, num_lookup_tables, _tmp_6) = f.src.var_len_view(buf, (f.gpos.offset as integer) + (lookup_list_offset as integer), 2, 0, 2)
    buf = _tmp_5
    err = _tmp_6
    if err != nil {
        return (buf, nil, err)
    }
    let mutable kern_funcs: [KernFunc] = nil
    label 'lookup_tables:
    for n in lookup_idx {
        if n > num_lookup_tables {
            return (buf, nil, err_invalid_gpos_table)
        }
        let table_offset = (f.gpos.offset as integer) + (lookup_list_offset as integer) + (u16(buf[2 + (n * 2)..]) as integer)
        let (mutable buf_1, num_sub_tables, mutable err_1) = f.src.var_len_view(buf, table_offset, 8, 4, 2)
        if err_1 != nil {
            return (buf_1, nil, err_1)
        }
        let flags = u16(buf_1[2..])
        let mutable sub_table_offsets = ([integer])::with_length(num_sub_tables)
        {
            let mutable i = 0
            while i < (num_sub_tables as integer) {
                sub_table_offsets[i] = (table_offset as integer) + (u16(buf_1[6 + (i * 2)..]) as integer)
                i += 1
            }
        }
        {
            let lookup_type = u16(buf_1)
            when lookup_type is {
                2 => {
                }
                9 => {
                    for i_1 in 0..<sub_table_offsets.length() {
                        (buf_1, err_1) = f.src.view(buf_1, sub_table_offsets[i_1], 8)
                        if err_1 != nil {
                            return (buf_1, nil, err_1)
                        }
                        {
                            let format = u16(buf_1)
                            if format != 1 {
                                return (buf_1, nil, err_unsupported_extension_pos_format)
                            }
                        }
                        {
                            let lookup_type_1 = u16(buf_1[2..])
                            if lookup_type_1 != 2 {
                                continue 'lookup_tables
                            }
                        }
                        sub_table_offsets[i_1] += (u32(buf_1[4..]) as integer)
                    }
                }
                _ => {
                    continue
                }
            }
        }
        if (flags & 0x0010) > 0 {
            continue
        }
        for sub_table_offset in sub_table_offsets {
            (buf_1, err_1) = f.src.view(buf_1, (sub_table_offset as integer), 4)
            if err_1 != nil {
                return (buf_1, nil, err_1)
            }
            let format_1 = u16(buf_1)
            let mutable lookup_index: IndexLookupFunc = nil
            (buf_1, lookup_index, err_1) = f.make_cached_coverage_lookup(buf_1, sub_table_offset + (u16(buf_1[2..]) as integer))
            if err_1 != nil {
                return (buf_1, nil, err_1)
            }
            when format_1 is {
                1 => {
                    let (mutable buf_2, kern, mutable err_2) = f.parse_pair_pos_format1(buf_1, sub_table_offset, lookup_index)
                    if err_2 != nil {
                        return (buf_2, nil, err_2)
                    }
                    if kern != nil {
                        kern_funcs = kern_funcs.appending(kern)
                    }
                }
                2 => {
                    let (mutable buf_3, kern_1, mutable err_3) = f.parse_pair_pos_format2(buf_1, sub_table_offset, lookup_index)
                    if err_3 != nil {
                        return (buf_3, nil, err_3)
                    }
                    if kern_1 != nil {
                        kern_funcs = kern_funcs.appending(kern_1)
                    }
                }
            }
        }
    }
    return (buf, kern_funcs, nil)
}

function (f: &Font).parse_pair_pos_format1(mutable buf: [byte], offset: integer, lookup_index: IndexLookupFunc) -> ([byte], KernFunc, Error) {
    let mutable err: Error = nil
    let mutable n_pairs: integer = 0
    (buf, n_pairs, err) = f.src.var_len_view(buf, offset, 10, 8, 2)
    if err != nil {
        return (buf, nil, err)
    }
    if (u16(buf[4..]) != 0x04) or (u16(buf[6..]) != 0x00) {
        return (buf, nil, nil)
    }
    let mutable last_pair_set_offset: integer = 0
    {
        let mutable n = 0
        while n < n_pairs {
            let pair_offset = (u16(buf[10 + (n * 2)..]) as integer)
            if pair_offset > last_pair_set_offset {
                last_pair_set_offset = pair_offset
            }
            n += 1
        }
    }
    (buf, err) = f.src.view(buf, offset + last_pair_set_offset, 2)
    if err != nil {
        return (buf, nil, err)
    }
    let pair_value_count = (u16(buf) as integer)
    let last_pair_set_length = 2 + (pair_value_count * 4)
    let length = last_pair_set_offset + last_pair_set_length
    (buf, err) = f.src.view(buf, offset, length)
    if err != nil {
        return (buf, nil, err)
    }
    let kern = make_cached_pair_pos_glyph(lookup_index, n_pairs, buf)
    return (buf, kern, nil)
}

function (f: &Font).parse_pair_pos_format2(mutable buf: [byte], offset: integer, lookup_index: IndexLookupFunc) -> ([byte], KernFunc, Error) {
    let mutable err: Error = nil
    (buf, err) = f.src.view(buf, offset, 16)
    if err != nil {
        return (buf, nil, err)
    }
    if (u16(buf[4..]) != 0x04) or (u16(buf[6..]) != 0x00) {
        return (buf, nil, nil)
    }
    let num_class1 = (u16(buf[12..]) as integer)
    let num_class2 = (u16(buf[14..]) as integer)
    let cdef1_offset = offset + (u16(buf[8..]) as integer)
    let cdef2_offset = offset + (u16(buf[10..]) as integer)
    let mutable cdef1: ClassLookupFunc = nil
    let mutable cdef2: ClassLookupFunc = nil
    (buf, cdef1, err) = f.make_cached_class_lookup(buf, cdef1_offset)
    if err != nil {
        return (buf, nil, err)
    }
    (buf, cdef2, err) = f.make_cached_class_lookup(buf, cdef2_offset)
    if err != nil {
        return (buf, nil, err)
    }
    (buf, err) = f.src.view(buf, offset + 16, num_class1 * num_class2 * 2)
    if err != nil {
        return (buf, nil, err)
    }
    let kern = make_cached_pair_pos_class(lookup_index, num_class1, num_class2, cdef1, cdef2, buf)
    return (buf, kern, nil)
}

// parseGPOSScriptFeatures returns all indices of features in FeatureTable that
// are valid for the given script.
// Returns features from DefaultLangSys, different languages are not supported.
// However, all observed fonts either do not use different languages or use the
// same features as DefaultLangSys.
function (f: &Font).parse_gpos_script_features(mutable buf: [byte], offset: integer, script: uint32) -> ([byte], [integer], Error) {
    let (_tmp, num_script_tables, mutable err) = f.src.var_len_view(buf, offset, 2, 0, 6)
    buf = _tmp
    if err != nil {
        return (buf, nil, err)
    }
    let mutable script_table_offset: uint16 = 0
    {
        let mutable i = 0
        while i < num_script_tables {
            let script_tag = u32(buf[2 + (i * 6)..])
            if script_tag == script {
                script_table_offset = u16(buf[2 + (i * 6) + 4..])
                break
            }
            i += 1
        }
    }
    if script_table_offset == 0 {
        return (buf, nil, nil)
    }
    (buf, err) = f.src.view(buf, offset + (script_table_offset as integer), 2)
    if err != nil {
        return (buf, nil, err)
    }
    let default_lang_sys_offset = u16(buf)
    if default_lang_sys_offset == 0 {
        return (buf, nil, nil)
    }
    let (_tmp_1, num_features, _tmp_2) = f.src.var_len_view(buf, offset + (script_table_offset as integer) + (default_lang_sys_offset as integer), 6, 4, 2)
    buf = _tmp_1
    err = _tmp_2
    if err != nil {
        return (buf, nil, err)
    }
    let mutable feature_idxs = ([integer])::with_length(num_features)
    for i_1 in 0..<feature_idxs.length() {
        feature_idxs[i_1] = (u16(buf[6 + (i_1 * 2)..]) as integer)
    }
    return (buf, feature_idxs, nil)
}

function (f: &Font).parse_gpos_features_lookup(mutable buf: [byte], offset: integer, feature_idxs: [integer], feature: uint32) -> ([byte], [integer], Error) {
    let (_tmp, num_feature_tables, err) = f.src.var_len_view(buf, offset, 2, 0, 6)
    buf = _tmp
    if err != nil {
        return (buf, nil, err)
    }
    let mutable lookup_idx = ([integer])::with_capacity(4)
    for fidx in feature_idxs {
        if fidx > num_feature_tables {
            return (buf, nil, err_invalid_gpos_table)
        }
        let feature_tag = u32(buf[2 + (fidx * 6)..])
        if feature_tag != feature {
            continue
        }
        let feature_offset = u16(buf[2 + (fidx * 6) + 4..])
        let (mutable buf_1, num_lookups, err_1) = f.src.var_len_view(nil, offset + (feature_offset as integer), 4, 2, 2)
        if err_1 != nil {
            return (buf_1, nil, err_1)
        }
        {
            let mutable i = 0
            while i < num_lookups {
                lookup_idx = lookup_idx.appending((u16(buf_1[4 + (i * 2)..]) as integer))
                i += 1
            }
        }
    }
    return (buf, lookup_idx, nil)
}

function make_cached_pair_pos_glyph(cov: IndexLookupFunc, num: integer, buf: [byte]) -> KernFunc {
    let glyphs = ([byte])::with_length(buf.length())
    glyphs.copy_from(buf)
    return function(a: GlyphIndex, b: GlyphIndex) -> (int16, Error) {
        let (idx, found) = cov(a)
        if not found {
            return (0, err_not_found)
        }
        if idx >= num {
            return (0, err_not_found)
        }
        let offset = (u16(glyphs[10 + (idx * 2)..]) as integer)
        if (offset + 1) >= glyphs.length() {
            return (0, err_invalid_gpos_table)
        }
        let count = (u16(glyphs[offset..]) as integer)
        {
            let mutable i = 0
            while i < count {
                if (offset + 2 + (i * 4) + 4) > glyphs.length() {
                    return (0, err_invalid_gpos_table)
                }
                let second_glyph_index = ((u16(glyphs[offset + 2 + (i * 4)..]) as integer) as GlyphIndex)
                if second_glyph_index == b {
                    return ((u16(glyphs[offset + 2 + (i * 4) + 2..]) as int16), nil)
                }
                if second_glyph_index > b {
                    return (0, err_not_found)
                }
                i += 1
            }
        }
        return (0, err_not_found)
    }
}

function make_cached_pair_pos_class(cov: IndexLookupFunc, num1: integer, num2: integer, cdef1: ClassLookupFunc, cdef2: ClassLookupFunc, buf: [byte]) -> KernFunc {
    let glyphs = ([byte])::with_length(buf.length())
    glyphs.copy_from(buf)
    return function(a: GlyphIndex, b: GlyphIndex) -> (int16, Error) {
        let (_, found) = cov(a)
        if not found {
            return (0, err_not_found)
        }
        let idxa = cdef1(a)
        let idxb = cdef2(b)
        if (idxa < 0) or (idxa >= num1) or (idxb < 0) or (idxb >= num2) {
            return (0, err_invalid_gpos_table)
        }
        return ((u16(glyphs[(idxb + (idxa * num2)) * 2..]) as int16), nil)
    }
}

// indexLookupFunc returns the index into a PairPos table for the provided glyph.
// Returns false if the glyph is not covered by this lookup.
type IndexLookupFunc = (GlyphIndex) -> (integer, boolean)

function (f: &Font).make_cached_coverage_lookup(mutable buf: [byte], offset: integer) -> ([byte], IndexLookupFunc, Error) {
    let mutable err: Error = nil
    (buf, err) = f.src.view(buf, offset, 2)
    if err != nil {
        return (buf, nil, err)
    }
    when u16(buf) is {
        1 => {
            (buf, _, err) = f.src.var_len_view(buf, offset, 4, 2, 2)
            if err != nil {
                return (buf, nil, err)
            }
            return (buf, make_cached_coverage_list(buf[2..]), nil)
        }
        2 => {
            (buf, _, err) = f.src.var_len_view(buf, offset, 4, 2, 6)
            if err != nil {
                return (buf, nil, err)
            }
            return (buf, make_cached_coverage_range(buf[2..]), nil)
        }
        _ => {
            return (buf, nil, err_unsupported_coverage_format)
        }
    }
}

function make_cached_coverage_list(buf: [byte]) -> IndexLookupFunc {
    let num = (u16(buf) as integer)
    let list = ([byte])::with_length(buf.length() - 2)
    list.copy_from(buf[2..])
    return function(gi: GlyphIndex) -> (integer, boolean) {
        let idx = sort::search(num, function(i: integer) -> boolean {
            return gi <= (u16(list[i * 2..]) as GlyphIndex)
        })
        if (idx < num) and ((u16(list[idx * 2..]) as GlyphIndex) == gi) {
            return (idx, true)
        }
        return (0, false)
    }
}

function make_cached_coverage_range(buf: [byte]) -> IndexLookupFunc {
    let num = (u16(buf) as integer)
    let ranges = ([byte])::with_length(buf.length() - 2)
    ranges.copy_from(buf[2..])
    return function(gi: GlyphIndex) -> (integer, boolean) {
        if num == 0 {
            return (0, false)
        }
        let mutable idx = sort::search(num, function(i: integer) -> boolean {
            return gi <= (u16(ranges[i * 6..]) as GlyphIndex)
        })
        if idx < num {
            {
                let start = u16(ranges[idx * 6..])
                if gi == (start as GlyphIndex) {
                    return ((u16(ranges[(idx * 6) + 4..]) as integer), true)
                }
            }
        }
        if idx > 0 {
            idx -= 1
            let (start_1, end) = (u16(ranges[idx * 6..]), u16(ranges[(idx * 6) + 2..]))
            if (gi >= (start_1 as GlyphIndex)) and (gi <= (end as GlyphIndex)) {
                return ((((u16(ranges[(idx * 6) + 4..]) + (gi as uint16)) - start_1) as integer), true)
            }
        }
        return (0, false)
    }
}

// classLookupFunc returns the class ID for the provided glyph. Returns 0
// (default class) for glyphs not covered by this lookup.
type ClassLookupFunc = (GlyphIndex) -> integer

function (f: &Font).make_cached_class_lookup(mutable buf: [byte], offset: integer) -> ([byte], ClassLookupFunc, Error) {
    let mutable err: Error = nil
    (buf, err) = f.src.view(buf, offset, 2)
    if err != nil {
        return (buf, nil, err)
    }
    when u16(buf) is {
        1 => {
            (buf, _, err) = f.src.var_len_view(buf, offset, 6, 4, 2)
            if err != nil {
                return (buf, nil, err)
            }
            return (buf, make_cached_class_lookup_format1(buf), nil)
        }
        2 => {
            (buf, _, err) = f.src.var_len_view(buf, offset, 4, 2, 6)
            if err != nil {
                return (buf, nil, err)
            }
            return (buf, make_cached_class_lookup_format2(buf), nil)
        }
        _ => {
            return (buf, nil, err_unsupported_class_def_format)
        }
    }
}

function make_cached_class_lookup_format1(buf: [byte]) -> ClassLookupFunc {
    let start_gi = u16(buf[2..])
    let num = u16(buf[4..])
    let class_i_ds = ([byte])::with_length(buf.length() - 4)
    class_i_ds.copy_from(buf[6..])
    return function(gi: GlyphIndex) -> integer {
        if (gi < (start_gi as GlyphIndex)) or (gi >= ((start_gi + num) as GlyphIndex)) {
            return 0
        }
        return (u16(class_i_ds[((gi as integer) - (start_gi as integer)) * 2..]) as integer)
    }
}

function make_cached_class_lookup_format2(buf: [byte]) -> ClassLookupFunc {
    let num = (u16(buf[2..]) as integer)
    let class_ranges = ([byte])::with_length(buf.length() - 2)
    class_ranges.copy_from(buf[4..])
    return function(gi: GlyphIndex) -> integer {
        if num == 0 {
            return 0
        }
        let mutable idx = sort::search(num, function(i: integer) -> boolean {
            return gi <= (u16(class_ranges[i * 6..]) as GlyphIndex)
        })
        if idx < num {
            {
                let start = u16(class_ranges[idx * 6..])
                if gi == (start as GlyphIndex) {
                    return (u16(class_ranges[(idx * 6) + 4..]) as integer)
                }
            }
        }
        if idx > 0 {
            idx -= 1
            let (start_1, end) = (u16(class_ranges[idx * 6..]), u16(class_ranges[(idx * 6) + 2..]))
            if (gi >= (start_1 as GlyphIndex)) and (gi <= (end as GlyphIndex)) {
                return (u16(class_ranges[(idx * 6) + 4..]) as integer)
            }
        }
        return 0
    }
}
