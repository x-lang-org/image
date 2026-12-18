// Copyright 2015 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

// Package internal contains code that is shared among encoding implementations.

module internal

import "golang.org/x/text/encoding"
import "golang.org/x/text/encoding/internal/identifier"
import "golang.org/x/text/transform"

// Encoding is an implementation of the Encoding interface that adds the String
// and ID methods to an existing encoding.
export struct Encoding {
    export encoding::Encoding,
    export name: string `json:"Name" xml:"Name,xdefault"`,
    export mib: identifier::MIB `json:"MIB" xml:"MIB,xdefault"`,
}

// _ verifies that Encoding implements identifier.Interface.
let _: identifier::Interface = (nil as (&Encoding))

export function (e: &Encoding).string() -> string {
    return e.name
}

export function (e: &Encoding).id() -> (identifier::MIB, string) {
    return (e.mib, "")
}

// SimpleEncoding is an Encoding that combines two Transformers.
export struct SimpleEncoding {
    export decoder: transform::Transformer `json:"Decoder" xml:"Decoder,xdefault"`,
    export encoder: transform::Transformer `json:"Encoder" xml:"Encoder,xdefault"`,
}

export function (e: &SimpleEncoding).new_decoder() -> &encoding::Decoder {
    return &encoding::Decoder { Transformer: e.decoder }
}

export function (e: &SimpleEncoding).new_encoder() -> &encoding::Encoder {
    return &encoding::Encoder { Transformer: e.encoder }
}

// FuncEncoding is an Encoding that combines two functions returning a new
// Transformer.
export struct FuncEncoding {
    export decoder: () -> transform::Transformer `json:"Decoder" xml:"Decoder,xdefault"`,
    export encoder: () -> transform::Transformer `json:"Encoder" xml:"Encoder,xdefault"`,
}

export function (e: FuncEncoding).new_decoder() -> &encoding::Decoder {
    return &encoding::Decoder { Transformer: e.decoder() }
}

export function (e: FuncEncoding).new_encoder() -> &encoding::Encoder {
    return &encoding::Encoder { Transformer: e.encoder() }
}

// A RepertoireError indicates a rune is not in the repertoire of a destination
// encoding. It is associated with an encoding-specific suggested replacement
// byte.
export type RepertoireError = byte

// Error implements the error interface.
export function (r: RepertoireError).error() -> string {
    return "encoding: rune not supported by encoding."
}

// Replacement returns the replacement string associated with this error.
export function (r: RepertoireError).replacement() -> byte {
    return (r as byte)
}

export let err_ascii_replacement = (encoding::ASCII_SUB as RepertoireError)
