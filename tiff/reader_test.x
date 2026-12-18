// Copyright 2011 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

module tiff

import bytes
import compress.bzip2
import compress.zlib
import encoding.binary
import encoding.hex
import errors
import fmt
import image
import io
import io.ioutil
import os
import sort
import strings
import testing
import image.png as _

const TESTDATA_DIR = "../testdata/"

// Read makes *buffer implements io.Reader, so that we can pass one to Decode.
export function (self_recv: &Buffer).read(_: [byte]) -> (integer, Error) {
    panic("unimplemented")
}

function load(name: string) -> (image::Image, Error) {
    let (f, mutable err) = os::open(TESTDATA_DIR + name)
    if err != nil {
        return (nil, err)
    }
    defer f.close()
    let mutable r: io::Reader = f
    if strings::has_suffix(name, ".bz2") {
        r = bzip2::new_reader(f)
    }
    let (img, _, _tmp) = image::decode(r)
    err = _tmp
    if err != nil {
        return (nil, err)
    }
    return (img, nil)
}

// TestNoRPS tests decoding an image that has no RowsPerStrip tag. The tag is
// mandatory according to the spec but some software omits it in the case of a
// single strip.
export function test_no_rps(t: &testing::T) {
    let (_, err) = load("no_rps.tiff")
    if err != nil {
        t.fatal(err)
    }
}

// TestNoCompression tests decoding an image that has no Compression tag. This
// tag is mandatory, but most tools interpret a missing value as no
// compression.
export function test_no_compression(t: &testing::T) {
    let (_, err) = load("no_compress.tiff")
    if err != nil {
        t.fatal(err)
    }
}

// TestUnpackBits tests the decoding of PackBits-encoded data.
export function test_unpack_bits(t: &testing::T) {
    let unpack_bits_tests = ([struct { compressed: string, uncompressed: string }]) { struct { compressed: string, uncompressed: string } { compressed: "\xfe\xaa\x02\x80\x00\x2a\xfd\xaa\x03\x80\x00\x2a\x22\xf7\xaa", uncompressed: "\xaa\xaa\xaa\x80\x00\x2a\xaa\xaa\xaa\xaa\x80\x00\x2a\x22\xaa\xaa\xaa\xaa\xaa\xaa\xaa\xaa\xaa\xaa" } }
    for u in unpack_bits_tests {
        let (buf, err) = unpack_bits(strings::new_reader(u.compressed), 1 << 20)
        if err != nil {
            t.fatal(err)
        }
        if (buf as string) != u.uncompressed {
            t.fatalf("unpackBits: want %x, got %x", u.uncompressed, buf)
        }
    }
}

export function test_short_block_data(t: &testing::T) {
    let (mutable b, mutable err) = ioutil::read_file("../testdata/bw-uncompressed.tiff")
    if err != nil {
        t.fatal(err)
    }
    let old = ([byte]) { 0x4c, 0x04 }
    let new_1 = ([byte]) { 0x01, 0x01 }
    let i = bytes::index(b, old)
    if i < 0 {
        t.fatal("could not find \"\\x4c\\x04\" byte count")
    }
    if bytes::contains(b[i + old.length()..], old) {
        t.fatal("too many occurrences of \"\\x4c\\x04\"")
    }
    b[i + 0] = new_1[0]
    b[i + 1] = new_1[1]
    {
        (_, err) = decode(bytes::new_reader(b))
        if err == nil {
            t.fatal("got nil error, want non-nil")
        }
    }
}

export function test_decode_invalid_data_type(t: &testing::T) {
    let (b, mutable err) = ioutil::read_file("../testdata/bw-uncompressed.tiff")
    if err != nil {
        t.fatal(err)
    }
    const OFF = 0x00000454 + 2 + (12 * 1)
    {
        let v = binary::little_endian.uint16(b[OFF..<OFF + 2])
        if v != T_IMAGE_WIDTH {
            t.fatal("could not find ImageWidth tag")
        }
    }
    binary::little_endian.put_uint16(b[OFF + 2..], (lengths.length() as uint16))
    {
        (_, err) = decode(bytes::new_reader(b))
        if err == nil {
            t.fatal("got nil error, want non-nil")
        }
    }
}

