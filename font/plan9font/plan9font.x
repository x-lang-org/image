// Copyright 2015 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

// Package plan9font implements font faces for the Plan 9 font and subfont file
// formats. These formats are described at
// https://9p.io/magic/man2html/6/font
//
// # Security Considerations
//
// This package is not hardened against malicious inputs.
// Crashes, excessive CPU or memory consumption, or similar misbehavior
// caused by malicious or corrupt inputs will be handled as ordinary bugs,
// not vulnerabilities.

module plan9font

import bytes
import errors
import fmt
import image
import image.color
import log
import strconv
import strings
import "golang.org/x/image/font"
import "golang.org/x/image/math/fixed"

// fontchar describes one character glyph in a subfont.
//
// For more detail, look for "struct Fontchar" in
// https://9p.io/magic/man2html/2/cachechars
struct Fontchar {
    x: uint32,
    top: uint8,
    bottom: uint8,
    left: int8,
    width: uint8,
}

function parse_fontchars(mutable p: [byte]) -> [Fontchar] {
    let mutable fc = ([Fontchar])::with_length(p.length() / 6)
    for i in 0..<fc.length() {
        fc[i] = Fontchar { x: (p[0] as uint32) | ((p[1] as uint32) << 8), top: (p[2] as uint8), bottom: (p[3] as uint8), left: (p[4] as int8), width: (p[5] as uint8) }
        p = p[6..]
    }
    return fc
}

// subface implements font.Face for a Plan 9 subfont.
struct Subface {
    first_rune: character,
    n: integer,
    height: integer,
    ascent: integer,
    fontchars: [Fontchar],
    img: &image::Alpha,
}

export function (f: &Subface).close() -> Error {
    return nil
}

export function (f: &Subface).kern(r0: character, r1: character) -> fixed::Int26_6 {
    return 0
}

export function (f: &Subface).metrics() -> font::Metrics {
    let (xbounds, _, _) = f.glyph_bounds('x')
    let (hbounds, _, _) = f.glyph_bounds('H')
    return font::Metrics { height: fixed::i(f.height), ascent: fixed::i(f.ascent), descent: fixed::i(f.height - f.ascent), x_height: -xbounds.min.y, cap_height: -hbounds.min.y, caret_slope: image::Point { x: 0, y: 1 } }
}

export function (f: &Subface).glyph(dot: fixed::Point26_6, mutable r: character) -> (image::Rectangle, image::Image, image::Point, fixed::Int26_6, boolean) {
    let mutable dr: image::Rectangle = image::Rectangle {}
    _ = dr
    r -= f.first_rune
    if (r < 0) or (f.n <= (r as integer)) {
        return (image::Rectangle {}, nil, image::Point {}, 0, false)
    }
    let i = &f.fontchars[r + 0]
    let j = &f.fontchars[r + 1]
    let min_x = (((dot.x + 32) as integer) >> 6) + (i.left as integer)
    let min_y = ((((dot.y + 32) as integer) >> 6) + (i.top as integer)) - f.ascent
    dr = image::Rectangle { min: image::Point { x: min_x, y: min_y }, max: image::Point { x: min_x + ((j.x - i.x) as integer), y: (min_y + (i.bottom as integer)) - (i.top as integer) } }
    return (dr, f.img, image::Point { x: (i.x as integer), y: (i.top as integer) }, (i.width as fixed::Int26_6) << 6, true)
}

export function (f: &Subface).glyph_bounds(mutable r: character) -> (fixed::Rectangle26_6, fixed::Int26_6, boolean) {
    let mutable bounds: fixed::Rectangle26_6 = fixed::Rectangle26_6 {}
    _ = bounds
    r -= f.first_rune
    if (r < 0) or (f.n <= (r as integer)) {
        return (fixed::Rectangle26_6 {}, 0, false)
    }
    let i = &f.fontchars[r + 0]
    let j = &f.fontchars[r + 1]
    bounds = fixed::r((i.left as integer), (i.top as integer) - f.ascent, (i.left as integer) + ((j.x - i.x) as integer), (i.bottom as integer) - f.ascent)
    return (bounds, (i.width as fixed::Int26_6) << 6, true)
}

export function (f: &Subface).glyph_advance(mutable r: character) -> (fixed::Int26_6, boolean) {
    r -= f.first_rune
    if (r < 0) or (f.n <= (r as integer)) {
        return (0, false)
    }
    return ((f.fontchars[r].width as fixed::Int26_6) << 6, true)
}

