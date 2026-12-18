// Copyright 2014 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

// Package riff implements the Resource Interchange File Format, used by media
// formats such as AVI, WAVE and WEBP.
//
// A RIFF stream contains a sequence of chunks. Each chunk consists of an 8-byte
// header (containing a 4-byte chunk type and a 4-byte chunk length), the chunk
// data (presented as an io.Reader), and some padding bytes.
//
// A detailed description of the format is at
// http://www.tactilemedia.com/info/MCI_Control_Info.html

module riff

import errors
import io
import io.ioutil
import math

let err_missing_padding_byte = errors::new("riff: missing padding byte")
let err_missing_riff_chunk_header = errors::new("riff: missing RIFF chunk header")
let err_list_subchunk_too_long = errors::new("riff: list subchunk too long")
let err_short_chunk_data = errors::new("riff: short chunk data")
let err_short_chunk_header = errors::new("riff: short chunk header")
let err_stale_reader = errors::new("riff: stale reader")

// u32 decodes the first four bytes of b as a little-endian integer.
function u32(b: [byte]) -> uint32 {
    return (b[0] as uint32) | ((b[1] as uint32) << 8) | ((b[2] as uint32) << 16) | ((b[3] as uint32) << 24)
}

const CHUNK_HEADER_SIZE = 8

// FourCC is a four character code.
export type FourCC = [byte; 4]

// LIST is the "LIST" FourCC.
export let list = FourCC { 'L', 'I', 'S', 'T' }

// NewReader returns the RIFF stream's form type, such as "AVI " or "WAVE", and
// its chunks as a *Reader.
export function new_reader(r: io::Reader) -> (FourCC, &Reader, Error) {
    let buf: [byte; CHUNK_HEADER_SIZE] = ([byte; CHUNK_HEADER_SIZE])::zero()
    {
        let (_, mutable err_1) = io::read_full(r, buf[..])
        if err_1 != nil {
            if (err_1 == io::eof) or (err_1 == io::err_unexpected_eof) {
                err_1 = err_missing_riff_chunk_header
            }
            return (FourCC {}, nil, err_1)
        }
    }
    if (buf[0] != 'R') or (buf[1] != 'I') or (buf[2] != 'F') or (buf[3] != 'F') {
        return (FourCC {}, nil, err_missing_riff_chunk_header)
    }
    return new_list_reader(u32(buf[4..]), r)
}

// NewListReader returns a LIST chunk's list type, such as "movi" or "wavl",
// and its chunks as a *Reader.
export function new_list_reader(chunk_len: uint32, chunk_data: io::Reader) -> (FourCC, &Reader, Error) {
    if chunk_len < 4 {
        return (FourCC {}, nil, err_short_chunk_data)
    }
    let mutable z = &Reader { r: chunk_data }
    {
        let (_, mutable err_1) = io::read_full(chunk_data, z.buf[..<4])
        if err_1 != nil {
            if (err_1 == io::eof) or (err_1 == io::err_unexpected_eof) {
                err_1 = err_short_chunk_data
            }
            return (FourCC {}, nil, err_1)
        }
    }
    z.total_len = chunk_len - 4
    return (FourCC { z.buf[0], z.buf[1], z.buf[2], z.buf[3] }, z, nil)
}

// Reader reads chunks from an underlying io.Reader.
export struct Reader {
    r: io::Reader,
    err: Error,
    total_len: uint32,
    chunk_len: uint32,
    chunk_reader: &ChunkReader,
    buf: [byte; CHUNK_HEADER_SIZE],
    padded: boolean,
}

// Next returns the next chunk's ID, length and data. It returns io.EOF if there
// are no more chunks. The io.Reader returned becomes stale after the next Next
// call, and should no longer be used.
//
// It is valid to call Next even if all of the previous chunk's data has not
// been read.
export function (mutable z: &Reader).next() -> (FourCC, uint32, io::Reader, Error) {
    let mutable chunk_id: FourCC = ([byte; 4])::zero()
    _ = chunk_id
    if z.err != nil {
        return (FourCC {}, 0, nil, z.err)
    }
    if z.chunk_len != 0 {
        let want = z.chunk_len
        let mutable got: int64 = 0
        (got, z.err) = io::copy(ioutil::discard, z.chunk_reader)
        if (z.err == nil) and ((got as uint32) != want) {
            z.err = err_short_chunk_data
        }
        if z.err != nil {
            return (FourCC {}, 0, nil, z.err)
        }
    }
    z.chunk_reader = nil
    if z.padded {
        if z.total_len == 0 {
            z.err = err_list_subchunk_too_long
            return (FourCC {}, 0, nil, z.err)
        }
        z.total_len -= 1
        (_, z.err) = io::read_full(z.r, z.buf[..<1])
        if z.err != nil {
            if z.err == io::eof {
                z.err = err_missing_padding_byte
            }
            return (FourCC {}, 0, nil, z.err)
        }
    }
    if z.total_len == 0 {
        z.err = io::eof
        return (FourCC {}, 0, nil, z.err)
    }
    if z.total_len < CHUNK_HEADER_SIZE {
        z.err = err_short_chunk_header
        return (FourCC {}, 0, nil, z.err)
    }
    z.total_len -= CHUNK_HEADER_SIZE
    {
        (_, z.err) = io::read_full(z.r, z.buf[..<CHUNK_HEADER_SIZE])
        if z.err != nil {
            if (z.err == io::eof) or (z.err == io::err_unexpected_eof) {
                z.err = err_short_chunk_header
            }
            return (FourCC {}, 0, nil, z.err)
        }
    }
    chunk_id = FourCC { z.buf[0], z.buf[1], z.buf[2], z.buf[3] }
    z.chunk_len = u32(z.buf[4..])
    if z.chunk_len > z.total_len {
        z.err = err_list_subchunk_too_long
        return (FourCC {}, 0, nil, z.err)
    }
    z.padded = (z.chunk_len & 1) == 1
    z.chunk_reader = &ChunkReader { z: z }
    return (chunk_id, z.chunk_len, z.chunk_reader, nil)
}

struct ChunkReader {
    z: &Reader,
}

export function (c: &ChunkReader).read(p: [byte]) -> (integer, Error) {
    if c != c.z.chunk_reader {
        return (0, err_stale_reader)
    }
    let mutable z = c.z
    if z.err != nil {
        if z.err == io::eof {
            return (0, err_stale_reader)
        }
        return (0, z.err)
    }
    let mutable n = (z.chunk_len as integer)
    if n == 0 {
        return (0, io::eof)
    }
    if n < 0 {
        n = math::MAX_INT32
    }
    if n > p.length() {
        n = p.length()
    }
    let (_tmp, err) = z.r.read(p[..<n])
    n = _tmp
    z.total_len -= (n as uint32)
    z.chunk_len -= (n as uint32)
    if err != io::eof {
        z.err = err
    }
    return (n, err)
}
