// Copyright 2013 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

// Package encoding defines an interface for character encodings, such as Shift
// JIS and Windows 1252, that can convert to and from UTF-8.
//
// Encoding implementations are provided in other packages, such as
// golang.org/x/text/encoding/charmap and
// golang.org/x/text/encoding/japanese.

module encoding

import errors
import io
import strconv
import unicode.utf8
import "golang.org/x/text/encoding/internal/identifier"
import "golang.org/x/text/transform"

// Encoding is a character set encoding that can be transformed to and from
// UTF-8.
export interface Encoding {
    function new_decoder() -> &Decoder
    function new_encoder() -> &Encoder
}

// A Decoder converts bytes to UTF-8. It implements transform.Transformer.
//
// Transforming source bytes that are not of that encoding will not result in an
// error per se. Each byte that cannot be transcoded will be represented in the
// output by the UTF-8 encoding of '\uFFFD', the replacement rune.
export struct Decoder {
    export transform::Transformer,
    _: struct {},
}

// Bytes converts the given encoded bytes to UTF-8. It returns the converted
// bytes or nil, err if any error occurred.
export function (d: &Decoder).bytes(mutable b: [byte]) -> ([byte], Error) {
    let (_tmp, _, err) = transform::bytes(d, b)
    b = _tmp
    if err != nil {
        return (nil, err)
    }
    return (b, nil)
}

// String converts the given encoded string to UTF-8. It returns the converted
// string or "", err if any error occurred.
export function (d: &Decoder).string(mutable s: string) -> (string, Error) {
    let (_tmp, _, err) = transform::string_val(d, s)
    s = _tmp
    if err != nil {
        return ("", err)
    }
    return (s, nil)
}

// Reader wraps another Reader to decode its bytes.
//
// The Decoder may not be used for any other operation as long as the returned
// Reader is in use.
export function (d: &Decoder).reader(r: io::Reader) -> io::Reader {
    return transform::new_reader(r, d)
}

// An Encoder converts bytes from UTF-8. It implements transform.Transformer.
//
// Each rune that cannot be transcoded will result in an error. In this case,
// the transform will consume all source byte up to, not including the offending
// rune. Transforming source bytes that are not valid UTF-8 will be replaced by
// `\uFFFD`. To return early with an error instead, use transform.Chain to
// preprocess the data with a UTF8Validator.
export struct Encoder {
    export transform::Transformer,
    _: struct {},
}

// Bytes converts bytes from UTF-8. It returns the converted bytes or nil, err if
// any error occurred.
export function (e: &Encoder).bytes(mutable b: [byte]) -> ([byte], Error) {
    let (_tmp, _, err) = transform::bytes(e, b)
    b = _tmp
    if err != nil {
        return (nil, err)
    }
    return (b, nil)
}

// String converts a string from UTF-8. It returns the converted string or
// "", err if any error occurred.
export function (e: &Encoder).string(mutable s: string) -> (string, Error) {
    let (_tmp, _, err) = transform::string_val(e, s)
    s = _tmp
    if err != nil {
        return ("", err)
    }
    return (s, nil)
}

// Writer wraps another Writer to encode its UTF-8 output.
//
// The Encoder may not be used for any other operation as long as the returned
// Writer is in use.
export function (e: &Encoder).writer(w: io::Writer) -> io::Writer {
    return transform::new_writer(w, e)
}

// ASCIISub is the ASCII substitute character, as recommended by
// https://unicode.org/reports/tr36/#Text_Comparison
export const ASCII_SUB = '\x1a'

// Nop is the nop encoding. Its transformed bytes are the same as the source
// bytes; it does not replace invalid UTF-8 sequences.
export let nop: Encoding = Nop {}

struct Nop {
}

export function (self_recv: Nop).new_decoder() -> &Decoder {
    return &Decoder { Transformer: transform::nop }
}

export function (self_recv: Nop).new_encoder() -> &Encoder {
    return &Encoder { Transformer: transform::nop }
}

// Replacement is the replacement encoding. Decoding from the replacement
// encoding yields a single '\uFFFD' replacement rune. Encoding from UTF-8 to
// the replacement encoding yields the same as the source bytes except that
// invalid UTF-8 is converted to '\uFFFD'.
//
// It is defined at http://encoding.spec.whatwg.org/#replacement
export let replacement: Encoding = Replacement {}

struct Replacement {
}

export function (self_recv: Replacement).new_decoder() -> &Decoder {
    return &Decoder { Transformer: ReplacementDecoder {} }
}

export function (self_recv: Replacement).new_encoder() -> &Encoder {
    return &Encoder { Transformer: ReplacementEncoder {} }
}

export function (self_recv: Replacement).id() -> (identifier::MIB, string) {
    return (identifier::REPLACEMENT, "")
}

struct ReplacementDecoder {
    export transform::NopResetter,
}

export function (self_recv: ReplacementDecoder).transform(mutable dst: [byte], src: [byte], at_eof: boolean) -> (integer, integer, Error) {
    let mutable n_dst: integer = 0
    _ = n_dst
    if dst.length() < 3 {
        return (0, 0, transform::err_short_dst)
    }
    if at_eof {
        const FFFD = "\ufffd"
        dst[0] = FFFD[0]
        dst[1] = FFFD[1]
        dst[2] = FFFD[2]
        n_dst = 3
    }
    return (n_dst, src.length(), nil)
}

struct ReplacementEncoder {
    export transform::NopResetter,
}

