// Copyright 2011 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

module tiff

import fmt
import io
import math
import slices

// buffer buffers an io.Reader to satisfy io.ReaderAt.
struct Buffer {
    r: io::Reader,
    buf: [byte],
}

const FILL_CHUNK_SIZE = 10 << 20

// fill reads data from b.r until the buffer contains at least end bytes.
function (mutable b: &Buffer).fill(end: integer) -> Error {
    let mutable m = b.buf.length()
    while m < end {
        let next = min(end - m, FILL_CHUNK_SIZE)
        b.buf = slices::grow(b.buf, next)
        b.buf = b.buf[..<m + next]
        let (n, err) = io::read_full(b.r, b.buf[m..<m + next])
        m += n
        b.buf = b.buf[..<m]
        if err != nil {
            return err
        }
    }
    return nil
}

export function (b: &Buffer).read_at(p: [byte], off: int64) -> (integer, Error) {
    if off < 0 {
        return (0, fmt::errorf("invalid ReadAt offset %v (bug)", off))
    }
    let end64 = off + (p.length() as int64)
    if (end64 < off) or (end64 > math::MAX_INT) {
        return (0, io::err_unexpected_eof)
    }
    let mutable end = (end64 as integer)
    let err = b.fill(end)
    end = min(end, b.buf.length())
    return (p.copy_from(b.buf[min((off as integer), end)..<end]), err)
}

// Slice returns a slice of the underlying buffer. The slice contains
// n bytes starting at offset off.
export function (b: &Buffer).slice(off: int64, n: int64) -> ([byte], Error) {
    if (off < 0) or (n < 0) {
        return (nil, fmt::errorf("invalid negative input to Slice(%v, %v) (bug)", off, n))
    }
    let end = off + n
    if (end < 0) or (end > math::MAX_INT) {
        return (nil, io::err_unexpected_eof)
    }
    {
        let err = b.fill((end as integer))
        if err != nil {
            return (nil, err)
        }
    }
    return (b.buf[off..<end], nil)
}

// newReaderAt converts an io.Reader into an io.ReaderAt.
function new_reader_at(r: io::Reader) -> io::ReaderAt {
    {
        let (ra, ok) = try_as<io::ReaderAt>(r)
        if ok {
            return ra
        }
    }
    return &Buffer { r: r, buf: ([byte])::with_capacity(1024) }
}
