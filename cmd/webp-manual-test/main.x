// Copyright 2014 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

//x:build ignore

// This build tag means that "go install golang.org/x/image/..." doesn't
// install this manual test. Use "go run main.go" to explicitly run it.

// Program webp-manual-test checks that the Go WEBP library's decodings match
// the C WEBP library's.

module main

import bytes
import encoding.hex
import flag
import fmt
import image
import io
import log
import os
import os.exec
import path.filepath
import sort
import strings
import "golang.org/x/image/webp"

let dwebp = flag::string_val("dwebp", "/usr/bin/dwebp", "path to the dwebp program " + "installed from https://developers.google.com/speed/webp/download")
let testdata = flag::string_val("testdata", "", "path to the libwebp-test-data directory " + "checked out from https://chromium.googlesource.com/webm/libwebp-test-data")

function main() {
    flag::parse()
    {
        let mutable err = check_dwebp()
        if err != nil {
            flag::usage()
            log::fatal(err)
        }
    }
    if *testdata == "" {
        flag::usage()
        log::fatal("testdata flag was not specified")
    }
    let (f, mutable err_1) = os::open(*testdata)
    if err_1 != nil {
        log::fatalf("Open: %v", err_1)
    }
    defer f.close()
    let (names, _tmp) = f.readdirnames(-1)
    err_1 = _tmp
    if err_1 != nil {
        log::fatalf("Readdirnames: %v", err_1)
    }
    sort::strings(names)
    let (mutable n_fail, mutable n_pass) = (0, 0)
    for name in names {
        if not strings::has_suffix(name, "webp") {
            continue
        }
        {
            let mutable err_2 = test(name)
            if err_2 != nil {
                fmt::printf("FAIL\t%s\t%v\n", name, err_2)
                n_fail += 1
            } else {
                fmt::printf("PASS\t%s\n", name)
                n_pass += 1
            }
        }
    }
    fmt::printf("%d PASS, %d FAIL, %d TOTAL\n", n_pass, n_fail, n_pass + n_fail)
    if n_fail != 0 {
        os::exit(1)
    }
}

function check_dwebp() -> Error {
    if *dwebp == "" {
        return fmt::errorf("dwebp flag was not specified")
    }
    {
        let (_, err) = os::stat(*dwebp)
        if err != nil {
            return fmt::errorf("could not find dwebp program at %q", *dwebp)
        }
    }
    let (b, err_1) = exec::command(*dwebp, "-version").output()
    if err_1 != nil {
        return fmt::errorf("could not determine the dwebp program version for %q: %v", *dwebp, err_1)
    }
    {
        let s = (bytes::trim_space(b) as string)
        when s is {
            "0.4.0" | "0.4.1" | "0.4.2" => {
                return fmt::errorf("the dwebp program version %q for %q has a known bug " + "(https://bugs.chromium.org/p/webp/issues/detail?id=239). Please use a newer version.", s, *dwebp)
            }
        }
    }
    return nil
}

// test tests a single WEBP image.
function test(name: string) -> Error {
    let filename = filepath::join(*testdata, name)
    let (f, mutable err) = os::open(filename)
    if err != nil {
        return fmt::errorf("Open: %v", err)
    }
    defer f.close()
    let (got_image, _tmp) = webp::decode(f)
    err = _tmp
    if err != nil {
        return fmt::errorf("Decode: %v", err)
    }
    let (mutable format, mutable encode) = ("-pgm", encode_pgm)
    {
        let (_, lossless) = try_as<&image::NRGBA>(got_image)
        if lossless {
            (format, encode) = ("-pam", encode_pam)
        }
    }
    let (got, _tmp_1) = encode(got_image)
    err = _tmp_1
    if err != nil {
        return fmt::errorf("encode: %v", err)
    }
    let stdout = &bytes::Buffer {}
    let stderr = &bytes::Buffer {}
    let mutable c = exec::command(*dwebp, filename, format, "-o", "/dev/stdout")
    c.stdout = stdout
    c.stderr = stderr
    {
        let mutable err_1 = c.run()
        if err_1 != nil {
            os::stderr.write(stderr.bytes())
            return fmt::errorf("executing dwebp: %v", err_1)
        }
    }
    let want = stdout.bytes()
    if got.length() != want.length() {
        return fmt::errorf("encodings have different length: got %d, want %d", got.length(), want.length())
    }
    for (i, g) in got {
        {
            let w = want[i]
            if g != w {
                return fmt::errorf("encodings differ at position 0x%x: got 0x%02x, want 0x%02x", i, g, w)
            }
        }
    }
    return nil
}

