// Copyright 2014 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

// Package vp8l implements a decoder for the VP8L lossless image format.
//
// The VP8L specification is at:
// https://developers.google.com/speed/webp/docs/riff_container

module vp8l

import bufio
import errors
import image
import image.color
import io

let err_invalid_code_lengths = errors::new("vp8l: invalid code lengths")
let err_invalid_huffman_tree = errors::new("vp8l: invalid Huffman tree")

// colorCacheMultiplier is the multiplier used for the color cache hash
// function, specified in section 4.2.3.
const COLOR_CACHE_MULTIPLIER = 0x1e35a7bd

// distanceMapTable is the look-up table for distanceMap.
let distance_map_table = ([uint8; 120]) { 0x18, 0x07, 0x17, 0x19, 0x28, 0x06, 0x27, 0x29, 0x16, 0x1a, 0x26, 0x2a, 0x38, 0x05, 0x37, 0x39, 0x15, 0x1b, 0x36, 0x3a, 0x25, 0x2b, 0x48, 0x04, 0x47, 0x49, 0x14, 0x1c, 0x35, 0x3b, 0x46, 0x4a, 0x24, 0x2c, 0x58, 0x45, 0x4b, 0x34, 0x3c, 0x03, 0x57, 0x59, 0x13, 0x1d, 0x56, 0x5a, 0x23, 0x2d, 0x44, 0x4c, 0x55, 0x5b, 0x33, 0x3d, 0x68, 0x02, 0x67, 0x69, 0x12, 0x1e, 0x66, 0x6a, 0x22, 0x2e, 0x54, 0x5c, 0x43, 0x4d, 0x65, 0x6b, 0x32, 0x3e, 0x78, 0x01, 0x77, 0x79, 0x53, 0x5d, 0x11, 0x1f, 0x64, 0x6c, 0x42, 0x4e, 0x76, 0x7a, 0x21, 0x2f, 0x75, 0x7b, 0x31, 0x3f, 0x63, 0x6d, 0x52, 0x5e, 0x00, 0x74, 0x7c, 0x41, 0x4f, 0x10, 0x20, 0x62, 0x6e, 0x30, 0x73, 0x7d, 0x51, 0x5f, 0x40, 0x72, 0x7e, 0x61, 0x6f, 0x50, 0x71, 0x7f, 0x60, 0x70 }

// distanceMap maps a LZ77 backwards reference distance to a two-dimensional
// pixel offset, specified in section 4.2.2.
function distance_map(w: int32, code: uint32) -> int32 {
    if (code as int32) > (distance_map_table.length() as int32) {
        return (code as int32) - (distance_map_table.length() as int32)
    }
    let dist_code = (distance_map_table[code - 1] as int32)
    let y_offset = dist_code >> 4
    let x_offset = 8 - (dist_code & 0xf)
    {
        let d = (y_offset * w) + x_offset
        if d >= 1 {
            return d
        }
    }
    return 1
}

// decoder holds the bit-stream for a VP8L image.
struct Decoder {
    r: io::ByteReader,
    bits: uint32,
    n_bits: uint32,
}

// read reads the next n bits from the decoder's bit-stream.
function (mutable d: &Decoder).read(n: uint32) -> (uint32, Error) {
    while d.n_bits < n {
        let (c, mutable err) = d.r.read_byte()
        if err != nil {
            if err == io::eof {
                err = io::err_unexpected_eof
            }
            return (0, err)
        }
        d.bits |= (c as uint32) << d.n_bits
        d.n_bits += 8
    }
    let u = d.bits & ((1 << n) - 1)
    d.bits >>= n
    d.n_bits -= n
    return (u, nil)
}