function compare(t: &testing::T, img0: image::Image, img1: image::Image) {
    t.helper()
    let b0 = img0.bounds()
    let b1 = img1.bounds()
    if (b0.dx() != b1.dx()) or (b0.dy() != b1.dy()) {
        t.fatalf("wrong image size: want %s, got %s", b0, b1)
    }
    let x1 = b1.min.x - b0.min.x
    let y1 = b1.min.y - b0.min.y
    {
        let mutable y = b0.min.y
        while y < b0.max.y {
            {
                let mutable x = b0.min.x
                while x < b0.max.x {
                    let c0 = img0.at(x, y)
                    let c1 = img1.at(x + x1, y + y1)
                    let (r0, g0, b0_1, a0) = c0.rgba()
                    let (r1, g1, b1_1, a1) = c1.rgba()
                    if (r0 != r1) or (g0 != g1) or (b0_1 != b1_1) or (a0 != a1) {
                        t.fatalf("pixel at (%d, %d) has wrong color: want %v, got %v", x, y, c0, c1)
                    }
                    x += 1
                }
            }
            y += 1
        }
    }
}

// TestDecode tests that decoding a PNG image and a TIFF image result in the
// same pixel data.
export function test_decode(t: &testing::T) {
    let (img0, mutable err) = load("video-001.png")
    if err != nil {
        t.fatal(err)
    }
    let (img1, _tmp) = load("video-001.tiff")
    err = _tmp
    if err != nil {
        t.fatal(err)
    }
    let (img2, _tmp_1) = load("video-001-strip-64.tiff")
    err = _tmp_1
    if err != nil {
        t.fatal(err)
    }
    let (img3, _tmp_2) = load("video-001-tile-64x64.tiff")
    err = _tmp_2
    if err != nil {
        t.fatal(err)
    }
    let (img4, _tmp_3) = load("video-001-16bit.tiff")
    err = _tmp_3
    if err != nil {
        t.fatal(err)
    }
    compare(t, img0, img1)
    compare(t, img0, img2)
    compare(t, img0, img3)
    compare(t, img0, img4)
}

// TestDecodeLZW tests that decoding a PNG image and a LZW-compressed TIFF
// image result in the same pixel data.
export function test_decode_lzw(t: &testing::T) {
    let (img0, mutable err) = load("blue-purple-pink.png")
    if err != nil {
        t.fatal(err)
    }
    let (img1, _tmp) = load("blue-purple-pink.lzwcompressed.tiff")
    err = _tmp
    if err != nil {
        t.fatal(err)
    }
    compare(t, img0, img1)
}

// TestEOF tests that decoding a TIFF image returns io.ErrUnexpectedEOF
// when there are no headers or data is empty
export function test_eof(t: &testing::T) {
    let (_, err) = decode(bytes::new_reader(nil))
    if err != io::err_unexpected_eof {
        t.errorf("Error should be io.ErrUnexpectedEOF on nil but got %v", err)
    }
}

// TestDecodeCCITT tests that decoding a PNG image and a CCITT compressed TIFF
// image result in the same pixel data.
export function test_decode_ccitt(t: &testing::T) {
    for fn in ([string]) { "bw-gopher" } {
        let (img0, mutable err) = load(fn + ".png")
        if err != nil {
            t.fatal(err)
        }
        let (img1, _tmp) = load(fn + "_ccittGroup3.tiff")
        err = _tmp
        if err != nil {
            t.fatal(err)
        }
        compare(t, img0, img1)
        let (img2, _tmp_1) = load(fn + "_ccittGroup4.tiff")
        err = _tmp_1
        if err != nil {
            t.fatal(err)
        }
        compare(t, img0, img2)
    }
}

// TestDecodeTagOrder tests that a malformed image with unsorted IFD entries is
// correctly rejected.
export function test_decode_tag_order(t: &testing::T) {
    let (mutable data, err) = ioutil::read_file("../testdata/video-001.tiff")
    if err != nil {
        t.fatal(err)
    }
    let ifd_offset = (binary::little_endian.uint32(data[4..<8]) as int64)
    {
        let mutable i = ifd_offset + 2
        while i < (ifd_offset + 14) {
            (data[i], data[i + 12]) = (data[i + 12], data[i])
            i += 1
        }
    }
    {
        let (_, _, err_1) = image::decode(bytes::new_reader(data))
        if err_1 == nil {
            t.fatal("got nil error, want non-nil")
        }
    }
}

