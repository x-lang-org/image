// Copyright 2016 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

module sfnt

import bytes
import fmt
import image
import io.ioutil
import path.filepath
import testing
import "golang.org/x/image/font"
import "golang.org/x/image/font/gofont/gobold"
import "golang.org/x/image/font/gofont/gomono"
import "golang.org/x/image/font/gofont/goregular"
import "golang.org/x/image/math/fixed"

function pt(x: fixed::Int26_6, y: fixed::Int26_6) -> fixed::Point26_6 {
    return fixed::Point26_6 { x: x, y: y }
}

function move_to(xa: fixed::Int26_6, ya: fixed::Int26_6) -> Segment {
    return Segment { op: SEGMENT_OP_MOVE_TO, args: ([fixed::Point26_6; 3]) { pt(xa, ya) } }
}

function line_to(xa: fixed::Int26_6, ya: fixed::Int26_6) -> Segment {
    return Segment { op: SEGMENT_OP_LINE_TO, args: ([fixed::Point26_6; 3]) { pt(xa, ya) } }
}

function quad_to(xa: fixed::Int26_6, ya: fixed::Int26_6, xb: fixed::Int26_6, yb: fixed::Int26_6) -> Segment {
    return Segment { op: SEGMENT_OP_QUAD_TO, args: ([fixed::Point26_6; 3]) { pt(xa, ya), pt(xb, yb) } }
}

function cube_to(xa: fixed::Int26_6, ya: fixed::Int26_6, xb: fixed::Int26_6, yb: fixed::Int26_6, xc: fixed::Int26_6, yc: fixed::Int26_6) -> Segment {
    return Segment { op: SEGMENT_OP_CUBE_TO, args: ([fixed::Point26_6; 3]) { pt(xa, ya), pt(xb, yb), pt(xc, yc) } }
}

function translate(dx: fixed::Int26_6, dy: fixed::Int26_6, s: Segment) -> Segment {
    translate_args(&s.args, dx, dy)
    return s
}

function transform(txx: int16, txy: int16, tyx: int16, tyy: int16, dx: fixed::Int26_6, dy: fixed::Int26_6, s: Segment) -> Segment {
    transform_args(&s.args, txx, txy, tyx, tyy, dx, dy)
    return s
}

function check_segments_equal(mutable got: [Segment], want: [Segment]) -> Error {
    for i in 0..<got.length() {
        for j in 0..<got[i].args.length() {
            got[i].args[j].y *= -1
        }
    }
    if got.length() != want.length() {
        return fmt::errorf("got %d elements, want %d\noverall:\ngot  %v\nwant %v", got.length(), want.length(), got, want)
    }
    for (i_1, g) in got {
        {
            let w = want[i_1]
            if g != w {
                return fmt::errorf("element %d:\ngot  %v\nwant %v\noverall:\ngot  %v\nwant %v", i_1, g, w, got, want)
            }
        }
    }
    if got.length() == 0 {
        return nil
    }
    if got[0].op != SEGMENT_OP_MOVE_TO {
        return fmt::errorf("segments do not start with a moveTo")
    }
    let mutable first: fixed::Point26_6 = fixed::Point26_6 {}
    let mutable last: fixed::Point26_6 = fixed::Point26_6 {}
    let mutable first_i: integer = 0
    let check_closed = function(last_i: integer) -> Error {
        if first != last {
            return fmt::errorf("segments[%d:%d] not closed:\nfirst %v\nlast  %v", first_i, last_i, first, last)
        }
        return nil
    }
    for (i_2, g_1) in got {
        when g_1.op is {
            SEGMENT_OP_MOVE_TO => {
                if i_2 != 0 {
                    {
                        let err = check_closed(i_2)
                        if err != nil {
                            return err
                        }
                    }
                }
                (first_i, first, last) = (i_2, g_1.args[0], g_1.args[0])
            }
            SEGMENT_OP_LINE_TO => {
                last = g_1.args[0]
            }
            SEGMENT_OP_QUAD_TO => {
                last = g_1.args[1]
            }
            SEGMENT_OP_CUBE_TO => {
                last = g_1.args[2]
            }
        }
    }
    return check_closed(got.length())
}

export function test_true_type_parse(t: &testing::T) {
    let (f, err) = parse(goregular::ttf)
    if err != nil {
        t.fatalf("Parse: %v", err)
    }
    test_true_type(t, f, goregular::ttf)
}