// decodeTransform decodes the next transform and the width of the image after
// transformation (or equivalently, before inverse transformation), specified
// in section 3.
function (d: &Decoder).decode_transform(mutable w: int32, h: int32) -> (Transform, int32, Error) {
    let mutable t: Transform = Transform {}
    _ = t
    let mutable err: Error = nil
    _ = err
    t.old_width = w
    (t.transform_type, err) = d.read(2)
    if err != nil {
        return (Transform {}, 0, err)
    }
    when t.transform_type is {
        TRANSFORM_TYPE_PREDICTOR | TRANSFORM_TYPE_CROSS_COLOR => {
            (t.bits, err) = d.read(3)
            if err != nil {
                return (Transform {}, 0, err)
            }
            t.bits += 2
            (t.pix, err) = d.decode_pix(n_tiles(w, t.bits), n_tiles(h, t.bits), 0, false)
            if err != nil {
                return (Transform {}, 0, err)
            }
        }
        TRANSFORM_TYPE_SUBTRACT_GREEN => {
        }
        TRANSFORM_TYPE_COLOR_INDEXING => {
            let (mutable n_colors, mutable err_1) = d.read(8)
            if err_1 != nil {
                return (Transform {}, 0, err_1)
            }
            n_colors += 1
            t.bits = 0
            when {
                (n_colors <= 2) => {
                    t.bits = 3
                }
                (n_colors <= 4) => {
                    t.bits = 2
                }
                (n_colors <= 16) => {
                    t.bits = 1
                }
            }
            w = n_tiles(w, t.bits)
            let (mutable pix, _tmp) = d.decode_pix((n_colors as int32), 1, 4 * 256, false)
            err_1 = _tmp
            if err_1 != nil {
                return (Transform {}, 0, err_1)
            }
            {
                let mutable p = 4
                while p < pix.length() {
                    pix[p + 0] += pix[p - 4]
                    pix[p + 1] += pix[p - 3]
                    pix[p + 2] += pix[p - 2]
                    pix[p + 3] += pix[p - 1]
                    p += 4
                }
            }
            t.pix = pix[..<4 * 256]
        }
    }
    return (t, w, nil)
}

// repeatsCodeLength is the minimum code length for repeated codes.
const REPEATS_CODE_LENGTH = 16

// These magic numbers are specified at the end of section 5.2.2.
// The 3-length arrays apply to code lengths >= repeatsCodeLength.
let code_length_code_order = ([uint8; 19]) { 17, 18, 0, 1, 2, 3, 4, 5, 16, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15 }
let repeat_bits = ([uint8; 3]) { 2, 3, 7 }
let repeat_offsets = ([uint8; 3]) { 3, 3, 11 }

// decodeCodeLengths decodes a Huffman tree's code lengths which are themselves
// encoded via a Huffman tree, specified in section 5.2.2.
function (d: &Decoder).decode_code_lengths(mutable dst: [uint32], code_length_code_lengths: [uint32]) -> Error {
    let h = HTree {}
    {
        let mutable err = h.build(code_length_code_lengths)
        if err != nil {
            return err
        }
    }
    let mutable max_symbol = dst.length()
    let (use_length, mutable err_1) = d.read(1)
    if err_1 != nil {
        return err_1
    }
    if use_length != 0 {
        let (mutable n, mutable err_2) = d.read(3)
        if err_2 != nil {
            return err_2
        }
        n = 2 + (2 * n)
        let (ms, _tmp) = d.read(n)
        err_2 = _tmp
        if err_2 != nil {
            return err_2
        }
        max_symbol = (ms as integer) + 2
        if max_symbol > dst.length() {
            return err_invalid_code_lengths
        }
    }
    let mutable prev_code_length = (8 as uint32)
    {
        let mutable symbol = 0
        while symbol < dst.length() {
            if max_symbol == 0 {
                break
            }
            max_symbol -= 1
            let (code_length, mutable err_3) = h.next(d)
            if err_3 != nil {
                return err_3
            }
            if code_length < REPEATS_CODE_LENGTH {
                dst[symbol] = code_length
                symbol += 1
                if code_length != 0 {
                    prev_code_length = code_length
                }
                continue
            }
            let (mutable repeat, _tmp_1) = d.read((repeat_bits[code_length - REPEATS_CODE_LENGTH] as uint32))
            err_3 = _tmp_1
            if err_3 != nil {
                return err_3
            }
            repeat += (repeat_offsets[code_length - REPEATS_CODE_LENGTH] as uint32)
            if (symbol + (repeat as integer)) > dst.length() {
                return err_invalid_code_lengths
            }
            let mutable cl = (0 as uint32)
            if code_length == 16 {
                cl = prev_code_length
            }
            while repeat > 0 {
                dst[symbol] = cl
                symbol += 1
                repeat -= 1
            }
        }
    }
    return nil
}

