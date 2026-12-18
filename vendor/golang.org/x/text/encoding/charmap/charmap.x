// Copyright 2013 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

//x:generate go run maketables.go

// Package charmap provides simple character encodings such as IBM Code Page 437
// and Windows 1252.

module charmap

import unicode.utf8
import "golang.org/x/text/encoding"
import "golang.org/x/text/encoding/internal"
import "golang.org/x/text/encoding/internal/identifier"
import "golang.org/x/text/transform"

// These encodings vary only in the way clients should interpret them. Their
// coded character set is identical and a single implementation can be shared.
// ISO8859_6E is the ISO 8859-6E encoding.
export let iso8859_6_e: encoding::Encoding = &iso8859_6_e_1
// ISO8859_6I is the ISO 8859-6I encoding.
export let iso8859_6_i: encoding::Encoding = &iso8859_6_i_1
// ISO8859_8E is the ISO 8859-8E encoding.
export let iso8859_8_e: encoding::Encoding = &iso8859_8_e_1
// ISO8859_8I is the ISO 8859-8I encoding.
export let iso8859_8_i: encoding::Encoding = &iso8859_8_i_1
let mutable iso8859_6_e_1 = internal::Encoding { Encoding: iso8859_6, name: "ISO-8859-6E", mib: identifier::ISO88596_E }
let mutable iso8859_6_i_1 = internal::Encoding { Encoding: iso8859_6, name: "ISO-8859-6I", mib: identifier::ISO88596_I }
let mutable iso8859_8_e_1 = internal::Encoding { Encoding: iso8859_8, name: "ISO-8859-8E", mib: identifier::ISO88598_E }
let mutable iso8859_8_i_1 = internal::Encoding { Encoding: iso8859_8, name: "ISO-8859-8I", mib: identifier::ISO88598_I }

// All is a list of all defined encodings in this package.
export let all: [encoding::Encoding] = list_all

// utf8Enc holds a rune's UTF-8 encoding in data[:len].
struct Utf8Enc {
    len: uint8,
    data: [byte; 3],
}

// Charmap is an 8-bit character set encoding.
export struct Charmap {
    name: string,
    mib: identifier::MIB,
    ascii_superset: boolean,
    low: uint8,
    replacement: byte,
    decode: [Utf8Enc; 256],
    encode: [uint32; 256],
}

// NewDecoder implements the encoding.Encoding interface.
export function (m: &Charmap).new_decoder() -> &encoding::Decoder {
    return &encoding::Decoder { Transformer: CharmapDecoder { charmap: m } }
}

// NewEncoder implements the encoding.Encoding interface.
export function (m: &Charmap).new_encoder() -> &encoding::Encoder {
    return &encoding::Encoder { Transformer: CharmapEncoder { charmap: m } }
}

// String returns the Charmap's name.
export function (m: &Charmap).string() -> string {
    return m.name
}

// ID implements an internal interface.
export function (m: &Charmap).id() -> (identifier::MIB, string) {
    return (m.mib, "")
}

// charmapDecoder implements transform.Transformer by decoding to UTF-8.
struct CharmapDecoder {
    export transform::NopResetter,
    charmap: &Charmap,
}

export function (m: CharmapDecoder).transform(mutable dst: [byte], src: [byte], at_eof: boolean) -> (integer, integer, Error) {
    let mutable n_dst: integer = 0
    _ = n_dst
    let mutable n_src: integer = 0
    _ = n_src
    let mutable err: Error = nil
    _ = err
    for (i, c) in src {
        if m.charmap.ascii_superset and (c < utf8::RUNE_SELF) {
            if n_dst >= dst.length() {
                err = transform::err_short_dst
                break
            }
            dst[n_dst] = c
            n_dst += 1
            n_src = i + 1
            continue
        }
        let decode = &m.charmap.decode[c]
        let n = (decode.len as integer)
        if (n_dst + n) > dst.length() {
            err = transform::err_short_dst
            break
        }
        {
            let mutable j = 0
            while j < n {
                dst[n_dst] = decode.data[j]
                n_dst += 1
                j += 1
            }
        }
        n_src = i + 1
    }
    return (n_dst, n_src, err)
}

// DecodeByte returns the Charmap's rune decoding of the byte b.
export function (m: &Charmap).decode_byte(b: byte) -> character {
    {
        let x = &m.decode[b]
        when x.len is {
            1 => {
                return (x.data[0] as character)
            }
            2 => {
                return (((x.data[0] & 0x1f) as character) << 6) | ((x.data[1] & 0x3f) as character)
            }
            _ => {
                return (((x.data[0] & 0x0f) as character) << 12) | (((x.data[1] & 0x3f) as character) << 6) | ((x.data[2] & 0x3f) as character)
            }
        }
    }
}

// charmapEncoder implements transform.Transformer by encoding from UTF-8.
struct CharmapEncoder {
    export transform::NopResetter,
    charmap: &Charmap,
}

export function (m: CharmapEncoder).transform(mutable dst: [byte], src: [byte], at_eof: boolean) -> (integer, integer, Error) {
    let mutable n_dst: integer = 0
    _ = n_dst
    let mutable n_src: integer = 0
    _ = n_src
    let mutable err: Error = nil
    _ = err
    let (mutable r, mutable size) = ((0 as character), 0)
    label 'loop_:
    while n_src < src.length() {
        if n_dst >= dst.length() {
            err = transform::err_short_dst
            break
        }
        r = (src[n_src] as character)
        if r < utf8::RUNE_SELF {
            if m.charmap.ascii_superset {
                n_src += 1
                dst[n_dst] = (r as uint8)
                n_dst += 1
                continue
            }
            size = 1
        } else {
            (r, size) = utf8::decode_rune(src[n_src..])
            if size == 1 {
                if not at_eof and not utf8::full_rune(src[n_src..]) {
                    err = transform::err_short_src
                } else {
                    err = (m.charmap.replacement as internal::RepertoireError)
                }
                break
            }
        }
        {
            let (mutable low, mutable high) = ((m.charmap.low as integer), 0x100)
            loop {
                if low >= high {
                    err = (m.charmap.replacement as internal::RepertoireError)
                    break 'loop_
                }
                let mid = (low + high) / 2
                let got = m.charmap.encode[mid]
                let got_rune = ((got & ((1 << 24) - 1)) as character)
                if got_rune < r {
                    low = mid + 1
                } else if got_rune > r {
                    high = mid
                } else {
                    dst[n_dst] = ((got >> 24) as byte)
                    n_dst += 1
                    break
                }
            }
        }
        n_src += size
    }
    return (n_dst, n_src, err)
}

// EncodeRune returns the Charmap's byte encoding of the rune r. ok is whether
// r is in the Charmap's repertoire. If not, b is set to the Charmap's
// replacement byte. This is often the ASCII substitute character '\x1a'.
export function (m: &Charmap).encode_rune(r: character) -> (byte, boolean) {
    if (r < utf8::RUNE_SELF) and m.ascii_superset {
        return ((r as byte), true)
    }
    {
        let (mutable low, mutable high) = ((m.low as integer), 0x100)
        loop {
            if low >= high {
                return (m.replacement, false)
            }
            let mid = (low + high) / 2
            let got = m.encode[mid]
            let got_rune = ((got & ((1 << 24) - 1)) as character)
            if got_rune < r {
                low = mid + 1
            } else if got_rune > r {
                high = mid
            } else {
                return (((got >> 24) as byte), true)
            }
        }
    }
}