export function test_true_type_parse_reader_at(t: &testing::T) {
    let (f, err) = parse_reader_at(bytes::new_reader(goregular::ttf))
    if err != nil {
        t.fatalf("ParseReaderAt: %v", err)
    }
    test_true_type(t, f, goregular::ttf)
}

function test_true_type(t: &testing::T, f: &Font, want_src: [byte]) {
    {
        let (got, want) = (f.units_per_em(), (2048 as Units))
        if got != want {
            t.errorf("UnitsPerEm: got %d, want %d", got, want)
        }
    }
    {
        let (got_1, want_1) = (f.num_glyphs(), 650)
        if got_1 <= want_1 {
            t.errorf("NumGlyphs: got %d, want > %d", got_1, want_1)
        }
    }
    let buf = &bytes::Buffer {}
    let (n, err) = f.write_source_to(nil, buf)
    if err != nil {
        t.fatalf("WriteSourceTo: %v", err)
    }
    let got_2 = (n + 3) & ~(3 as int64)
    let have = ((want_src.length() as int64) + 3) & ~(3 as int64)
    if (n > (want_src.length() as int64)) or (got_2 != have) {
        t.fatalf("WriteSourceTo: got %d, want %d (with rounding)", n, want_src.length())
    } else {
        {
            let got_src = buf.bytes()
            if not bytes::equal(got_src, want_src[..<n]) {
                t.fatalf("WriteSourceTo: contents differ")
            }
        }
    }
}

function font_data(name: string) -> [byte] {
    when name is {
        "gobold" => {
            return gobold::ttf
        }
        "gomono" => {
            return gomono::ttf
        }
        "goregular" => {
            return goregular::ttf
        }
    }
    panic("unreachable")
}

export function test_bounds(t: &testing::T) {
    let test_cases = ({string: fixed::Rectangle26_6}) { "gobold": fixed::Rectangle26_6 { min: fixed::Point26_6 { x: -452, y: -2291 }, max: fixed::Point26_6 { x: 2190, y: 492 } }, "gomono": fixed::Rectangle26_6 { min: fixed::Point26_6 { x: 0, y: -2291 }, max: fixed::Point26_6 { x: 1229, y: 432 } }, "goregular": fixed::Rectangle26_6 { min: fixed::Point26_6 { x: -440, y: -2291 }, max: fixed::Point26_6 { x: 2160, y: 543 } } }
    let b: Buffer = Buffer {}
    for (name, want) in test_cases {
        let (f, mutable err) = parse(font_data(name))
        if err != nil {
            t.errorf("Parse(%q): %v", name, err)
            continue
        }
        let ppem = (f.units_per_em() as fixed::Int26_6)
        let (got, _tmp) = f.bounds(&b, ppem, font::HINTING_NONE)
        err = _tmp
        if err != nil {
            t.errorf("name=%q: Bounds: %v", name, err)
            continue
        }
        if got != want {
            t.errorf("name=%q: Bounds: got %v, want %v", name, got, want)
            continue
        }
    }
}

export function test_metrics(t: &testing::T) {
    let (cmap_font, mutable err) = ioutil::read_file(filepath::from_slash("../testdata/cmapTest.ttf"))
    if err != nil {
        t.fatal(err)
    }
    let test_cases = ({string: struct { font: [byte], want: font::Metrics }}) { "goregular": struct { font: [byte], want: font::Metrics } { font: goregular::ttf, want: font::Metrics { height: 2367, ascent: 1935, descent: 432, x_height: 1086, cap_height: 1480, caret_slope: image::Point { x: 0, y: 1 } } }, "cmapTest": struct { font: [byte], want: font::Metrics } { font: cmap_font, want: font::Metrics { height: 1549, ascent: 1365, descent: 0, x_height: 800, cap_height: 800, caret_slope: image::Point { x: 20, y: 100 } } } }
    let b: Buffer = Buffer {}
    for (name, tc) in test_cases {
        let (f, mutable err_1) = parse(tc.font)
        if err_1 != nil {
            t.errorf("name=%q: Parse: %v", name, err_1)
            continue
        }
        let ppem = (f.units_per_em() as fixed::Int26_6)
        let (got, _tmp) = f.metrics(&b, ppem, font::HINTING_NONE)
        err_1 = _tmp
        if err_1 != nil {
            t.errorf("name=%q: Metrics: %v", name, err_1)
            continue
        }
        if got != tc.want {
            t.errorf("name=%q: Metrics: got %v, want %v", name, got, tc.want)
            continue
        }
    }
}