// runeRange maps a single rune range [lo, hi] to a lazily loaded subface. Both
// ends of the range are inclusive.
struct RuneRange {
    lo: character,
    hi: character,
    offset: character,
    rel_filename: string,
    subface: &Subface,
    bad: boolean,
}

// face implements font.Face for a Plan 9 font.
//
// It maps multiple rune ranges to *subface values. Rune ranges may overlap;
// the first match wins.
struct Face {
    height: integer,
    ascent: integer,
    read_file: (rel_filename: string) -> ([byte], Error),
    rune_ranges: [RuneRange],
}

export function (f: &Face).close() -> Error {
    return nil
}

export function (f: &Face).kern(r0: character, r1: character) -> fixed::Int26_6 {
    return 0
}

export function (f: &Face).metrics() -> font::Metrics {
    let (xbounds, _, _) = f.glyph_bounds('x')
    let (hbounds, _, _) = f.glyph_bounds('H')
    return font::Metrics { height: fixed::i(f.height), ascent: fixed::i(f.ascent), descent: fixed::i(f.height - f.ascent), x_height: -xbounds.min.y, cap_height: -hbounds.min.y, caret_slope: image::Point { x: 0, y: 1 } }
}

export function (f: &Face).glyph(dot: fixed::Point26_6, r: character) -> (image::Rectangle, image::Image, image::Point, fixed::Int26_6, boolean) {
    {
        let (s, rr) = f.subface(r)
        if s != nil {
            return s.glyph(dot, rr)
        }
    }
    return (image::Rectangle {}, nil, image::Point {}, 0, false)
}

export function (f: &Face).glyph_bounds(r: character) -> (fixed::Rectangle26_6, fixed::Int26_6, boolean) {
    {
        let (s, rr) = f.subface(r)
        if s != nil {
            return s.glyph_bounds(rr)
        }
    }
    return (fixed::Rectangle26_6 {}, 0, false)
}

export function (f: &Face).glyph_advance(r: character) -> (fixed::Int26_6, boolean) {
    {
        let (s, rr) = f.subface(r)
        if s != nil {
            return s.glyph_advance(rr)
        }
    }
    return (0, false)
}

// For subfont files, if reading the given file name fails, we try appending
// ".n" where n is the log2 of the grayscale depth in bits (so at most 3) and
// then work down to 0. This was done in Plan 9 when antialiased fonts were
// introduced so that the 1-bit displays could keep using the 1-bit forms but
// higher depth displays could use the antialiased forms.
let subfont_suffixes = ([string; 5]) { "", ".3", ".2", ".1", ".0" }

function (f: &Face).read_subfont_file(name: string) -> ([byte], Error) {
    let mutable first_err: Error = nil
    for suffix in subfont_suffixes {
        {
            let (b, err) = f.read_file(name + suffix)
            if err == nil {
                return (b, nil)
            } else if first_err == nil {
                first_err = err
            }
        }
    }
    return (nil, first_err)
}

function (f: &Face).subface(r: character) -> (&Subface, character) {
    for rr in ([character; 2]) { r, '\ufffd' } {
        for i in 0..<f.rune_ranges.length() {
            let mutable x = &f.rune_ranges[i]
            if (rr < x.lo) or (x.hi < rr) or x.bad {
                continue
            }
            if x.subface == nil {
                let (data, mutable err) = f.read_subfont_file(x.rel_filename)
                if err != nil {
                    log::printf("plan9font: couldn't read subfont %q: %v", x.rel_filename, err)
                    x.bad = true
                    continue
                }
                let (sub, _tmp) = parse_subfont(data, x.lo - x.offset)
                err = _tmp
                if err != nil {
                    log::printf("plan9font: couldn't parse subfont %q: %v", x.rel_filename, err)
                    x.bad = true
                    continue
                }
                x.subface = assert_as<&Subface>(sub)
            }
            return (x.subface, rr)
        }
    }
    return (nil, 0)
}

