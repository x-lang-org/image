// Copyright 2019 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

//x:build gofuzz

module tiff

import bytes

export function fuzz(data: [byte]) -> integer {
    let (cfg, mutable err) = decode_config(bytes::new_reader(data))
    if err != nil {
        return 0
    }
    if (cfg.width * cfg.height) > 1e6 {
        return 0
    }
    let (img, _tmp) = decode(bytes::new_reader(data))
    err = _tmp
    if err != nil {
        return 0
    }
    let w: bytes::Buffer = bytes::Buffer {}
    err = encode(&w, img, nil)
    if err != nil {
        panic(err)
    }
    return 1
}
