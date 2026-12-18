// Copyright 2011 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

// Package lzw implements the Lempel-Ziv-Welch compressed data format,
// described in T. A. Welch, “A Technique for High-Performance Data
// Compression”, Computer, 17(6) (June 1984), pp 8-19.
//
// In particular, it implements LZW as used by the TIFF file format, including
// an "off by one" algorithmic difference when compared to standard LZW.

module lzw

import bufio
import errors
import fmt
import io

// Order specifies the bit ordering in an LZW data stream.
export type Order = integer

// LSB means Least Significant Bits first, as used in the GIF file format.
export const LSB: Order = 0
// MSB means Most Significant Bits first, as used in the TIFF and PDF
// file formats.
export const MSB: Order = 1

const MAX_WIDTH = 12
const DECODER_INVALID_CODE = 0xffff
const FLUSH_BUFFER = 1 << MAX_WIDTH

// decoder is the state from which the readXxx method converts a byte
// stream into a code stream.
struct Decoder {
    r: io::ByteReader,
    bits: uint32,
    n_bits: uint,
    width: uint,
    read_field: (&Decoder) -> (uint16, Error),
    lit_width: integer,
    err: Error,
    clear: uint16,
    eof: uint16,
    hi: uint16,
    overflow: uint16,
    last: uint16,
    suffix: [uint8; 1 << MAX_WIDTH],
    prefix: [uint16; 1 << MAX_WIDTH],
    output: [byte; (2 * 1) << MAX_WIDTH],
    o: integer,
    to_read: [byte],
}

// readLSB returns the next code for "Least Significant Bits first" data.
function (mutable d: &Decoder).read_lsb() -> (uint16, Error) {
    while d.n_bits < d.width {
        let (x, err) = d.r.read_byte()
        if err != nil {
            return (0, err)
        }
        d.bits |= (x as uint32) << d.n_bits
        d.n_bits += 8
    }
    let code = ((d.bits & ((1 << d.width) - 1)) as uint16)
    d.bits >>= d.width
    d.n_bits -= d.width
    return (code, nil)
}

// readMSB returns the next code for "Most Significant Bits first" data.
function (mutable d: &Decoder).read_msb() -> (uint16, Error) {
    while d.n_bits < d.width {
        let (x, err) = d.r.read_byte()
        if err != nil {
            return (0, err)
        }
        d.bits |= (x as uint32) << (24 - d.n_bits)
        d.n_bits += 8
    }
    let code = ((d.bits >> (32 - d.width)) as uint16)
    d.bits <<= d.width
    d.n_bits -= d.width
    return (code, nil)
}

export function (mutable d: &Decoder).read(b: [byte]) -> (integer, Error) {
    loop {
        if d.to_read.length() > 0 {
            let n = b.copy_from(d.to_read)
            d.to_read = d.to_read[n..]
            return (n, nil)
        }
        if d.err != nil {
            return (0, d.err)
        }
        d.decode()
    }
}

// decode decompresses bytes from r and leaves them in d.toRead.
// read specifies how to decode bytes into codes.
// litWidth is the width in bits of literal codes.
function (mutable d: &Decoder).decode() {
    label 'loop_:
    loop {
        let (code, mutable err) = d.read_field(d)
        if err != nil {
            if err == io::eof {
                err = io::err_unexpected_eof
            }
            d.err = err
            break
        }
        when {
            (code < d.clear) => {
                d.output[d.o] = (code as uint8)
                d.o += 1
                if d.last != DECODER_INVALID_CODE {
                    d.suffix[d.hi] = (code as uint8)
                    d.prefix[d.hi] = d.last
                }
            }
            (code == d.clear) => {
                d.width = 1 + (d.lit_width as uint)
                d.hi = d.eof
                d.overflow = 1 << d.width
                d.last = DECODER_INVALID_CODE
                continue
            }
            (code == d.eof) => {
                d.err = io::eof
                break 'loop_
            }
            (code <= d.hi) => {
                let (mutable c, mutable i) = (code, d.output.length() - 1)
                if (code == d.hi) and (d.last != DECODER_INVALID_CODE) {
                    c = d.last
                    while c >= d.clear {
                        c = d.prefix[c]
                    }
                    d.output[i] = (c as uint8)
                    i -= 1
                    c = d.last
                }
                while c >= d.clear {
                    d.output[i] = d.suffix[c]
                    i -= 1
                    c = d.prefix[c]
                }
                d.output[i] = (c as uint8)
                d.o += d.output[d.o..].copy_from(d.output[i..])
                if d.last != DECODER_INVALID_CODE {
                    d.suffix[d.hi] = (c as uint8)
                    d.prefix[d.hi] = d.last
                }
            }
            _ => {
                d.err = errors::new("lzw: invalid code")
                break 'loop_
            }
        }
        (d.last, d.hi) = (code, d.hi + 1)
        if (d.hi + 1) >= d.overflow {
            if d.width == MAX_WIDTH {
                d.last = DECODER_INVALID_CODE
                d.hi -= 1
            } else {
                d.width += 1
                d.overflow <<= 1
            }
        }
        if d.o >= FLUSH_BUFFER {
            break
        }
    }
    d.to_read = d.output[..<d.o]
    d.o = 0
}

let err_closed = errors::new("lzw: reader/writer is closed")

export function (mutable d: &Decoder).close() -> Error {
    d.err = err_closed
    return nil
}

// NewReader creates a new io.ReadCloser.
// Reads from the returned io.ReadCloser read and decompress data from r.
// If r does not also implement io.ByteReader,
// the decompressor may read more data than necessary from r.
// It is the caller's responsibility to call Close on the ReadCloser when
// finished reading.
// The number of bits to use for literal codes, litWidth, must be in the
// range [2,8] and is typically 8. It must equal the litWidth
// used during compression.
export function new_reader(r: io::Reader, order: Order, lit_width: integer) -> io::ReadCloser {
    let mutable d = &Decoder {}
    when order is {
        LSB => {
            d.read_field = (*Decoder).read_lsb
        }
        MSB => {
            d.read_field = (*Decoder).read_msb
        }
        _ => {
            d.err = errors::new("lzw: unknown order")
            return d
        }
    }
    if (lit_width < 2) or (8 < lit_width) {
        d.err = fmt::errorf("lzw: litWidth %d out of range", lit_width)
        return d
    }
    {
        let (br, ok) = try_as<io::ByteReader>(r)
        if ok {
            d.r = br
        } else {
            d.r = bufio::new_reader(r)
        }
    }
    d.lit_width = lit_width
    d.width = 1 + (lit_width as uint)
    d.clear = (1 as uint16) << (lit_width as uint)
    (d.eof, d.hi) = (d.clear + 1, d.clear + 1)
    d.overflow = (1 as uint16) << d.width
    d.last = DECODER_INVALID_CODE
    return d
}