// encodePAM encodes gotImage in the PAM format.
function encode_pam(got_image: image::Image) -> ([byte], Error) {
    let (m, ok) = try_as<&image::NRGBA>(got_image)
    if not ok {
        return (nil, fmt::errorf("lossless image did not decode to an *image.NRGBA"))
    }
    let b = m.bounds()
    let (w, h) = (b.dx(), b.dy())
    let buf = &bytes::Buffer {}
    fmt::fprintf(buf, "P7\nWIDTH %d\nHEIGHT %d\nDEPTH 4\nMAXVAL 255\nTUPLTYPE RGB_ALPHA\nENDHDR\n", w, h)
    {
        let mutable y = b.min.y
        while y < b.max.y {
            let o = m.pix_offset(b.min.x, y)
            buf.write(m.pix[o..<o + (4 * w)])
            y += 1
        }
    }
    return (buf.bytes(), nil)
}

// encodePGM encodes gotImage in the PGM format in the IMC4 layout.
function encode_pgm(got_image: image::Image) -> ([byte], Error) {
    let mutable m: &image::YCbCr = nil
    let mutable ma: &image::NYCbCrA = nil
    when got_image is {
        &image::YCbCr as g => {
            m = g
        }
        &image::NYCbCrA as g => {
            m = &g.y_cb_cr
            ma = g
        }
        _ => {
            return (nil, fmt::errorf("lossy image did not decode to an *image.YCbCr"))
        }
    }
    if m.subsample_ratio != image::Y_CB_CR_SUBSAMPLE_RATIO420 {
        return (nil, fmt::errorf("lossy image did not decode to a 4:2:0 YCbCr"))
    }
    let b = m.bounds()
    let (w, h) = (b.dx(), b.dy())
    let (w2, h2) = ((w + 1) / 2, (h + 1) / 2)
    let (out_w, mutable out_h) = (2 * w2, h + h2)
    if ma != nil {
        out_h += h
    }
    let buf = &bytes::Buffer {}
    fmt::fprintf(buf, "P5\n%d %d\n255\n", out_w, out_h)
    {
        let mutable y = b.min.y
        while y < b.max.y {
            let o = m.y_offset(b.min.x, y)
            buf.write(m.y[o..<o + w])
            if (w & 1) != 0 {
                buf.write_byte(0x00)
            }
            y += 1
        }
    }
    {
        let mutable y_1 = b.min.y
        while y_1 < b.max.y {
            let o_1 = m.c_offset(b.min.x, y_1)
            buf.write(m.cb[o_1..<o_1 + w2])
            buf.write(m.cr[o_1..<o_1 + w2])
            y_1 += 2
        }
    }
    if ma != nil {
        {
            let mutable y_2 = b.min.y
            while y_2 < b.max.y {
                let o_2 = ma.a_offset(b.min.x, y_2)
                buf.write(ma.a[o_2..<o_2 + w])
                if (w & 1) != 0 {
                    buf.write_byte(0x00)
                }
                y_2 += 1
            }
        }
    }
    return (buf.bytes(), nil)
}

// dump can be useful for debugging.
function dump(w: io::Writer, b: [byte]) {
    let h = hex::dumper(w)
    h.write(b)
    h.close()
}