// decodeHuffmanTree decodes a Huffman tree into h.
// h may be nil, in which case we decode and discard the tree.
function (d: &Decoder).decode_huffman_tree(h: &HTree, alphabet_size: uint32) -> Error {
    let (use_simple, mutable err) = d.read(1)
    if err != nil {
        return err
    }
    if use_simple != 0 {
        let (mutable n_symbols, mutable err_1) = d.read(1)
        if err_1 != nil {
            return err_1
        }
        n_symbols += 1
        let (mutable first_symbol_length_code, _tmp) = d.read(1)
        err_1 = _tmp
        if err_1 != nil {
            return err_1
        }
        first_symbol_length_code = (7 * first_symbol_length_code) + 1
        let mutable symbols: [uint32; 2] = ([uint32; 2])::zero()
        (symbols[0], err_1) = d.read(first_symbol_length_code)
        if err_1 != nil {
            return err_1
        }
        if n_symbols == 2 {
            (symbols[1], err_1) = d.read(8)
            if err_1 != nil {
                return err_1
            }
        }
        if h == nil {
            return nil
        }
        return h.build_simple(n_symbols, symbols, alphabet_size)
    }
    let (mutable n_codes, _tmp_1) = d.read(4)
    err = _tmp_1
    if err != nil {
        return err
    }
    n_codes += 4
    if (n_codes as integer) > code_length_code_order.length() {
        return err_invalid_huffman_tree
    }
    let mutable code_length_code_lengths = ([uint32; code_length_code_order.length()])::zero()
    {
        let mutable i = (0 as uint32)
        while i < n_codes {
            (code_length_code_lengths[code_length_code_order[i]], err) = d.read(3)
            if err != nil {
                return err
            }
            i += 1
        }
    }
    let code_lengths = ([uint32])::with_length(alphabet_size)
    {
        err = d.decode_code_lengths(code_lengths, code_length_code_lengths[..])
        if err != nil {
            return err
        }
    }
    if h == nil {
        return nil
    }
    return h.build(code_lengths)
}

const HUFF_GREEN = 0
const HUFF_RED = 1
const HUFF_BLUE = 2
const HUFF_ALPHA = 3
const HUFF_DISTANCE = 4
const N_HUFF = 5

// hGroup is an array of 5 Huffman trees.
type HGroup = [HTree; N_HUFF]