export function test_glyph_bounds(t: &testing::T) {
    let (f, mutable err) = parse(goregular::ttf)
    if err != nil {
        t.fatalf("Parse: %v", err)
    }
    let ppem = (f.units_per_em() as fixed::Int26_6)
    let test_cases = ([struct { r: character, want_bounds: fixed::Rectangle26_6, want_adv: fixed::Int26_6 }]) { struct { r: character, want_bounds: fixed::Rectangle26_6, want_adv: fixed::Int26_6 } { r: ' ', want_bounds: fixed::Rectangle26_6 { min: fixed::Point26_6 { x: 0, y: 0 }, max: fixed::Point26_6 { x: 0, y: 0 } }, want_adv: 569 }, struct { r: character, want_bounds: fixed::Rectangle26_6, want_adv: fixed::Int26_6 } { r: 'A', want_bounds: fixed::Rectangle26_6 { min: fixed::Point26_6 { x: 19, y: -1480 }, max: fixed::Point26_6 { x: 1342, y: 0 } }, want_adv: 1366 }, struct { r: character, want_bounds: fixed::Rectangle26_6, want_adv: fixed::Int26_6 } { r: 'Á', want_bounds: fixed::Rectangle26_6 { min: fixed::Point26_6 { x: 19, y: -1935 }, max: fixed::Point26_6 { x: 1342, y: 0 } }, want_adv: 1366 }, struct { r: character, want_bounds: fixed::Rectangle26_6, want_adv: fixed::Int26_6 } { r: 'Æ', want_bounds: fixed::Rectangle26_6 { min: fixed::Point26_6 { x: 19, y: -1480 }, max: fixed::Point26_6 { x: 1990, y: 0 } }, want_adv: 2048 }, struct { r: character, want_bounds: fixed::Rectangle26_6, want_adv: fixed::Int26_6 } { r: 'i', want_bounds: fixed::Rectangle26_6 { min: fixed::Point26_6 { x: 144, y: -1500 }, max: fixed::Point26_6 { x: 361, y: 0 } }, want_adv: 505 }, struct { r: character, want_bounds: fixed::Rectangle26_6, want_adv: fixed::Int26_6 } { r: 'j', want_bounds: fixed::Rectangle26_6 { min: fixed::Point26_6 { x: -84, y: -1500 }, max: fixed::Point26_6 { x: 387, y: 419 } }, want_adv: 519 }, struct { r: character, want_bounds: fixed::Rectangle26_6, want_adv: fixed::Int26_6 } { r: 'x', want_bounds: fixed::Rectangle26_6 { min: fixed::Point26_6 { x: 28, y: -1086 }, max: fixed::Point26_6 { x: 993, y: 0 } }, want_adv: 1024 } }
    let b: Buffer = Buffer {}
    for tc in test_cases {
        let (gi, mutable err_1) = f.glyph_index(&b, tc.r)
        if err_1 != nil {
            t.errorf("r=%q: %v", tc.r, err_1)
            continue
        }
        let (got_bounds, got_adv, _tmp) = f.glyph_bounds(&b, gi, ppem, font::HINTING_NONE)
        err_1 = _tmp
        if err_1 != nil {
            t.errorf("r=%q: GlyphBounds: %v", tc.r, err_1)
            continue
        }
        if got_bounds != tc.want_bounds {
            t.errorf("r=%q: Bounds: got %#v, want %#v", tc.r, got_bounds, tc.want_bounds)
        }
        if got_adv != tc.want_adv {
            t.errorf("r=%q: Adv: got %#v, want %#v", tc.r, got_adv, tc.want_adv)
        }
    }
}

