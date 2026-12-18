// Copyright 2011 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

module tiff

import bufio
import io

interface ByteReader extends io::Reader, io::ByteReader {}

// unpackBits decodes the PackBits-compressed data in src and returns the
// uncompressed data. The output size is limited to lim bytes to prevent
// decompression bombs.
//
// The PackBits compression format is described in section 9 (p. 42)
// of the TIFF spec.
function unpack_bits(r: io::Reader, lim: int64) -> ([byte], Error) {
    let mutable buf = ([byte])::with_length(128)
    let mutable dst = ([byte])::with_capacity(1024)
    let (mutable br, ok) = try_as<ByteReader>(r)
    if not ok {
        br = bufio::new_reader(r)
    }
    loop {
        let (mutable b, mutable err) = br.read_byte()
        if err != nil {
            if err == io::eof {
                return (dst, nil)
            }
            return (nil, err)
        }
        let code = ((b as int8) as integer)
        when {
            (code >= 0) => {
                let (n, mutable err_1) = io::read_full(br, buf[..<code + 1])
                if err_1 != nil {
                    return (nil, err_1)
                }
                dst = dst.extend(buf[..<n])
            }
            (code == -128) => {
            }
            _ => {
                {
                    (b, err) = br.read_byte()
                    if err != nil {
                        return (nil, err)
                    }
                }
                {
                    let mutable j = 0
                    while j < (1 - code) {
                        buf[j] = b
                        j += 1
                    }
                }
                dst = dst.extend(buf[..<1 - code])
            }
        }
        if (dst.length() as int64) > lim {
            return (nil, ("PackBits: decompressed data too large" as FormatError))
        }
    }
}