// ParseFont parses a Plan 9 font file. data is the contents of that font file,
// which gives relative filenames for subfont files. readFile returns the
// contents of those subfont files. It is similar to io/ioutil's ReadFile
// function, except that it takes a relative filename instead of an absolute
// one.
export function parse_font(mutable data: [byte], read_file: (rel_filename: string) -> ([byte], Error)) -> (font::Face, Error) {
    let mutable f = &Face { read_file: read_file }
    {
        let mutable first = true
        while data.length() > 0 {
            let i = bytes::index_byte(data, '\n')
            if i < 0 {
                return (nil, errors::new("plan9font: invalid font: no final newline"))
            }
            let row = (data[..<i] as string)
            data = data[i + 1..]
            if first {
                let (height, mutable s, mutable ok) = next_int32(row)
                if not ok {
                    return (nil, fmt::errorf("plan9font: invalid font: invalid header %q", row))
                }
                let (ascent, _tmp, _tmp_1) = next_int32(s)
                s = _tmp
                ok = _tmp_1
                if not ok {
                    return (nil, fmt::errorf("plan9font: invalid font: invalid header %q", row))
                }
                if (height < 0) or (0xffff < height) or (ascent < 0) or (0xffff < ascent) {
                    return (nil, fmt::errorf("plan9font: invalid font: invalid header %q", row))
                }
                (f.height, f.ascent) = ((height as integer), (ascent as integer))
                first = false
                continue
            }
            let (lo, mutable s_1, mutable ok_1) = next_int32(row)
            if not ok_1 {
                return (nil, fmt::errorf("plan9font: invalid font: invalid row %q", row))
            }
            let (hi, _tmp_2, _tmp_3) = next_int32(s_1)
            s_1 = _tmp_2
            ok_1 = _tmp_3
            if not ok_1 {
                return (nil, fmt::errorf("plan9font: invalid font: invalid row %q", row))
            }
            let (offset, _tmp_4, _) = next_int32(s_1)
            s_1 = _tmp_4
            f.rune_ranges = f.rune_ranges.appending(RuneRange { lo: lo, hi: hi, offset: offset, rel_filename: s_1 })
            first = false
        }
    }
    return (f, nil)
}

function next_int32(s: string) -> (int32, string, boolean) {
    let mutable i = 0
    while (i < s.length()) and (s[i] <= ' ') {
        i += 1
    }
    let mutable j = i
    while (j < s.length()) and (s[j] > ' ') {
        j += 1
    }
    let (n, err) = strconv::parse_int(s[i..<j], 0, 32)
    if err != nil {
        return (0, s, false)
    }
    while (j < s.length()) and (s[j] <= ' ') {
        j += 1
    }
    return ((n as int32), s[j..], true)
}

// ParseSubfont parses a Plan 9 subfont file.
//
// firstRune is the first rune in the subfont file. For example, the
// Phonetic.6.0 subfont, containing glyphs in the range U+0250 to U+02E9, would
// set firstRune to '\u0250'.
export function parse_subfont(mutable data: [byte], first_rune: character) -> (font::Face, Error) {
    let (_tmp, m, err) = parse_image(data)
    data = _tmp
    if err != nil {
        return (nil, err)
    }
    if data.length() < (3 * 12) {
        return (nil, errors::new("plan9font: invalid subfont: header too short"))
    }
    let n = atoi(data[0 * 12..])
    let height = atoi(data[1 * 12..])
    let ascent = atoi(data[2 * 12..])
    data = data[3 * 12..]
    if (n < 0) or (height < 0) or (ascent < 0) {
        return (nil, errors::new("plan9font: invalid subfont: dimension too large"))
    } else if data.length() != (6 * (n + 1)) {
        return (nil, errors::new("plan9font: invalid subfont: data length mismatch"))
    }
    let mutable img = image::new_alpha(m.bounds())
    {
        let mutable y = img.rect.min.y
        while y < img.rect.max.y {
            let mutable i = img.pix_offset(img.rect.min.x, y)
            {
                let mutable x = img.rect.min.x
                while x < img.rect.max.x {
                    img.pix[i] = m.at_1(x, y)
                    i += 1
                    x += 1
                }
            }
            y += 1
        }
    }
    return (&Subface { first_rune: first_rune, n: n, height: height, ascent: ascent, fontchars: parse_fontchars(data), img: img }, nil)
}

// plan9Image implements that subset of the Plan 9 image feature set that is
// used by this font file format.
//
// Some features, such as the repl bit and a clip rectangle, are omitted for
// simplicity.
struct Plan9Image {
    depth: integer,
    width: integer,
    rect: image::Rectangle,
    pix: [byte],
}