// decodeHuffmanGroups decodes the one or more hGroups used to decode the pixel
// data. If one hGroup is used for the entire image, then hPix and hBits will
// be zero. If more than one hGroup is used, then hPix contains the meta-image
// that maps tiles to hGroup index, and hBits contains the log-2 tile size.
function (d: &Decoder).decode_huffman_groups(w: int32, h: int32, top_level: boolean, cc_bits: uint32) -> ([HGroup], [byte], uint32, Error) {
    let mutable h_groups: [HGroup] = nil
    _ = h_groups
    let mutable h_pix: [byte] = nil
    _ = h_pix
    let mutable h_bits: uint32 = 0
    _ = h_bits
    let mutable mapping: [int16] = nil
    let mutable max_h_group_index = 0
    let mutable num_h_groups = (1 as int16)
    if top_level {
        let (use_meta, mutable err_1) = d.read(1)
        if err_1 != nil {
            return (nil, nil, 0, err_1)
        }
        if use_meta != 0 {
            (h_bits, err_1) = d.read(3)
            if err_1 != nil {
                return (nil, nil, 0, err_1)
            }
            h_bits += 2
            let tile_w = n_tiles(w, h_bits)
            let tile_h = n_tiles(h, h_bits)
            let num_tiles = tile_h * tile_w
            (h_pix, err_1) = d.decode_pix(tile_w, tile_h, 0, false)
            if err_1 != nil {
                return (nil, nil, 0, err_1)
            }
            {
                let mutable p = 0
                while p < h_pix.length() {
                    let i = ((h_pix[p] as integer) << 8) | (h_pix[p + 1] as integer)
                    if max_h_group_index < i {
                        max_h_group_index = i
                    }
                    p += 4
                }
            }
            const MAX_HUFF_IMAGE_SIZE = 2600
            const _: int16 = MAX_HUFF_IMAGE_SIZE + 1
            if max_h_group_index >= MAX_HUFF_IMAGE_SIZE {
                return (nil, nil, 0, errors::new("vp8l: too many Huffman trees"))
            }
            if (max_h_group_index >= 1000) or ((max_h_group_index as int32) >= num_tiles) {
                mapping = ([int16])::with_length(max_h_group_index + 1)
                for i_1 in 0..<mapping.length() {
                    mapping[i_1] = -1
                }
                num_h_groups = 0
                {
                    let mutable p_1 = 0
                    while p_1 < h_pix.length() {
                        let i_2 = ((h_pix[p_1] as integer) << 8) | (h_pix[p_1 + 1] as integer)
                        if mapping[i_2] == -1 {
                            mapping[i_2] = num_h_groups
                            num_h_groups += 1
                        }
                        h_pix[p_1] = ((mapping[i_2] >> 8) as byte)
                        h_pix[p_1 + 1] = (mapping[i_2] as byte)
                        p_1 += 4
                    }
                }
            } else {
                num_h_groups = ((max_h_group_index + 1) as int16)
            }
        }
    }
    h_groups = ([HGroup])::with_length(num_h_groups)
    for i_3 in 0..<max_h_group_index + 1 {
        let mutable hg: &HGroup = nil
        if mapping == nil {
            hg = &h_groups[i_3]
        } else if mapping[i_3] != -1 {
            hg = &h_groups[mapping[i_3]]
        }
        for (j, alphabet_size) in alphabet_sizes {
            if (j == 0) and (cc_bits > 0) {
                alphabet_size += 1 << cc_bits
            }
            let mutable h_tree_dst: &HTree = nil
            if hg != nil {
                h_tree_dst = &hg[j]
            }
            {
                let mutable err_2 = d.decode_huffman_tree(h_tree_dst, alphabet_size)
                if err_2 != nil {
                    return (nil, nil, 0, err_2)
                }
            }
        }
    }
    return (h_groups, h_pix, h_bits, nil)
}

const N_LITERAL_CODES = 256
const N_LENGTH_CODES = 24
const N_DISTANCE_CODES = 40

let alphabet_sizes = ([uint32; N_HUFF]) { N_LITERAL_CODES + N_LENGTH_CODES, N_LITERAL_CODES, N_LITERAL_CODES, N_LITERAL_CODES, N_DISTANCE_CODES }

