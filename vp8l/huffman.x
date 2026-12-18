// Copyright 2014 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

module vp8l

import io

// reverseBits reverses the bits in a byte.
let reverse_bits = ([uint8; 256]) { 0x00, 0x80, 0x40, 0xc0, 0x20, 0xa0, 0x60, 0xe0, 0x10, 0x90, 0x50, 0xd0, 0x30, 0xb0, 0x70, 0xf0, 0x08, 0x88, 0x48, 0xc8, 0x28, 0xa8, 0x68, 0xe8, 0x18, 0x98, 0x58, 0xd8, 0x38, 0xb8, 0x78, 0xf8, 0x04, 0x84, 0x44, 0xc4, 0x24, 0xa4, 0x64, 0xe4, 0x14, 0x94, 0x54, 0xd4, 0x34, 0xb4, 0x74, 0xf4, 0x0c, 0x8c, 0x4c, 0xcc, 0x2c, 0xac, 0x6c, 0xec, 0x1c, 0x9c, 0x5c, 0xdc, 0x3c, 0xbc, 0x7c, 0xfc, 0x02, 0x82, 0x42, 0xc2, 0x22, 0xa2, 0x62, 0xe2, 0x12, 0x92, 0x52, 0xd2, 0x32, 0xb2, 0x72, 0xf2, 0x0a, 0x8a, 0x4a, 0xca, 0x2a, 0xaa, 0x6a, 0xea, 0x1a, 0x9a, 0x5a, 0xda, 0x3a, 0xba, 0x7a, 0xfa, 0x06, 0x86, 0x46, 0xc6, 0x26, 0xa6, 0x66, 0xe6, 0x16, 0x96, 0x56, 0xd6, 0x36, 0xb6, 0x76, 0xf6, 0x0e, 0x8e, 0x4e, 0xce, 0x2e, 0xae, 0x6e, 0xee, 0x1e, 0x9e, 0x5e, 0xde, 0x3e, 0xbe, 0x7e, 0xfe, 0x01, 0x81, 0x41, 0xc1, 0x21, 0xa1, 0x61, 0xe1, 0x11, 0x91, 0x51, 0xd1, 0x31, 0xb1, 0x71, 0xf1, 0x09, 0x89, 0x49, 0xc9, 0x29, 0xa9, 0x69, 0xe9, 0x19, 0x99, 0x59, 0xd9, 0x39, 0xb9, 0x79, 0xf9, 0x05, 0x85, 0x45, 0xc5, 0x25, 0xa5, 0x65, 0xe5, 0x15, 0x95, 0x55, 0xd5, 0x35, 0xb5, 0x75, 0xf5, 0x0d, 0x8d, 0x4d, 0xcd, 0x2d, 0xad, 0x6d, 0xed, 0x1d, 0x9d, 0x5d, 0xdd, 0x3d, 0xbd, 0x7d, 0xfd, 0x03, 0x83, 0x43, 0xc3, 0x23, 0xa3, 0x63, 0xe3, 0x13, 0x93, 0x53, 0xd3, 0x33, 0xb3, 0x73, 0xf3, 0x0b, 0x8b, 0x4b, 0xcb, 0x2b, 0xab, 0x6b, 0xeb, 0x1b, 0x9b, 0x5b, 0xdb, 0x3b, 0xbb, 0x7b, 0xfb, 0x07, 0x87, 0x47, 0xc7, 0x27, 0xa7, 0x67, 0xe7, 0x17, 0x97, 0x57, 0xd7, 0x37, 0xb7, 0x77, 0xf7, 0x0f, 0x8f, 0x4f, 0xcf, 0x2f, 0xaf, 0x6f, 0xef, 0x1f, 0x9f, 0x5f, 0xdf, 0x3f, 0xbf, 0x7f, 0xff }

// hNode is a node in a Huffman tree.
struct HNode {
    symbol: uint32,
    children: int32,
}

const LEAF_NODE = -1

// lutSize is the log-2 size of an hTree's look-up table.
const LUT_SIZE = 7
const LUT_MASK = (1 << 7) - 1

// hTree is a Huffman tree.
struct HTree {
    nodes: [HNode],
    lut: [uint32; 1 << LUT_SIZE],
}

// insert inserts into the hTree a symbol whose encoding is the least
// significant codeLength bits of code.
function (mutable h: &HTree).insert(symbol: uint32, code: uint32, mutable code_length: uint32) -> Error {
    if (symbol > 0xffff) or (code_length > 0xfe) {
        return err_invalid_huffman_tree
    }
    let mutable base_code = (0 as uint32)
    if code_length > LUT_SIZE {
        base_code = (reverse_bits[(code >> (code_length - LUT_SIZE)) & 0xff] as uint32) >> (8 - LUT_SIZE)
    } else {
        base_code = (reverse_bits[code & 0xff] as uint32) >> (8 - code_length)
        {
            let mutable i = 0
            while i < (1 << (LUT_SIZE - code_length)) {
                h.lut[base_code | ((i as uint32) << code_length)] = (symbol << 8) | (code_length + 1)
                i += 1
            }
        }
    }
    let mutable n = (0 as uint32)
    {
        let mutable jump_ = LUT_SIZE
        while code_length > 0 {
            code_length -= 1
            if (n as integer) > h.nodes.length() {
                return err_invalid_huffman_tree
            }
            when h.nodes[n].children is {
                LEAF_NODE => {
                    return err_invalid_huffman_tree
                }
                0 => {
                    if h.nodes.length() == h.nodes.capacity() {
                        return err_invalid_huffman_tree
                    }
                    h.nodes[n].children = (h.nodes.length() as int32)
                    h.nodes = h.nodes[..<h.nodes.length() + 2]
                }
            }
            n = (h.nodes[n].children as uint32) + (1 & (code >> code_length))
            jump_ -= 1
            if (jump_ == 0) and (h.lut[base_code] == 0) {
                h.lut[base_code] = n << 8
            }
        }
    }
    when h.nodes[n].children is {
        LEAF_NODE => {
        }
        0 => {
            h.nodes[n].children = LEAF_NODE
        }
        _ => {
            return err_invalid_huffman_tree
        }
    }
    h.nodes[n].symbol = symbol
    return nil
}