function (m: &Plan9Image).byteoffset(mutable x: integer, mutable y: integer) -> integer {
    x -= m.rect.min.x
    y -= m.rect.min.y
    let a = y * m.width
    if m.depth < 8 {
        let np = 8 / m.depth
        if x < 0 {
            return a + (((x - np) + 1) / np)
        }
        return a + (x / np)
    }
    return a + (x * (m.depth / 8))
}

export function (m: &Plan9Image).bounds() -> image::Rectangle {
    return m.rect
}

export function (m: &Plan9Image).color_model() -> color::Model {
    return color::alpha_model
}

export function (m: &Plan9Image).at(x: integer, y: integer) -> color::Color {
    if (image::Point { x: x, y: y }).in(m.rect) {
        return color::Alpha { a: m.at_1(x, y) }
    }
    return color::Alpha { a: 0x00 }
}

function (m: &Plan9Image).at_1(x: integer, mutable y: integer) -> uint8 {
    let b = m.pix[m.byteoffset(x, y)]
    when m.depth is {
        1 => {
            let mask = ((1 << ((7 - (x & 7)) as uint8)) as uint8)
            if (b & mask) != 0 {
                return 0xff
            }
            return 0
        }
        2 => {
            let shift = ((x & 3) as uint) << 1
            let mutable y_1 = b << shift
            y_1 &= 0xc0
            y_1 |= y_1 >> 2
            y_1 |= y_1 >> 4
            return y_1
        }
    }
    return 0
}

let compressed = ("compressed\n" as [byte])

function parse_image(mutable data: [byte]) -> ([byte], &Plan9Image, Error) {
    let mutable m: &Plan9Image = nil
    _ = m
    if not bytes::has_prefix(data, compressed) {
        return (nil, nil, errors::new("plan9font: unsupported uncompressed format"))
    }
    data = data[compressed.length()..]
    const HDR_SIZE = 5 * 12
    if data.length() < HDR_SIZE {
        return (nil, nil, errors::new("plan9font: invalid image: header too short"))
    }
    let (hdr, _tmp) = (data[..<HDR_SIZE], data[HDR_SIZE..])
    data = _tmp
    let mutable new_1 = false
    {
        let mutable m_1 = 0
        while m_1 < 10 {
            if hdr[m_1] != ' ' {
                new_1 = true
                break
            }
            m_1 += 1
        }
    }
    if hdr[11] != ' ' {
        return (nil, nil, errors::new("plan9font: invalid image: bad header"))
    }
    if not new_1 {
        return (nil, nil, errors::new("plan9font: unsupported ldepth format"))
    }
    let mutable depth = 0
    {
        let s = strings::trim_space((hdr[..<1 * 12] as string))
        when s is {
            _ => {
                return (nil, nil, fmt::errorf("plan9font: unsupported pixel format %q", s))
            }
            "k1" => {
                depth = 1
            }
            "k2" => {
                depth = 2
            }
        }
    }
    let r = ator(hdr[1 * 12..])
    if (r.min.x < 0) or (r.max.x < 0) or (r.min.y < 0) or (r.max.y < 0) or (r.min.x > r.max.x) or (r.min.y > r.max.y) {
        return (nil, nil, errors::new("plan9font: invalid image: bad rectangle"))
    }
    let width = bytes_per_line(r, depth)
    if (width > 0xffff) or (r.dy() > 0x7fff) {
        return (nil, nil, errors::new("plan9font: unsupported dimensions"))
    }
    m = &Plan9Image { depth: depth, width: width, rect: r, pix: ([byte])::with_length(width * r.dy()) }
    let mutable miny = r.min.y
    while miny != r.max.y {
        if data.length() < (2 * 12) {
            return (nil, nil, errors::new("plan9font: invalid image: data band too short"))
        }
        let maxy = atoi(data[0 * 12..])
        let nb = atoi(data[1 * 12..])
        data = data[2 * 12..]
        if (maxy < 0) or (nb < 0) {
            return (nil, nil, errors::new("plan9font: invalid image: dimension too large"))
        } else if data.length() < nb {
            return (nil, nil, errors::new("plan9font: invalid image: data band length mismatch"))
        }
        let buf = data[..<nb]
        data = data[nb..]
        if (maxy <= miny) or (r.max.y < maxy) {
            return (nil, nil, fmt::errorf("plan9font: bad maxy %d", maxy))
        }
        let mutable rr = r
        rr.min.y = miny
        rr.max.y = maxy
        {
            let err = decompress(m, rr, buf)
            if err != nil {
                return (nil, nil, err)
            }
        }
        miny = maxy
    }
    return (data, m, nil)
}

