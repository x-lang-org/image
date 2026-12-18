// Copyright 2019 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

module ccitt

import encoding.binary
import io

struct BitWriter {
    w: io::Writer,
    order: Order,
    bits: uint64,
    n_bits: uint32,
    bw: uint32,
    bytes: [uint8; 1024],
}

// flushBits copies 64 bits from b.bits to b.bytes. If b.bytes is then full, it
// is written to b.w.
function (mutable b: &BitWriter).flush_bits() -> Error {
    binary::big_endian.put_uint64(b.bytes[b.bw..], b.bits)
    b.bits = 0
    b.n_bits = 0
    b.bw += 8
    if b.bw < (b.bytes.length() as uint32) {
        return nil
    }
    b.bw = 0
    if b.order != MSB {
        reverse_bits_within_bytes(b.bytes[..])
    }
    let (_, err) = b.w.write(b.bytes[..])
    return err
}

// close finalizes a bitcode stream by writing any
// pending bits to bitWriter's underlying io.Writer.
function (mutable b: &BitWriter).close() -> Error {
    if b.n_bits > 0 {
        binary::big_endian.put_uint64(b.bytes[b.bw..], b.bits)
        b.bw += (b.n_bits + 7) >> 3
    }
    if b.order != MSB {
        reverse_bits_within_bytes(b.bytes[..<b.bw])
    }
    let (_, err) = b.w.write(b.bytes[..<b.bw])
    return err
}

// alignToByteBoundary rounds b.nBits up to a multiple of 8.
// If all 64 bits are used, flush them to bitWriter's bytes.
function (mutable b: &BitWriter).align_to_byte_boundary() -> Error {
    {
        b.n_bits = (b.n_bits + 7) & ~(7 as uint32)
        if b.n_bits == 64 {
            return b.flush_bits()
        }
    }
    return nil
}

// writeCode writes a variable length bitcode to b's underlying io.Writer.
function (mutable b: &BitWriter).write_code(bs: BitString) -> Error {
    let bits = bs.bits
    let mutable n_bits = bs.n_bits
    if (64 - b.n_bits) >= n_bits {
        b.bits |= (bits as uint64) << (64 - n_bits - b.n_bits)
        b.n_bits += n_bits
        if b.n_bits == 64 {
            return b.flush_bits()
        }
        return nil
    }
    let i = 64 - b.n_bits
    b.bits |= (bits as uint64) >> (n_bits - i)
    b.n_bits = 64
    {
        let err = b.flush_bits()
        if err != nil {
            return err
        }
    }
    n_bits -= i
    b.bits = (bits as uint64) << (64 - n_bits)
    b.n_bits = n_bits
    return nil
}