// decodePix decodes pixel data, specified in section 5.2.2.
function (d: &Decoder).decode_pix(w: int32, h: int32, mutable min_cap: int32, top_level: boolean) -> ([byte], Error) {
    let (mutable cc_bits, mutable cc_shift, mutable cc_entries) = ((0 as uint32), (0 as uint32), (nil as ([uint32])))
    let (use_color_cache, mutable err) = d.read(1)
    if err != nil {
        return (nil, err)
    }
    if use_color_cache != 0 {
        (cc_bits, err) = d.read(4)
        if err != nil {
            return (nil, err)
        }
        if (cc_bits < 1) or (11 < cc_bits) {
            return (nil, errors::new("vp8l: invalid color cache parameters"))
        }
        cc_shift = 32 - cc_bits
        cc_entries = ([uint32])::with_length(1 << cc_bits)
    }
    let (h_groups, h_pix, h_bits, _tmp) = d.decode_huffman_groups(w, h, top_level, cc_bits)
    err = _tmp
    if err != nil {
        return (nil, err)
    }
    let (mutable h_mask, mutable tiles_per_row) = ((0 as int32), (0 as int32))
    if h_bits != 0 {
        (h_mask, tiles_per_row) = ((1 << h_bits) - 1, n_tiles(w, h_bits))
    }
    if min_cap < (4 * w * h) {
        min_cap = 4 * w * h
    }
    let mutable pix = ([byte])::with_length_and_capacity(4 * w * h, min_cap)
    let (mutable p, mutable cached_p) = (0, 0)
    let (mutable x, mutable y) = ((0 as int32), (0 as int32))
    let (mutable hg, mutable lookup_hg) = (&h_groups[0], h_mask != 0)
    while p < pix.length() {
        if lookup_hg {
            let i = 4 * ((tiles_per_row * (y >> h_bits)) + (x >> h_bits))
            hg = &h_groups[((h_pix[i] as uint32) << 8) | (h_pix[i + 1] as uint32)]
        }
        let (mutable green, mutable err_1) = hg[HUFF_GREEN].next(d)
        if err_1 != nil {
            return (nil, err_1)
        }
        when {
            (green < N_LITERAL_CODES) => {
                let (red, mutable err_2) = hg[HUFF_RED].next(d)
                if err_2 != nil {
                    return (nil, err_2)
                }
                let (blue, _tmp_1) = hg[HUFF_BLUE].next(d)
                err_2 = _tmp_1
                if err_2 != nil {
                    return (nil, err_2)
                }
                let (alpha, _tmp_2) = hg[HUFF_ALPHA].next(d)
                err_2 = _tmp_2
                if err_2 != nil {
                    return (nil, err_2)
                }
                pix[p + 0] = (red as uint8)
                pix[p + 1] = (green as uint8)
                pix[p + 2] = (blue as uint8)
                pix[p + 3] = (alpha as uint8)
                p += 4
                x += 1
                if x == w {
                    (x, y) = (0, y + 1)
                }
                lookup_hg = (h_mask != 0) and ((x & h_mask) == 0)
            }
            (green < (N_LITERAL_CODES + N_LENGTH_CODES)) => {
                let (length, mutable err_3) = d.lz77_param(green - N_LITERAL_CODES)
                if err_3 != nil {
                    return (nil, err_3)
                }
                let (dist_sym, _tmp_3) = hg[HUFF_DISTANCE].next(d)
                err_3 = _tmp_3
                if err_3 != nil {
                    return (nil, err_3)
                }
                let (dist_code, _tmp_4) = d.lz77_param(dist_sym)
                err_3 = _tmp_4
                if err_3 != nil {
                    return (nil, err_3)
                }
                let dist = distance_map(w, dist_code)
                let p_end = p + (4 * (length as integer))
                let mutable q = p - (4 * (dist as integer))
                let q_end = p_end - (4 * (dist as integer))
                if (p < 0) or (pix.length() < p_end) or (q < 0) or (pix.length() < q_end) {
                    return (nil, errors::new("vp8l: invalid LZ77 parameters"))
                }
                while p < p_end {
                    pix[p] = pix[q]
                    (p, q) = (p + 1, q + 1)
                }
                x += (length as int32)
                while x >= w {
                    (x, y) = (x - w, y + 1)
                }
                lookup_hg = h_mask != 0
            }
            _ => {
                while cached_p < p {
                    let argb = ((pix[cached_p + 0] as uint32) << 16) | ((pix[cached_p + 1] as uint32) << 8) | ((pix[cached_p + 2] as uint32) << 0) | ((pix[cached_p + 3] as uint32) << 24)
                    cc_entries[(argb * COLOR_CACHE_MULTIPLIER) >> cc_shift] = argb
                    cached_p += 4
                }
                green -= N_LITERAL_CODES + N_LENGTH_CODES
                if (green as integer) >= cc_entries.length() {
                    return (nil, errors::new("vp8l: invalid color cache index"))
                }
                let argb_1 = cc_entries[green]
                pix[p + 0] = ((argb_1 >> 16) as uint8)
                pix[p + 1] = ((argb_1 >> 8) as uint8)
                pix[p + 2] = ((argb_1 >> 0) as uint8)
                pix[p + 3] = ((argb_1 >> 24) as uint8)
                p += 4
                x += 1
                if x == w {
                    (x, y) = (0, y + 1)
                }
                lookup_hg = (h_mask != 0) and ((x & h_mask) == 0)
            }
        }
    }
    return (pix, nil)
}