// TestDecompress tests that decoding some TIFF images that use different
// compression formats result in the same pixel data.
export function test_decompress(t: &testing::T) {
    let decompress_tests = ([string]) { "bw-uncompressed.tiff", "bw-deflate.tiff", "bw-packbits.tiff" }
    let mutable img0: image::Image = nil
    for name in decompress_tests {
        let (img1, err) = load(name)
        if err != nil {
            t.fatalf("decoding %s: %v", name, err)
        }
        if img0 == nil {
            img0 = img1
            continue
        }
        compare(t, img0, img1)
    }
}

function replace(src: [byte], find: string, repl: string) -> ([byte], Error) {
    let remove_spaces = function(r: character) -> character {
        if r != ' ' {
            return r
        }
        return -1
    }
    let (f, mutable err) = hex::decode_string(strings::map(remove_spaces, find))
    if err != nil {
        return (nil, err)
    }
    let (r_1, _tmp) = hex::decode_string(strings::map(remove_spaces, repl))
    err = _tmp
    if err != nil {
        return (nil, err)
    }
    let dst = bytes::replace(src, f, r_1, 1)
    if bytes::equal(dst, src) {
        return (nil, errors::new("replacement failed"))
    }
    return (dst, nil)
}

// TestZeroBitsPerSample tests that an IFD with a bitsPerSample of 0 does not
// cause a crash.
// Issue 10711.
export function test_zero_bits_per_sample(t: &testing::T) {
    let (b0, mutable err) = ioutil::read_file(TESTDATA_DIR + "bw-deflate.tiff")
    if err != nil {
        t.fatal(err)
    }
    let (b1, _tmp) = replace(b0, "02 01 03 00 01 00 00 00 01 00 00 00", "02 01 03 00 01 00 00 00 00 00 00 00")
    err = _tmp
    if err != nil {
        t.fatal(err)
    }
    (_, err) = decode(bytes::new_reader(b1))
    if err == nil {
        t.fatal("Decode with 0 bits per sample: got nil error, want non-nil")
    }
}

// TestTileTooBig tests that we do not panic when a tile is too big compared to
// the data available.
// Issue 10712
export function test_tile_too_big(t: &testing::T) {
    let (b0, mutable err) = ioutil::read_file(TESTDATA_DIR + "video-001-tile-64x64.tiff")
    if err != nil {
        t.fatal(err)
    }
    let (b1, _tmp) = replace(b0, "42 01 03 00 01 00 00 00 40 00 00 00", "42 01 03 00 01 00 00 00 44 00 00 00")
    err = _tmp
    if err != nil {
        t.fatal(err)
    }
    let (b2, _tmp_1) = replace(b1, "3d 01 03 00 01 00 00 00 02 00 00 00", "3d 01 03 00 01 00 00 00 01 00 00 00")
    err = _tmp_1
    if err != nil {
        t.fatal(err)
    }
    (_, err) = decode(bytes::new_reader(b2))
    if err == nil {
        t.fatal("did not expect nil error")
    }
}

// TestZeroSizedImages tests that decoding does not panic when image dimensions
// are zero, and returns a zero-sized image instead.
// Issue 10393.
export function test_zero_sized_images(t: &testing::T) {
    let testsizes = ([struct { w: integer, h: integer }]) { struct { w: integer, h: integer } { w: 0, h: 0 }, struct { w: integer, h: integer } { w: 1, h: 0 }, struct { w: integer, h: integer } { w: 0, h: 1 } }
    for r in testsizes {
        let img = image::new_rgba(image::rect(0, 0, r.w, r.h))
        {
            let err = encode(io::discard, img, nil)
            if err == nil {
                t.errorf("encode w=%d h=%d: success (want error)", r.w, r.h)
            }
        }
        let (enc_1, err_1) = os::read_file(fmt::sprintf("testdata/%vx%v.tiff", r.w, r.h))
        if err_1 != nil {
            t.error(err_1)
            continue
        }
        {
            let (_, err_2) = decode(bytes::new_reader(enc_1))
            if err_2 == nil {
                t.errorf("decode w=%d h=%d: %v", r.w, r.h, err_2)
            }
        }
    }
}

