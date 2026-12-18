// Copyright 2011 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

module tiff

import io
import strings
import testing

let read_at_tests = ([struct { n: integer, off: int64, s: string, err: Error }]) { struct { n: integer, off: int64, s: string, err: Error } { n: 2, off: 0, s: "ab", err: nil }, struct { n: integer, off: int64, s: string, err: Error } { n: 6, off: 0, s: "abcdef", err: nil }, struct { n: integer, off: int64, s: string, err: Error } { n: 3, off: 3, s: "def", err: nil }, struct { n: integer, off: int64, s: string, err: Error } { n: 3, off: 5, s: "f", err: io::eof }, struct { n: integer, off: int64, s: string, err: Error } { n: 3, off: 6, s: "", err: io::eof } }

export function test_read_at(t: &testing::T) {
    let r = new_reader_at(strings::new_reader("abcdef"))
    let b = ([byte])::with_length(10)
    for test in read_at_tests {
        let (n, err) = r.read_at(b[..<test.n], test.off)
        let s = (b[..<n] as string)
        if (s != test.s) or (err != test.err) {
            t.errorf("buffer.ReadAt(<%v bytes>, %v): got %v, %q; want %v, %q", test.n, test.off, err, s, test.err, test.s)
        }
    }
}