export function (self_recv: ReplacementEncoder).transform(dst: [byte], src: [byte], at_eof: boolean) -> (integer, integer, Error) {
    let mutable n_dst: integer = 0
    _ = n_dst
    let mutable n_src: integer = 0
    _ = n_src
    let mutable err: Error = nil
    _ = err
    let (mutable r, mutable size) = ((0 as character), 0)
    while n_src < src.length() {
        r = (src[n_src] as character)
        if r < utf8::RUNE_SELF {
            size = 1
        } else {
            (r, size) = utf8::decode_rune(src[n_src..])
            if size == 1 {
                if not at_eof and not utf8::full_rune(src[n_src..]) {
                    err = transform::err_short_src
                    break
                }
                r = '\ufffd'
            }
        }
        if (n_dst + utf8::rune_len(r)) > dst.length() {
            err = transform::err_short_dst
            break
        }
        n_dst += utf8::encode_rune(dst[n_dst..], r)
        n_src += size
    }
    return (n_dst, n_src, err)
}

// HTMLEscapeUnsupported wraps encoders to replace source runes outside the
// repertoire of the destination encoding with HTML escape sequences.
//
// This wrapper exists to comply to URL and HTML forms requiring a
// non-terminating legacy encoder. The produced sequences may lead to data
// loss as they are indistinguishable from legitimate input. To avoid this
// issue, use UTF-8 encodings whenever possible.
export function html_escape_unsupported(e: &Encoder) -> &Encoder {
    return &Encoder { Transformer: &ErrorHandler { Encoder: e, handler: error_to_html } }
}

// ReplaceUnsupported wraps encoders to replace source runes outside the
// repertoire of the destination encoding with an encoding-specific
// replacement.
//
// This wrapper is only provided for backwards compatibility and legacy
// handling. Its use is strongly discouraged. Use UTF-8 whenever possible.
export function replace_unsupported(e: &Encoder) -> &Encoder {
    return &Encoder { Transformer: &ErrorHandler { Encoder: e, handler: error_to_replacement } }
}

struct ErrorHandler {
    export &Encoder,
    handler: (dst: [byte], r: character, err: RepertoireError) -> (integer, boolean),
}

// TODO: consider making this error public in some form.
interface RepertoireError {
    function replacement() -> byte
}

export function (h: ErrorHandler).transform(dst: [byte], src: [byte], at_eof: boolean) -> (integer, integer, Error) {
    let mutable n_dst: integer = 0
    _ = n_dst
    let mutable n_src: integer = 0
    _ = n_src
    let mutable err: Error = nil
    _ = err
    (n_dst, n_src, err) = h.Transformer.transform(dst, src, at_eof)
    while err != nil {
        let (rerr, mutable ok) = try_as<RepertoireError>(err)
        if not ok {
            return (n_dst, n_src, err)
        }
        let (r, sz) = utf8::decode_rune(src[n_src..])
        let (n, _tmp) = h.handler(dst[n_dst..], r, rerr)
        ok = _tmp
        if not ok {
            return (n_dst, n_src, transform::err_short_dst)
        }
        err = nil
        n_dst += n
        {
            n_src += sz
            if n_src < src.length() {
                let mutable dn: integer = 0
                let mutable sn: integer = 0
                (dn, sn, err) = h.Transformer.transform(dst[n_dst..], src[n_src..], at_eof)
                n_dst += dn
                n_src += sn
            }
        }
    }
    return (n_dst, n_src, err)
}

function error_to_html(mutable dst: [byte], r: character, err: RepertoireError) -> (integer, boolean) {
    let mutable n: integer = 0
    _ = n
    let buf = ([byte; 8])::zero()
    let b = strconv::append_uint(buf[..<0], (r as uint64), 10)
    {
        n = b.length() + "&#;".length()
        if n >= dst.length() {
            return (0, false)
        }
    }
    dst[0] = '&'
    dst[1] = '#'
    dst[dst[2..].copy_from(b) + 2] = ';'
    return (n, true)
}

function error_to_replacement(mutable dst: [byte], r: character, err: RepertoireError) -> (integer, boolean) {
    if dst.length() == 0 {
        return (0, false)
    }
    dst[0] = err.replacement()
    return (1, true)
}

// ErrInvalidUTF8 means that a transformer encountered invalid UTF-8.
export let err_invalid_utf8 = errors::new("encoding: invalid UTF-8")

// UTF8Validator is a transformer that returns ErrInvalidUTF8 on the first
// input byte that is not valid UTF-8.
export let utf8_validator: transform::Transformer = Utf8Validator {}

struct Utf8Validator {
    export transform::NopResetter,
}

export function (self_recv: Utf8Validator).transform(mutable dst: [byte], src: [byte], at_eof: boolean) -> (integer, integer, Error) {
    let mutable err: Error = nil
    _ = err
    let mutable n = src.length()
    if n > dst.length() {
        n = dst.length()
    }
    {
        let mutable i = 0
        while i < n {
            {
                let c = src[i]
                if c < utf8::RUNE_SELF {
                    dst[i] = c
                    i += 1
                    continue
                }
            }
            let (_, mutable size) = utf8::decode_rune(src[i..])
            if size == 1 {
                err = err_invalid_utf8
                if not at_eof and not utf8::full_rune(src[i..]) {
                    err = transform::err_short_src
                }
                return (i, i, err)
            }
            if (i + size) > dst.length() {
                return (i, i, transform::err_short_dst)
            }
            while size > 0 {
                dst[i] = src[i]
                i += 1
                size -= 1
            }
        }
    }
    if src.length() > dst.length() {
        err = transform::err_short_dst
    }
    return (n, n, err)
}