// Compressed data are sequences of byte codes. If the first byte b has the
// 0x80 bit set, the next (b^0x80)+1 bytes are data. Otherwise, these two bytes
// specify a previous string to repeat.
const COMP_SHORTEST_MATCH = 3
const COMP_WINDOW_SIZE = 1024

let err_decompress_buffer_too_small = errors::new("plan9font: decompress: buffer too small")
let err_decompress_phase_error = errors::new("plan9font: decompress: phase error")

function decompress(mutable m: &Plan9Image, r: image::Rectangle, data: [byte]) -> Error {
    if not r.in(m.rect) {
        return errors::new("plan9font: decompress: bad rectangle")
    }
    let bpl = bytes_per_line(r, m.depth)
    let mutable mem = ([byte])::with_length(COMP_WINDOW_SIZE)
    let mutable memi = 0
    let mutable omemi = -1
    let mutable y = r.min.y
    let mutable linei = m.byteoffset(r.min.x, y)
    let mutable eline = linei + bpl
    let mutable datai = 0
    loop {
        if linei == eline {
            y += 1
            if y == r.max.y {
                break
            }
            linei = m.byteoffset(r.min.x, y)
            eline = linei + bpl
        }
        if datai == data.length() {
            return err_decompress_buffer_too_small
        }
        let c = data[datai]
        datai += 1
        if c >= 128 {
            {
                let mutable cnt = (c - 128) + 1
                while cnt != 0 {
                    if datai == data.length() {
                        return err_decompress_buffer_too_small
                    }
                    if linei == eline {
                        return err_decompress_phase_error
                    }
                    m.pix[linei] = data[datai]
                    linei += 1
                    mem[memi] = data[datai]
                    memi += 1
                    datai += 1
                    if memi == mem.length() {
                        memi = 0
                    }
                    cnt -= 1
                }
            }
        } else {
            if datai == data.length() {
                return err_decompress_buffer_too_small
            }
            let offs = (data[datai] as integer) + (((c as integer) & 3) << 8) + 1
            datai += 1
            if memi < offs {
                omemi = memi + (COMP_WINDOW_SIZE - offs)
            } else {
                omemi = memi - offs
            }
            {
                let mutable cnt_1 = (c >> 2) + COMP_SHORTEST_MATCH
                while cnt_1 != 0 {
                    if linei == eline {
                        return err_decompress_phase_error
                    }
                    m.pix[linei] = mem[omemi]
                    linei += 1
                    mem[memi] = mem[omemi]
                    memi += 1
                    omemi += 1
                    if omemi == mem.length() {
                        omemi = 0
                    }
                    if memi == mem.length() {
                        memi = 0
                    }
                    cnt_1 -= 1
                }
            }
        }
    }
    return nil
}

function ator(b: [byte]) -> image::Rectangle {
    return image::Rectangle { min: atop(b), max: atop(b[2 * 12..]) }
}

function atop(b: [byte]) -> image::Point {
    return image::pt(atoi(b), atoi(b[12..]))
}

function atoi(b: [byte]) -> integer {
    let mutable i = 0
    while (i < b.length()) and (b[i] == ' ') {
        i += 1
    }
    let mutable n = 0
    while (i < b.length()) and ('0' <= b[i]) and (b[i] <= '9') {
        n = ((n * 10) + (b[i] as integer)) - '0'
        if n > 999999 {
            return -1
        }
        i += 1
    }
    return n
}

function bytes_per_line(r: image::Rectangle, depth: integer) -> integer {
    if (depth <= 0) or (32 < depth) {
        panic("invalid depth")
    }
    let mutable l: integer = 0
    if r.min.x >= 0 {
        l = ((r.max.x * depth) + 7) / 8
        l -= (r.min.x * depth) / 8
    } else {
        let t = ((-r.min.x * depth) + 7) / 8
        l = t + (((r.max.x * depth) + 7) / 8)
    }
    return l
}