export function test_glyph_advance(t: &testing::T) {
    let test_cases = ({string: [struct { r: character, want: fixed::Int26_6 }]}) { "gobold": ([struct { r: character, want: fixed::Int26_6 }]) { struct { r: character, want: fixed::Int26_6 } { r: ' ', want: 569 }, struct { r: character, want: fixed::Int26_6 } { r: 'A', want: 1479 }, struct { r: character, want: fixed::Int26_6 } { r: 'Á', want: 1479 }, struct { r: character, want: fixed::Int26_6 } { r: 'Æ', want: 2048 }, struct { r: character, want: fixed::Int26_6 } { r: 'i', want: 592 }, struct { r: character, want: fixed::Int26_6 } { r: 'x', want: 1139 } }, "gomono": ([struct { r: character, want: fixed::Int26_6 }]) { struct { r: character, want: fixed::Int26_6 } { r: ' ', want: 1229 }, struct { r: character, want: fixed::Int26_6 } { r: 'A', want: 1229 }, struct { r: character, want: fixed::Int26_6 } { r: 'Á', want: 1229 }, struct { r: character, want: fixed::Int26_6 } { r: 'Æ', want: 1229 }, struct { r: character, want: fixed::Int26_6 } { r: 'i', want: 1229 }, struct { r: character, want: fixed::Int26_6 } { r: 'x', want: 1229 } }, "goregular": ([struct { r: character, want: fixed::Int26_6 }]) { struct { r: character, want: fixed::Int26_6 } { r: ' ', want: 569 }, struct { r: character, want: fixed::Int26_6 } { r: 'A', want: 1366 }, struct { r: character, want: fixed::Int26_6 } { r: 'Á', want: 1366 }, struct { r: character, want: fixed::Int26_6 } { r: 'Æ', want: 2048 }, struct { r: character, want: fixed::Int26_6 } { r: 'i', want: 505 }, struct { r: character, want: fixed::Int26_6 } { r: 'x', want: 1024 } } }
    let b: Buffer = Buffer {}
    for (name, test_cases1) in test_cases {
        let (f, mutable err) = parse(font_data(name))
        if err != nil {
            t.errorf("Parse(%q): %v", name, err)
            continue
        }
        let ppem = (f.units_per_em() as fixed::Int26_6)
        for tc in test_cases1 {
            let (x, mutable err_1) = f.glyph_index(&b, tc.r)
            if err_1 != nil {
                t.errorf("name=%q, r=%q: GlyphIndex: %v", name, tc.r, err_1)
                continue
            }
            let (got, _tmp) = f.glyph_advance(&b, x, ppem, font::HINTING_NONE)
            err_1 = _tmp
            if err_1 != nil {
                t.errorf("name=%q, r=%q: GlyphAdvance: %v", name, tc.r, err_1)
                continue
            }
            if got != tc.want {
                t.errorf("name=%q, r=%q: GlyphAdvance: got %d, want %d", name, tc.r, got, tc.want)
                continue
            }
        }
    }
}

export function test_go_regular_glyph_index(t: &testing::T) {
    let (f, err) = parse(goregular::ttf)
    if err != nil {
        t.fatalf("Parse: %v", err)
    }
    let test_cases = ([struct { r: character, want: GlyphIndex }]) { struct { r: character, want: GlyphIndex } { r: '\u001f', want: 0 }, struct { r: character, want: GlyphIndex } { r: '\u0200', want: 0 }, struct { r: character, want: GlyphIndex } { r: '\u2000', want: 0 }, struct { r: character, want: GlyphIndex } { r: '\u0020', want: 3 }, struct { r: character, want: GlyphIndex } { r: '\u0021', want: 4 }, struct { r: character, want: GlyphIndex } { r: '\u0022', want: 5 }, struct { r: character, want: GlyphIndex } { r: '\u0023', want: 6 }, struct { r: character, want: GlyphIndex } { r: '\u0024', want: 7 }, struct { r: character, want: GlyphIndex } { r: '\u0025', want: 8 }, struct { r: character, want: GlyphIndex } { r: '\u0026', want: 9 }, struct { r: character, want: GlyphIndex } { r: '\u0027', want: 10 }, struct { r: character, want: GlyphIndex } { r: '\u03bd', want: 413 }, struct { r: character, want: GlyphIndex } { r: '\u03be', want: 414 }, struct { r: character, want: GlyphIndex } { r: '\u03bf', want: 415 }, struct { r: character, want: GlyphIndex } { r: '\u03c0', want: 416 }, struct { r: character, want: GlyphIndex } { r: '\u03c1', want: 417 }, struct { r: character, want: GlyphIndex } { r: '\u03c2', want: 418 } }
    let b: Buffer = Buffer {}
    for tc in test_cases {
        let (got, err_1) = f.glyph_index(&b, tc.r)
        if err_1 != nil {
            t.errorf("r=%q: %v", tc.r, err_1)
            continue
        }
        if got != tc.want {
            t.errorf("r=%q: got %d, want %d", tc.r, got, tc.want)
            continue
        }
    }
}