// codeLengthsToCodes returns the canonical Huffman codes implied by the
// sequence of code lengths.
function code_lengths_to_codes(code_lengths: [uint32]) -> ([uint32], Error) {
    let mutable max_code_length = (0 as uint32)
    for cl in code_lengths {
        if max_code_length < cl {
            max_code_length = cl
        }
    }
    const MAX_ALLOWED_CODE_LENGTH = 15
    if (code_lengths.length() == 0) or (max_code_length > MAX_ALLOWED_CODE_LENGTH) {
        return (nil, err_invalid_huffman_tree)
    }
    let mutable histogram = ([uint32; MAX_ALLOWED_CODE_LENGTH + 1])::zero()
    for cl_1 in code_lengths {
        histogram[cl_1] += 1
    }
    let (mutable curr_code, mutable next_codes) = ((0 as uint32), ([uint32; MAX_ALLOWED_CODE_LENGTH + 1])::zero())
    {
        let mutable cl_2 = 1
        while cl_2 < next_codes.length() {
            curr_code = (curr_code + histogram[cl_2 - 1]) << 1
            next_codes[cl_2] = curr_code
            cl_2 += 1
        }
    }
    let mutable codes = ([uint32])::with_length(code_lengths.length())
    for (symbol, cl_3) in code_lengths {
        if cl_3 > 0 {
            codes[symbol] = next_codes[cl_3]
            next_codes[cl_3] += 1
        }
    }
    return (codes, nil)
}

// build builds a canonical Huffman tree from the given code lengths.
function (mutable h: &HTree).build(code_lengths: [uint32]) -> Error {
    let mutable n_symbols: uint32 = 0
    let mutable last_symbol: uint32 = 0
    for (symbol, cl) in code_lengths {
        if cl != 0 {
            n_symbols += 1
            last_symbol = (symbol as uint32)
        }
    }
    if n_symbols == 0 {
        return err_invalid_huffman_tree
    }
    h.nodes = ([HNode])::with_length_and_capacity(1, (2 * n_symbols) - 1)
    if n_symbols == 1 {
        if code_lengths.length() <= (last_symbol as integer) {
            return err_invalid_huffman_tree
        }
        return h.insert(last_symbol, 0, 0)
    }
    let (codes, err) = code_lengths_to_codes(code_lengths)
    if err != nil {
        return err
    }
    for (symbol_1, cl_1) in code_lengths {
        if cl_1 > 0 {
            {
                let err_1 = h.insert((symbol_1 as uint32), codes[symbol_1], cl_1)
                if err_1 != nil {
                    return err_1
                }
            }
        }
    }
    return nil
}

// buildSimple builds a Huffman tree with 1 or 2 symbols.
function (mutable h: &HTree).build_simple(n_symbols: uint32, symbols: [uint32; 2], alphabet_size: uint32) -> Error {
    h.nodes = ([HNode])::with_length_and_capacity(1, (2 * n_symbols) - 1)
    {
        let mutable i = (0 as uint32)
        while i < n_symbols {
            if symbols[i] >= alphabet_size {
                return err_invalid_huffman_tree
            }
            {
                let err = h.insert(symbols[i], i, n_symbols - 1)
                if err != nil {
                    return err
                }
            }
            i += 1
        }
    }
    return nil
}

// next returns the next Huffman-encoded symbol from the bit-stream d.
function (h: &HTree).next(mutable d: &Decoder) -> (uint32, Error) {
    let mutable n: uint32 = 0
    if d.n_bits < LUT_SIZE {
        let (c, mutable err) = d.r.read_byte()
        if err != nil {
            if err == io::eof {
                jump 'slow_path
            }
            return (0, err)
        }
        d.bits |= (c as uint32) << d.n_bits
        d.n_bits += 8
    }
    n = h.lut[d.bits & LUT_MASK]
    {
        let mutable b = n & 0xff
        if b != 0 {
            b -= 1
            d.bits >>= b
            d.n_bits -= b
            return (n >> 8, nil)
        }
    }
    n >>= 8
    d.bits >>= LUT_SIZE
    d.n_bits -= LUT_SIZE
    label 'slow_path:
    while h.nodes[n].children != LEAF_NODE {
        if d.n_bits == 0 {
            let (c_1, mutable err_1) = d.r.read_byte()
            if err_1 != nil {
                if err_1 == io::eof {
                    err_1 = io::err_unexpected_eof
                }
                return (0, err_1)
            }
            d.bits = (c_1 as uint32)
            d.n_bits = 8
        }
        n = (h.nodes[n].children as uint32) + (1 & d.bits)
        d.bits >>= 1
        d.n_bits -= 1
    }
    return (h.nodes[n].symbol, nil)
}
