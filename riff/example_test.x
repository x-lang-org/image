// Copyright 2014 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

module riff_test

import fmt
import io
import io.ioutil
import log
import strings
import "golang.org/x/image/riff"

export function example_reader() {
    let (form_type, r, err) = riff::new_reader(strings::new_reader(data))
    if err != nil {
        log::fatal(err)
    }
    fmt::printf("RIFF(%s)\n", form_type)
    {
        let err_1 = dump(r, ".\t")
        if err_1 != nil {
            log::fatal(err_1)
        }
    }
}

function dump(r: &riff::Reader, indent: string) -> Error {
    loop {
        let (chunk_id, chunk_len, chunk_data, mutable err) = r.next()
        if err == io::eof {
            return nil
        }
        if err != nil {
            return err
        }
        if chunk_id == riff::list {
            let (list_type, list, mutable err_1) = riff::new_list_reader(chunk_len, chunk_data)
            if err_1 != nil {
                return err_1
            }
            fmt::printf("%sLIST(%s)\n", indent, list_type)
            {
                let mutable err_2 = dump(list, indent + ".\t")
                if err_2 != nil {
                    return err_2
                }
            }
            continue
        }
        let (b, _tmp) = ioutil::read_all(chunk_data)
        err = _tmp
        if err != nil {
            return err
        }
        fmt::printf("%s%s %q\n", indent, chunk_id, b)
    }
}

function encode_u32(u: uint32) -> string {
    return (([byte]) { ((u >> 0) as byte), ((u >> 8) as byte), ((u >> 16) as byte), ((u >> 24) as byte) } as string)
}

function encode(chunk_id: string, mutable contents: string) -> string {
    let n = contents.length()
    if (n & 1) == 1 {
        contents += "\x00"
    }
    return chunk_id + encode_u32((n as uint32)) + contents
}

function encode_multi(typ0: string, typ1: string, chunks: [string]...) -> string {
    let mutable n = 4
    for c in chunks {
        n += c.length()
    }
    let mutable s = typ0 + encode_u32((n as uint32)) + typ1
    for c_1 in chunks {
        s += c_1
    }
    return s
}

let d0 = encode("ZERO", "")
let d1 = encode("ONE ", "a")
let d2 = encode("TWO ", "bc")
let d3 = encode("THRE", "def")
let d4 = encode("FOUR", "ghij")
let d5 = encode("FIVE", "klmno")
let d6 = encode("SIX ", "pqrstu")
let l0 = encode_multi("LIST", "GOOD", d1, d5)
let l1 = encode_multi("LIST", "BAD ", d3)
let l2 = encode_multi("LIST", "UGLY", d4, d6)
let l01 = encode_multi("LIST", "META", l0, d0, l1)
let data = encode_multi("RIFF", "ROOT", d0, d1, l01, d2, l2)