export function test_glyph_index(t: &testing::T) {
    let (data, err) = ioutil::read_file(filepath::from_slash("../testdata/cmapTest.ttf"))
    if err != nil {
        t.fatal(err)
    }
    for format in ([integer]) { -1, 0, 4, 12 } {
        test_glyph_index_1(t, data, format)
    }
}

function test_glyph_index_1(t: &testing::T, data: [byte], cmap_format: integer) {
    if cmap_format >= 0 {
        let original_supported_cmap_format = supported_cmap_format
        defer function() {
            supported_cmap_format = original_supported_cmap_format
        }()
        supported_cmap_format = function(format: uint16, pid: uint16, psid: uint16) -> boolean {
            return ((format as integer) == cmap_format) and original_supported_cmap_format(format, pid, psid)
        }
    }
    let (f, err) = parse(data)
    if err != nil {
        t.errorf("cmapFormat=%d: %v", cmap_format, err)
        return
    }
    let test_cases = ([struct { r: character, want: GlyphIndex }]) { struct { r: character, want: GlyphIndex } { r: '?', want: 0 }, struct { r: character, want: GlyphIndex } { r: '\ufffd', want: 0 }, struct { r: character, want: GlyphIndex } { r: '\U0001f4a9', want: 0 }, struct { r: character, want: GlyphIndex } { r: '/', want: 0 }, struct { r: character, want: GlyphIndex } { r: '0', want: 3 }, struct { r: character, want: GlyphIndex } { r: '1', want: 4 }, struct { r: character, want: GlyphIndex } { r: '2', want: 5 }, struct { r: character, want: GlyphIndex } { r: '3', want: 0 }, struct { r: character, want: GlyphIndex } { r: '@', want: 0 }, struct { r: character, want: GlyphIndex } { r: 'A', want: 6 }, struct { r: character, want: GlyphIndex } { r: 'B', want: 7 }, struct { r: character, want: GlyphIndex } { r: 'C', want: 0 }, struct { r: character, want: GlyphIndex } { r: '`', want: 0 }, struct { r: character, want: GlyphIndex } { r: 'a', want: 8 }, struct { r: character, want: GlyphIndex } { r: 'b', want: 0 }, struct { r: character, want: GlyphIndex } { r: '\u00fe', want: 0 }, struct { r: character, want: GlyphIndex } { r: '\u00ff', want: 9 }, struct { r: character, want: GlyphIndex } { r: '\u0100', want: 10 }, struct { r: character, want: GlyphIndex } { r: '\u0101', want: 11 }, struct { r: character, want: GlyphIndex } { r: '\u0102', want: 0 }, struct { r: character, want: GlyphIndex } { r: '\u4e2c', want: 0 }, struct { r: character, want: GlyphIndex } { r: '\u4e2d', want: 12 }, struct { r: character, want: GlyphIndex } { r: '\u4e2e', want: 0 }, struct { r: character, want: GlyphIndex } { r: '\U0001f0a0', want: 0 }, struct { r: character, want: GlyphIndex } { r: '\U0001f0a1', want: 13 }, struct { r: character, want: GlyphIndex } { r: '\U0001f0a2', want: 0 }, struct { r: character, want: GlyphIndex } { r: '\U0001f0b0', want: 0 }, struct { r: character, want: GlyphIndex } { r: '\U0001f0b1', want: 14 }, struct { r: character, want: GlyphIndex } { r: '\U0001f0b2', want: 15 }, struct { r: character, want: GlyphIndex } { r: '\U0001f0b3', want: 0 } }
    let b: Buffer = Buffer {}
    for tc in test_cases {
        let mutable want = tc.want
        when {
            ((cmap_format == 0) and (tc.r > '\u007f') and (tc.r != '\u00ff')) => {
                want = 0
            }
            ((cmap_format == 4) and (tc.r > '\uffff')) => {
                want = 0
            }
        }
        let (got, err_1) = f.glyph_index(&b, tc.r)
        if err_1 != nil {
            t.errorf("cmapFormat=%d, r=%q: %v", cmap_format, tc.r, err_1)
            continue
        }
        if got != want {
            t.errorf("cmapFormat=%d, r=%q: got %d, want %d", cmap_format, tc.r, got, want)
            continue
        }
    }
}