// TestLargeIFDEntry tests that a large IFD entry does not cause Decode to
// panic.
// Issue 10596.
export function test_large_ifd_entry(t: &testing::T) {
    let testdata = "II*\x00\x08\x00\x00\x00\f\x000000000000" + "00000000000000000000" + "00000000000000000000" + "00000000000000000000" + "00000000000000\x17\x01\x04\x00\x01\x00" + "\x00\xc0000000000000000000" + "00000000000000000000" + "00000000000000000000" + "000000"
    let (_, err) = decode(strings::new_reader(testdata))
    if err == nil {
        t.fatal("Decode with large IFD entry: got nil error, want non-nil")
    }
}

export function test_invalid_palette_ref(t: &testing::T) {
    let (contents, err) = ioutil::read_file(TESTDATA_DIR + "invalid-palette-ref.tiff")
    if err != nil {
        t.fatal(err)
    }
    {
        let (_, err_1) = decode(bytes::new_reader(contents))
        if err_1 == nil {
            t.fatal("Decode with invalid palette index: got nil error, want non-nil")
        }
    }
}

// TestLZWHiCodeOverflow tests decoding a 256x256 black image
// which used to cause a panic due to the decoder's hi code overflowing the code table.
export function test_lzw_hi_code_overflow(t: &testing::T) {
    let (img, err) = load("lzw-hi-overflow.tiff.bz2")
    if err != nil {
        t.fatal(err)
    }
    let (g, ok) = try_as<&image::Gray>(img)
    if not ok {
        t.fatalf("got %T, want *image.Gray", img)
    }
    {
        let (got, want) = (g.bounds(), image::rect(0, 0, 256, 256))
        if got != want {
            t.fatalf("bounds: got %v, want %v", got, want)
        }
    }
    for (i, v) in g.pix {
        if v != 0 {
            t.fatalf("pixel %d: got %d, want 0", i, v)
        }
    }
}

// benchmarkDecode benchmarks the decoding of an image.
function benchmark_decode(b: &testing::B, filename: string) {
    b.helper()
    let (contents, err) = ioutil::read_file(TESTDATA_DIR + filename)
    if err != nil {
        b.fatal(err)
    }
    benchmark_decode_data(b, contents)
}

function benchmark_decode_data(b: &testing::B, data: [byte]) {
    b.helper()
    let r = &Buffer { buf: data }
    b.reset_timer()
    {
        let mutable i = 0
        while i < b.n {
            let (_, err) = decode(r)
            if err != nil {
                b.fatal("Decode:", err)
            }
            i += 1
        }
    }
}

export function benchmark_decode_compressed(b: &testing::B) {
    benchmark_decode(b, "video-001.tiff")
}

export function benchmark_decode_uncompressed(b: &testing::B) {
    benchmark_decode(b, "video-001-uncompressed.tiff")
}

export function benchmark_zero_height_tile(b: &testing::B) {
    let enc_1 = binary::big_endian
    let mutable data = new_tiff(enc_1)
    data = append_ifd(data, enc_1, ({uint16: any}) { T_IMAGE_WIDTH: (4294967295 as uint32), T_IMAGE_LENGTH: (0 as uint32), T_TILE_WIDTH: (1 as uint32), T_TILE_LENGTH: (0 as uint32) })
    benchmark_decode_data(b, data)
}