// lz77Param returns the next LZ77 parameter: a length or a distance, specified
// in section 4.2.2.
function (d: &Decoder).lz77_param(symbol: uint32) -> (uint32, Error) {
    if symbol < 4 {
        return (symbol + 1, nil)
    }
    let extra_bits = (symbol - 2) >> 1
    let offset = (2 + (symbol & 1)) << extra_bits
    let (n, err) = d.read(extra_bits)
    if err != nil {
        return (0, err)
    }
    return (offset + n + 1, nil)
}

// decodeHeader decodes the VP8L header from r.
function decode_header(r: io::Reader) -> (&Decoder, int32, int32, Error) {
    let mutable d: &Decoder = nil
    _ = d
    let mutable err: Error = nil
    _ = err
    let (mutable rr, ok) = try_as<io::ByteReader>(r)
    if not ok {
        rr = bufio::new_reader(r)
    }
    d = &Decoder { r: rr }
    let (magic, _tmp) = d.read(8)
    err = _tmp
    if err != nil {
        return (nil, 0, 0, err)
    }
    if magic != 0x2f {
        return (nil, 0, 0, errors::new("vp8l: invalid header"))
    }
    let (mutable width, _tmp_1) = d.read(14)
    err = _tmp_1
    if err != nil {
        return (nil, 0, 0, err)
    }
    width += 1
    let (mutable height, _tmp_2) = d.read(14)
    err = _tmp_2
    if err != nil {
        return (nil, 0, 0, err)
    }
    height += 1
    (_, err) = d.read(1)
    if err != nil {
        return (nil, 0, 0, err)
    }
    let (version, _tmp_3) = d.read(3)
    err = _tmp_3
    if err != nil {
        return (nil, 0, 0, err)
    }
    if version != 0 {
        return (nil, 0, 0, errors::new("vp8l: invalid version"))
    }
    return (d, (width as int32), (height as int32), nil)
}

// DecodeConfig decodes the color model and dimensions of a VP8L image from r.
export function decode_config(r: io::Reader) -> (image::Config, Error) {
    let (_, w, h, err) = decode_header(r)
    if err != nil {
        return (image::Config {}, err)
    }
    return (image::Config { color_model: color::nrgba_model, width: (w as integer), height: (h as integer) }, nil)
}

// Decode decodes a VP8L image from r.
export function decode(r: io::Reader) -> (image::Image, Error) {
    let (d, mutable w, h, mutable err) = decode_header(r)
    if err != nil {
        return (nil, err)
    }
    let mutable n_transforms: integer = 0
    let mutable transforms: [Transform; N_TRANSFORM_TYPES] = ([Transform; N_TRANSFORM_TYPES])::zero()
    let mutable transforms_seen: [boolean; N_TRANSFORM_TYPES] = ([boolean; N_TRANSFORM_TYPES])::zero()
    let original_w = w
    loop {
        let (more, mutable err_1) = d.read(1)
        if err_1 != nil {
            return (nil, err_1)
        }
        if more == 0 {
            break
        }
        let mutable t: Transform = Transform {}
        (t, w, err_1) = d.decode_transform(w, h)
        if err_1 != nil {
            return (nil, err_1)
        }
        if transforms_seen[t.transform_type] {
            return (nil, errors::new("vp8l: repeated transform"))
        }
        transforms_seen[t.transform_type] = true
        transforms[n_transforms] = t
        n_transforms += 1
    }
    let (mutable pix, _tmp) = d.decode_pix(w, h, 0, true)
    err = _tmp
    if err != nil {
        return (nil, err)
    }
    {
        let mutable i = n_transforms - 1
        while i >= 0 {
            let mutable t_1 = &transforms[i]
            pix = inverse_transforms[t_1.transform_type](t_1, pix, h)
            i -= 1
        }
    }
    return (&image::NRGBA { pix: pix, stride: 4 * (original_w as integer), rect: image::rect(0, 0, (original_w as integer), (h as integer)) }, nil)
}