export function test_post_script_segments(t: &testing::T) {
    let wants = ([[Segment]]) { ([Segment]) { move_to(50, 0), line_to(450, 0), line_to(450, 533), line_to(50, 533), line_to(50, 0), move_to(100, 50), line_to(100, 483), line_to(400, 483), line_to(400, 50), line_to(100, 50) }, ([Segment]) { move_to(300, 700), cube_to(380, 700, 420, 580, 420, 500), cube_to(420, 350, 390, 100, 300, 100), cube_to(220, 100, 180, 220, 180, 300), cube_to(180, 450, 210, 700, 300, 700), move_to(300, 800), cube_to(200, 800, 100, 580, 100, 400), cube_to(100, 220, 200, 0, 300, 0), cube_to(400, 0, 500, 220, 500, 400), cube_to(500, 580, 400, 800, 300, 800) }, ([Segment]) { move_to(100, 0), line_to(300, 0), line_to(300, 800), line_to(100, 800), line_to(100, 0) }, ([Segment]) { move_to(657, 237), line_to(289, 387), line_to(519, 615), line_to(657, 237), move_to(792, 169), cube_to(867, 263, 926, 502, 791, 665), cube_to(645, 840, 380, 831, 228, 673), cube_to(71, 509, 110, 231, 242, 93), cube_to(369, -39, 641, 18, 722, 93), line_to(802, 3), line_to(864, 83), line_to(792, 169) }, ([Segment]) { move_to(141, 520), line_to(137, 356), line_to(245, 400), line_to(331, 26), line_to(355, 414), line_to(463, 434), line_to(453, 620), line_to(341, 592), line_to(331, 758), line_to(243, 752), line_to(235, 562), line_to(141, 520) } }
    test_segments(t, "CFFTest.otf", wants)
}

export function test_true_type_segments(t: &testing::T) {
    let wants = ([[Segment]]) { ([Segment]) { move_to(68, 0), line_to(68, 1365), line_to(612, 1365), line_to(612, 0), line_to(68, 0), move_to(136, 68), line_to(544, 68), line_to(544, 1297), line_to(136, 1297), line_to(136, 68) }, ([Segment])::with_length(0), ([Segment])::with_length(0), ([Segment]) { move_to(614, 1434), quad_to(369, 1434, 369, 614), quad_to(369, 471, 435, 338), quad_to(502, 205, 614, 205), quad_to(860, 205, 860, 1024), quad_to(860, 1167, 793, 1300), quad_to(727, 1434, 614, 1434), move_to(614, 1638), quad_to(1024, 1638, 1024, 819), quad_to(1024, 0, 614, 0), quad_to(205, 0, 205, 819), quad_to(205, 1638, 614, 1638) }, ([Segment]) { move_to(205, 0), line_to(205, 1638), line_to(614, 1638), line_to(614, 0), line_to(205, 0) }, ([Segment]) { move_to(0, 0), line_to(0, 100), line_to(400, 100), line_to(400, 0), line_to(0, 0) }, ([Segment]) { move_to(0, 0), line_to(0, 100), line_to(400, 100), line_to(400, 0), line_to(0, 0), translate(111, 234, move_to(205, 0)), translate(111, 234, line_to(205, 1638)), translate(111, 234, line_to(614, 1638)), translate(111, 234, line_to(614, 0)), translate(111, 234, line_to(205, 0)) }, ([Segment]) { move_to(0, 0), line_to(0, 100), line_to(400, 100), line_to(400, 0), line_to(0, 0), transform(1 << 13, 0, 0, 1 << 13, 56, 117, move_to(205, 0)), transform(1 << 13, 0, 0, 1 << 13, 56, 117, line_to(205, 1638)), transform(1 << 13, 0, 0, 1 << 13, 56, 117, line_to(614, 1638)), transform(1 << 13, 0, 0, 1 << 13, 56, 117, line_to(614, 0)), transform(1 << 13, 0, 0, 1 << 13, 56, 117, line_to(205, 0)) }, ([Segment]) { move_to(0, 0), line_to(0, 100), line_to(400, 100), line_to(400, 0), line_to(0, 0), transform(3 << 13, 0, 0, 1 << 13, 56, 117, move_to(205, 0)), transform(3 << 13, 0, 0, 1 << 13, 56, 117, line_to(205, 1638)), transform(3 << 13, 0, 0, 1 << 13, 56, 117, line_to(614, 1638)), transform(3 << 13, 0, 0, 1 << 13, 56, 117, line_to(614, 0)), transform(3 << 13, 0, 0, 1 << 13, 56, 117, line_to(205, 0)) }, ([Segment]) { move_to(0, 0), line_to(0, 100), line_to(400, 100), line_to(400, 0), line_to(0, 0), transform(22381, 8192, 5996, 14188, 237, 258, move_to(205, 0)), transform(22381, 8192, 5996, 14188, 237, 258, line_to(205, 1638)), transform(22381, 8192, 5996, 14188, 237, 258, line_to(614, 1638)), transform(22381, 8192, 5996, 14188, 237, 258, line_to(614, 0)), transform(22381, 8192, 5996, 14188, 237, 258, line_to(205, 0)) } }
    test_segments(t, "glyfTest.ttf", wants)
}