export function benchmark_repeated_oversized_tile_data(b: &testing::B) {
    const IMAGE_WIDTH = 256
    const IMAGE_HEIGHT = 256
    const TILE_WIDTH = 8
    const TILE_LENGTH = 8
    const NUM_TILES = (IMAGE_WIDTH * IMAGE_HEIGHT) / (TILE_WIDTH * TILE_LENGTH)
    let zdata = function() -> [byte] {
        let zbuf: bytes::Buffer = bytes::Buffer {}
        let zw = zlib::new_writer(&zbuf)
        let zeros = ([byte])::with_length(1024)
        {
            let mutable i = 0
            while i < (1 << 16) {
                zw.write(zeros)
                i += 1
            }
        }
        zw.close()
        return zbuf.bytes()
    }()
    let enc_1 = binary::big_endian
    let mutable data = new_tiff(enc_1)
    let zoff = data.length()
    data = data.extend(zdata)
    let mutable tileoffs: [uint32] = nil
    let mutable tilesizes: [uint32] = nil
    {
        let mutable i_1 = 0
        while i_1 < NUM_TILES {
            tileoffs = tileoffs.appending((zoff as uint32))
            tilesizes = tilesizes.appending((zdata.length() as uint32))
            i_1 += 1
        }
    }
    data = append_ifd(data, enc_1, ({uint16: any}) { T_IMAGE_WIDTH: (IMAGE_WIDTH as uint32), T_IMAGE_LENGTH: (IMAGE_HEIGHT as uint32), T_TILE_WIDTH: (TILE_WIDTH as uint32), T_TILE_LENGTH: (TILE_LENGTH as uint32), T_TILE_OFFSETS: tileoffs, T_TILE_BYTE_COUNTS: tilesizes, T_COMPRESSION: (C_DEFLATE as uint16), T_BITS_PER_SAMPLE: ([uint16]) { 16, 16, 16 }, T_PHOTOMETRIC_INTERPRETATION: (P_RGB as uint16) })
    benchmark_decode_data(b, data)
}

interface ByteOrder extends binary::ByteOrder, binary::AppendByteOrder {}

// newTIFF returns the TIFF header.
function new_tiff(enc_1: ByteOrder) -> [byte] {
    let mutable b = ([byte]) { 0, 0, 0, 42, 0, 0, 0, 0 }
    when enc_1.uint16(([byte]) { 1, 0 }) is {
        0x1 => {
            (b[0], b[1]) = ('I', 'I')
        }
        0x100 => {
            (b[0], b[1]) = ('M', 'M')
        }
        _ => {
            panic("odd byte order")
        }
    }
    return b
}

// appendIFD appends an IFD to the TIFF in b,
// updating the IFD location in the header.
function append_ifd(mutable b: [byte], enc_1: ByteOrder, entries: {uint16: any}) -> [byte] {
    let mutable tags: [uint16] = nil
    for (tag, _) in entries {
        tags = tags.appending(tag)
    }
    sort::slice(tags, function(i: integer, j: integer) -> boolean {
        return tags[i] < tags[j]
    })
    let mutable ifd: [byte] = nil
    for tag_1 in tags {
        ifd = enc_1.append_uint16(ifd, tag_1)
        when entries[tag_1] is {
            uint16 as v => {
                ifd = enc_1.append_uint16(ifd, DT_SHORT)
                ifd = enc_1.append_uint32(ifd, 1)
                ifd = enc_1.append_uint16(ifd, v)
                ifd = enc_1.append_uint16(ifd, v)
            }
            uint32 as v => {
                ifd = enc_1.append_uint16(ifd, DT_LONG)
                ifd = enc_1.append_uint32(ifd, 1)
                ifd = enc_1.append_uint32(ifd, v)
            }
            [uint16] as v => {
                ifd = enc_1.append_uint16(ifd, DT_SHORT)
                ifd = enc_1.append_uint32(ifd, (v.length() as uint32))
                when v.length() is {
                    0 => {
                        ifd = enc_1.append_uint32(ifd, 0)
                    }
                    1 => {
                        ifd = enc_1.append_uint16(ifd, v[0])
                        ifd = enc_1.append_uint16(ifd, 0)
                    }
                    _ => {
                        ifd = enc_1.append_uint32(ifd, (b.length() as uint32))
                        for e in v {
                            b = enc_1.append_uint16(b, e)
                        }
                    }
                }
            }
            [uint32] as v => {
                ifd = enc_1.append_uint16(ifd, DT_LONG)
                ifd = enc_1.append_uint32(ifd, (v.length() as uint32))
                when v.length() is {
                    0 => {
                        ifd = enc_1.append_uint32(ifd, 0)
                    }
                    1 => {
                        ifd = enc_1.append_uint32(ifd, v[0])
                    }
                    _ => {
                        ifd = enc_1.append_uint32(ifd, (b.length() as uint32))
                        for e_1 in v {
                            b = enc_1.append_uint32(b, e_1)
                        }
                    }
                }
            }
            _ => {
                let v = entries[tag_1]
                panic(fmt::errorf("unhandled type %T", v))
            }
        }
    }
    enc_1.put_uint32(b[4..<8], (b.length() as uint32))
    b = enc_1.append_uint16(b, (entries.length() as uint16))
    b = b.extend(ifd)
    b = enc_1.append_uint32(b, 0)
    return b
}