function test_segments(t: &testing::T, filename: string, wants: [[Segment]]) {
    let (data, mutable err) = ioutil::read_file(filepath::from_slash("../testdata/" + filename))
    if err != nil {
        t.fatalf("ReadFile: %v", err)
    }
    let (f, _tmp) = parse(data)
    err = _tmp
    if err != nil {
        t.fatalf("Parse: %v", err)
    }
    let ppem = (f.units_per_em() as fixed::Int26_6)
    {
        let ng = f.num_glyphs()
        if ng != wants.length() {
            t.fatalf("NumGlyphs: got %d, want %d", ng, wants.length())
        }
    }
    let b: Buffer = Buffer {}
    for (i, want) in wants {
        let (got, mutable err_1) = f.load_glyph(&b, (i as GlyphIndex), ppem, nil)
        if err_1 != nil {
            t.errorf("i=%d: LoadGlyph: %v", i, err_1)
            continue
        }
        {
            let mutable err_2 = check_segments_equal(got, want)
            if err_2 != nil {
                t.errorf("i=%d: %v", i, err_2)
                continue
            }
        }
    }
    {
        let (_, mutable err_3) = f.load_glyph(nil, 0xffff, ppem, nil)
        if err_3 != err_not_found {
            t.errorf("LoadGlyph(..., 0xffff, ...):\ngot  %v\nwant %v", err_3, err_not_found)
        }
    }
    let (name, _tmp_1) = f.name(nil, NAME_ID_FAMILY)
    err = _tmp_1
    if err != nil {
        t.errorf("Name: %v", err)
    } else {
        {
            let want_1 = filename[..<filename.length() - ".ttf".length()]
            if name != want_1 {
                t.errorf("Name:\ngot  %q\nwant %q", name, want_1)
            }
        }
    }
}

export function test_ppem(t: &testing::T) {
    let (data, mutable err) = ioutil::read_file(filepath::from_slash("../testdata/glyfTest.ttf"))
    if err != nil {
        t.fatalf("ReadFile: %v", err)
    }
    let (f, _tmp) = parse(data)
    err = _tmp
    if err != nil {
        t.fatalf("Parse: %v", err)
    }
    let b: Buffer = Buffer {}
    let (x, _tmp_1) = f.glyph_index(&b, '1')
    err = _tmp_1
    if err != nil {
        t.fatalf("GlyphIndex: %v", err)
    }
    if x == 0 {
        t.fatalf("GlyphIndex: no glyph index found for the rune '1'")
    }
    let test_cases = ([struct { ppem: fixed::Int26_6, want: [Segment] }]) { struct { ppem: fixed::Int26_6, want: [Segment] } { ppem: ((12 << 6) as fixed::Int26_6), want: ([Segment]) { move_to(77, 0), line_to(77, 614), line_to(230, 614), line_to(230, 0), line_to(77, 0) } }, struct { ppem: fixed::Int26_6, want: [Segment] } { ppem: (2048 as fixed::Int26_6), want: ([Segment]) { move_to(205, 0), line_to(205, 1638), line_to(614, 1638), line_to(614, 0), line_to(205, 0) } } }
    for (i, tc) in test_cases {
        let (got, mutable err_1) = f.load_glyph(&b, x, tc.ppem, nil)
        if err_1 != nil {
            t.errorf("i=%d: LoadGlyph: %v", i, err_1)
            continue
        }
        {
            let mutable err_2 = check_segments_equal(got, tc.want)
            if err_2 != nil {
                t.errorf("i=%d: %v", i, err_2)
                continue
            }
        }
    }
}