// ioReader wraps an io.Reader to hide any io.ReaderAt implementation,
// forcing the tiff package to use the buffer code path.
struct IoReader {
    export io::Reader,
}

// TestDecodeOOMIFDOffset tests that a TIFF with an IFD offset of 0xFFFFFFFF
// does not cause an out-of-memory panic in buffer.fill.
export function test_decode_oomifd_offset(t: &testing::T) {
    for endian in ([struct { name: string, header: [byte] }]) { struct { name: string, header: [byte] } { name: "little-endian", header: ([byte]) { 'I', 'I', 42, 0, 0xff, 0xff, 0xff, 0xff } }, struct { name: string, header: [byte] } { name: "big-endian", header: ([byte]) { 'M', 'M', 0, 42, 0xff, 0xff, 0xff, 0xff } } } {
        t.run(endian.name, function(t_1: &testing::T) {
            let mutable r = IoReader { Reader: bytes::new_reader(endian.header) }
            let (_, mutable err) = decode(r)
            if err == nil {
                t_1.error("Decode with IFD offset 0xFFFFFFFF: got nil error, want non-nil")
            }
            r = IoReader { Reader: bytes::new_reader(endian.header) }
            (_, err) = decode_config(r)
            if err == nil {
                t_1.error("DecodeConfig with IFD offset 0xFFFFFFFF: got nil error, want non-nil")
            }
        })
    }
}

export function test_decode_too_large(t: &testing::T) {
    let tiff_header = ([byte]) { 'I', 'I', 42, 0, 8, 0, 0, 0, 4, 0, 0, 1, 4, 0, 1, 0, 0, 0, 0x00, 0x00, 0x00, 0x7f, 1, 1, 4, 0, 1, 0, 0, 0, 0x00, 0x00, 0x00, 0x7f, 0x11, 0x01, 4, 0, 1, 0, 0, 0, 0, 0, 0, 0, 0x17, 0x01, 4, 0, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0 }
    let (_, mutable err) = decode_config(bytes::new_reader(tiff_header))
    if err == nil {
        t.error("DecodeConfig: got nil error, want non-nil")
    }
    (_, err) = decode(bytes::new_reader(tiff_header))
    if err == nil {
        t.fatal("Decode: got nil error, want non-nil")
    }
}

// TestDecodeSliceOverflow tests that decoding a TIFF with a large strip offset
// does not trigger a slice bounds panic in buffer.Slice.
export function test_decode_slice_overflow(t: &testing::T) {
    let tiff_header = ([byte]) { 'I', 'I', 42, 0, 8, 0, 0, 0, 4, 0, 0, 1, 3, 0, 1, 0, 0, 0, 1, 0, 0, 0, 1, 1, 3, 0, 1, 0, 0, 0, 1, 0, 0, 0, 0x11, 0x01, 4, 0, 1, 0, 0, 0, 0xff, 0xff, 0xff, 0xff, 0x17, 0x01, 4, 0, 1, 0, 0, 0, 10, 0, 0, 0, 0, 0, 0, 0 }
    let r = IoReader { Reader: bytes::new_reader(tiff_header) }
    let (_, err) = decode(r)
    if err == nil {
        t.error("Decode: got nil error, want non-nil")
    }
}

export function test_tile_size_error(t: &testing::T) {
    let enc_1 = binary::big_endian
    let mutable data = new_tiff(enc_1)
    data = append_ifd(data, enc_1, ({uint16: any}) { T_IMAGE_WIDTH: (100 as uint32), T_IMAGE_LENGTH: (100 as uint32), T_TILE_WIDTH: (1024 as uint32), T_TILE_LENGTH: (1025 as uint32), T_TILE_OFFSETS: ([uint32]) { 8 }, T_TILE_BYTE_COUNTS: ([uint32]) { 0 }, T_PHOTOMETRIC_INTERPRETATION: (P_BLACK_IS_ZERO as uint16), T_BITS_PER_SAMPLE: (8 as uint16) })
    let (_, err) = decode(bytes::new_reader(data))
    {
        let want = "tile size exceeds image size"
        if (err == nil) or not strings::contains(err.error(), want) {
            t.fatalf("Decode: got %v, want error containing %q", err, want)
        }
    }
}

export function test_decode_block_data_size_too_large(t: &testing::T) {
    t.run("strip", function(t_1: &testing::T) {
        let enc_1 = binary::big_endian
        let mutable data = new_tiff(enc_1)
        data = append_ifd(data, enc_1, ({uint16: any}) { T_IMAGE_WIDTH: (1 as uint32), T_IMAGE_LENGTH: (1 as uint32), T_STRIP_OFFSETS: ([uint32]) { 8 }, T_STRIP_BYTE_COUNTS: ([uint32]) { 9 }, T_PHOTOMETRIC_INTERPRETATION: (P_BLACK_IS_ZERO as uint16), T_BITS_PER_SAMPLE: (8 as uint16) })
        let (_, err) = decode(bytes::new_reader(data))
        {
            let want = "block data size too large"
            if (err == nil) or not strings::contains(err.error(), want) {
                t_1.fatalf("Decode: got %v, want error containing %q", err, want)
            }
        }
    })
    t.run("tile", function(t_2: &testing::T) {
        let enc_2 = binary::big_endian
        let mutable data_1 = new_tiff(enc_2)
        data_1 = append_ifd(data_1, enc_2, ({uint16: any}) { T_IMAGE_WIDTH: (16 as uint32), T_IMAGE_LENGTH: (16 as uint32), T_TILE_WIDTH: (16 as uint32), T_TILE_LENGTH: (16 as uint32), T_TILE_OFFSETS: ([uint32]) { 8 }, T_TILE_BYTE_COUNTS: ([uint32]) { 2049 }, T_PHOTOMETRIC_INTERPRETATION: (P_BLACK_IS_ZERO as uint16), T_BITS_PER_SAMPLE: (8 as uint16) })
        let (_, err_1) = decode(bytes::new_reader(data_1))
        {
            let want_1 = "block data size too large"
            if (err_1 == nil) or not strings::contains(err_1.error(), want_1) {
                t_2.fatalf("Decode: got %v, want error containing %q", err_1, want_1)
            }
        }
    })
}

export function test_tiled_padding(t: &testing::T) {
    let tests = ([string]) { "gray1", "gray1-invert", "gray8", "gray8-invert", "gray16", "paletted1", "paletted8", "rgb8", "rgb16", "rgba8", "rgba16", "nrgba8", "nrgba16" }
    for filename in tests {
        t.run(filename, function(t_1: &testing::T) {
            let (f, mutable err) = os::open("testdata/tiled-" + filename + ".tiff.bz2")
            if err != nil {
                t_1.fatal(err)
            }
            defer f.close()
            let (img, _, _tmp) = image::decode(bzip2::new_reader(f))
            err = _tmp
            if err != nil {
                t_1.fatal(err)
            }
            const WANTX = 15
            const WANTY = 15
            let bounds = img.bounds()
            if (bounds.dx() != WANTX) or (bounds.dy() != WANTX) {
                t_1.fatalf("Wrong image size: %dx%d, want %dx%d", bounds.dx(), bounds.dy(), WANTX, WANTY)
            }
            for y in 0..<bounds.dy() {
                for x in 0..<bounds.dx() {
                    let (gotr, gotg, gotb, gota) = img.at(x, y).rgba()
                    let mutable wantr: uint32 = 0xffff
                    let mutable wantg: uint32 = 0xffff
                    let mutable wantb: uint32 = 0xffff
                    let mutable wanta: uint32 = 0xffff
                    if x == y {
                        (wantr, wantg, wantb, wanta) = (0, 0, 0, 0xffff)
                    }
                    if (gotr != wantr) or (gotg != wantg) or (gotb != wantb) or (gota != wanta) {
                        t_1.fatalf("(x=%d, y=%d): got RGBA (%v, %v, %v, %v) want (%v, %v, %v, %v)", x, y, gotr, gotg, gotb, gota, wantr, wantg, wantb, wanta)
                    }
                }
            }
        })
    }
}