export function test_post_info(t: &testing::T) {
    let (data, mutable err) = ioutil::read_file(filepath::from_slash("../testdata/glyfTest.ttf"))
    if err != nil {
        t.fatalf("ReadFile: %v", err)
    }
    let (f, _tmp) = parse(data)
    err = _tmp
    if err != nil {
        t.fatalf("Parse: %v", err)
    }
    let post = f.post_table()
    if post.italic_angle != -11.25 {
        t.error("ItalicAngle:", post.italic_angle)
    }
    if post.underline_position != -255 {
        t.error("UnderlinePosition:", post.underline_position)
    }
    if post.underline_thickness != 102 {
        t.error("UnderlineThickness:", post.underline_thickness)
    }
    if post.is_fixed_pitch {
        t.error("IsFixedPitch:", post.is_fixed_pitch)
    }
}

export function test_glyph_name(t: &testing::T) {
    let (f, mutable err) = parse(goregular::ttf)
    if err != nil {
        t.fatalf("Parse: %v", err)
    }
    let test_cases = ([struct { r: character, want: string }]) { struct { r: character, want: string } { r: '\x00', want: "uni0000" }, struct { r: character, want: string } { r: '!', want: "exclam" }, struct { r: character, want: string } { r: 'A', want: "A" }, struct { r: character, want: string } { r: '{', want: "braceleft" }, struct { r: character, want: string } { r: '\u00c4', want: "Adieresis" }, struct { r: character, want: string } { r: '\u2020', want: "dagger" }, struct { r: character, want: string } { r: '\u2660', want: "spade" }, struct { r: character, want: string } { r: '\uf800', want: "gopher" }, struct { r: character, want: string } { r: '\ufffe', want: ".notdef" } }
    let b: Buffer = Buffer {}
    for tc in test_cases {
        let (x, mutable err_1) = f.glyph_index(&b, tc.r)
        if err_1 != nil {
            t.errorf("r=%q: GlyphIndex: %v", tc.r, err_1)
            continue
        }
        let (got, _tmp) = f.glyph_name(&b, x)
        err_1 = _tmp
        if err_1 != nil {
            t.errorf("r=%q: GlyphName: %v", tc.r, err_1)
            continue
        }
        if got != tc.want {
            t.errorf("r=%q: got %q, want %q", tc.r, got, tc.want)
            continue
        }
    }
}

export function test_built_in_post_names(t: &testing::T) {
    let test_cases = ([struct { x: GlyphIndex, want: string }]) { struct { x: GlyphIndex, want: string } { x: 0, want: ".notdef" }, struct { x: GlyphIndex, want: string } { x: 1, want: ".null" }, struct { x: GlyphIndex, want: string } { x: 2, want: "nonmarkingreturn" }, struct { x: GlyphIndex, want: string } { x: 13, want: "asterisk" }, struct { x: GlyphIndex, want: string } { x: 36, want: "A" }, struct { x: GlyphIndex, want: string } { x: 93, want: "z" }, struct { x: GlyphIndex, want: string } { x: 123, want: "ocircumflex" }, struct { x: GlyphIndex, want: string } { x: 202, want: "Edieresis" }, struct { x: GlyphIndex, want: string } { x: 255, want: "Ccaron" }, struct { x: GlyphIndex, want: string } { x: 256, want: "ccaron" }, struct { x: GlyphIndex, want: string } { x: 257, want: "dcroat" }, struct { x: GlyphIndex, want: string } { x: 258, want: "" }, struct { x: GlyphIndex, want: string } { x: 999, want: "" }, struct { x: GlyphIndex, want: string } { x: 0xffff, want: "" } }
    for tc in test_cases {
        if tc.x >= NUM_BUILT_IN_POST_NAMES {
            continue
        }
        let i = built_in_post_names_offsets[tc.x + 0]
        let j = built_in_post_names_offsets[tc.x + 1]
        let got = BUILT_IN_POST_NAMES_DATA[i..<j]
        if got != tc.want {
            t.errorf("x=%d: got %q, want %q", tc.x, got, tc.want)
        }
    }
}
