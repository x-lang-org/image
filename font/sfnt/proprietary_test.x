// Copyright 2017 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

module sfnt

import errors
import flag
import io.ioutil
import path.filepath
import strconv
import strings
import testing
import "golang.org/x/image/font"
import "golang.org/x/image/math/fixed"

let proprietary = flag::bool_val("proprietary", false, "test proprietary fonts not included in this repository")
let adobe_dir = flag::string_val("adobeDir", "", "directory name for the Adobe proprietary fonts")
let apple_dir = flag::string_val("appleDir", "", "directory name for the Apple proprietary fonts")
let dejavu_dir = flag::string_val("dejavuDir", "", "directory name for the DejaVu proprietary fonts")
let microsoft_dir = flag::string_val("microsoftDir", "/usr/share/fonts/truetype/msttcorefonts", "directory name for the Microsoft proprietary fonts")
let noto_dir = flag::string_val("notoDir", "", "directory name for the Noto proprietary fonts")

export function test_proprietary_adobe_source_code_pro_regular_otf(t: &testing::T) {
    test_proprietary(t, "adobe", "SourceCodePro-Regular.otf", 1500, -1)
}

export function test_proprietary_adobe_source_code_pro_regular_ttf(t: &testing::T) {
    test_proprietary(t, "adobe", "SourceCodePro-Regular.ttf", 1500, -1)
}

export function test_proprietary_adobe_source_han_sans_sc_regular_otf(t: &testing::T) {
    test_proprietary(t, "adobe", "SourceHanSansSC-Regular.otf", 65535, -1)
}

export function test_proprietary_adobe_source_sans_pro_black_otf(t: &testing::T) {
    test_proprietary(t, "adobe", "SourceSansPro-Black.otf", 1900, -1)
}

export function test_proprietary_adobe_source_sans_pro_black_ttf(t: &testing::T) {
    test_proprietary(t, "adobe", "SourceSansPro-Black.ttf", 1900, -1)
}

export function test_proprietary_adobe_source_sans_pro_regular_otf(t: &testing::T) {
    test_proprietary(t, "adobe", "SourceSansPro-Regular.otf", 1900, -1)
}

export function test_proprietary_adobe_source_sans_pro_regular_ttf(t: &testing::T) {
    test_proprietary(t, "adobe", "SourceSansPro-Regular.ttf", 1900, -1)
}

export function test_proprietary_apple_apple_symbols(t: &testing::T) {
    test_proprietary(t, "apple", "Apple Symbols.ttf", 4600, -1)
}

export function test_proprietary_apple_geeza_pro0(t: &testing::T) {
    test_proprietary(t, "apple", "GeezaPro.ttc?0", 1700, -1)
}

export function test_proprietary_apple_geeza_pro1(t: &testing::T) {
    test_proprietary(t, "apple", "GeezaPro.ttc?1", 1700, -1)
}

export function test_proprietary_apple_helvetica0(t: &testing::T) {
    test_proprietary(t, "apple", "Helvetica.dfont?0", 2100, -1)
}

export function test_proprietary_apple_helvetica1(t: &testing::T) {
    test_proprietary(t, "apple", "Helvetica.dfont?1", 2100, -1)
}

export function test_proprietary_apple_helvetica2(t: &testing::T) {
    test_proprietary(t, "apple", "Helvetica.dfont?2", 2100, -1)
}

export function test_proprietary_apple_helvetica3(t: &testing::T) {
    test_proprietary(t, "apple", "Helvetica.dfont?3", 2100, -1)
}

export function test_proprietary_apple_helvetica4(t: &testing::T) {
    test_proprietary(t, "apple", "Helvetica.dfont?4", 1300, -1)
}

export function test_proprietary_apple_helvetica5(t: &testing::T) {
    test_proprietary(t, "apple", "Helvetica.dfont?5", 1300, -1)
}

export function test_proprietary_apple_hiragino0(t: &testing::T) {
    test_proprietary(t, "apple", "ヒラギノ角ゴシック W0.ttc?0", 9000, -1)
}

export function test_proprietary_apple_hiragino1(t: &testing::T) {
    test_proprietary(t, "apple", "ヒラギノ角ゴシック W0.ttc?1", 9000, -1)
}

export function test_proprietary_deja_vu_sans(t: &testing::T) {
    test_proprietary(t, "dejavu", "DejaVuSans.ttf", 3300, -1)
}

export function test_proprietary_deja_vu_sans_extra_light(t: &testing::T) {
    test_proprietary(t, "dejavu", "DejaVuSans-ExtraLight.ttf", 2000, -1)
}

export function test_proprietary_deja_vu_sans_mono(t: &testing::T) {
    test_proprietary(t, "dejavu", "DejaVuSansMono.ttf", 3300, -1)
}

export function test_proprietary_deja_vu_serif(t: &testing::T) {
    test_proprietary(t, "dejavu", "DejaVuSerif.ttf", 3500, -1)
}

export function test_proprietary_microsoft_arial(t: &testing::T) {
    test_proprietary(t, "microsoft", "Arial.ttf", 1200, -1)
}

export function test_proprietary_microsoft_arial_as_a_collection(t: &testing::T) {
    test_proprietary(t, "microsoft", "Arial.ttf?0", 1200, -1)
}

export function test_proprietary_microsoft_comic_sans_ms(t: &testing::T) {
    test_proprietary(t, "microsoft", "Comic_Sans_MS.ttf", 550, -1)
}

export function test_proprietary_microsoft_times_new_roman(t: &testing::T) {
    test_proprietary(t, "microsoft", "Times_New_Roman.ttf", 1200, -1)
}

export function test_proprietary_microsoft_webdings(t: &testing::T) {
    test_proprietary(t, "microsoft", "Webdings.ttf", 200, -1)
}

export function test_proprietary_noto_color_emoji(t: &testing::T) {
    test_proprietary(t, "noto", "NotoColorEmoji.ttf", 2300, -1)
}

export function test_proprietary_noto_sans_regular(t: &testing::T) {
    test_proprietary(t, "noto", "NotoSans-Regular.ttf", 2400, -1)
}

// testProprietary tests that we can load every glyph in the named font.
//
// The exact number of glyphs in the font can differ across its various
// versions, but as a sanity check, there should be at least minNumGlyphs.
//
// While this package is a work-in-progress, not every glyph can be loaded. The
// firstUnsupportedGlyph argument, if non-negative, is the index of the first
// unsupported glyph in the font. This number should increase over time (or set
// negative), as the TODO's in this package are done.
function test_proprietary(t: &testing::T, proprietor: string, filename: string, min_num_glyphs: integer, first_unsupported_glyph: integer) {
    if not *proprietary {
        t.skip("skipping proprietary font test")
    }
    let (mutable basename, mutable font_index, mutable err) = (filename, -1, (nil as Error))
    {
        let mutable i = strings::index_byte(filename, '?')
        if i >= 0 {
            (font_index, err) = strconv::atoi(filename[i + 1..])
            if err != nil {
                t.fatalf("could not parse collection font index from filename %q", filename)
            }
            basename = filename[..<i]
        }
    }
    let mutable dir = ""
    when proprietor is {
        "adobe" => {
            dir = *adobe_dir
        }
        "apple" => {
            dir = *apple_dir
        }
        "dejavu" => {
            dir = *dejavu_dir
        }
        "microsoft" => {
            dir = *microsoft_dir
        }
        "noto" => {
            dir = *noto_dir
        }
        _ => {
            panic("unreachable")
        }
    }
    let (file, _tmp) = ioutil::read_file(filepath::join(dir, basename))
    err = _tmp
    if err != nil {
        t.fatalf("%v\nPerhaps you need to set the -%sDir flag?", err, proprietor)
    }
    let qualified_filename = proprietor + "/" + filename
    let mutable f = (nil as (&Font))
    if font_index >= 0 {
        let (c, mutable err_1) = parse_collection(file)
        if err_1 != nil {
            t.fatalf("ParseCollection: %v", err_1)
        }
        {
            let (want, ok) = proprietary_num_fonts[qualified_filename]
            if ok {
                {
                    let got = c.num_fonts()
                    if got != want {
                        t.fatalf("NumFonts: got %d, want %d", got, want)
                    }
                }
            }
        }
        (f, err_1) = c.font(font_index)
        if err_1 != nil {
            t.fatalf("Font: %v", err_1)
        }
    } else {
        (f, err) = parse(file)
        if err != nil {
            t.fatalf("Parse: %v", err)
        }
    }
    let ppem = (f.units_per_em() as fixed::Int26_6)
    let buf: Buffer = Buffer {}
    let (got_version, _tmp_1) = f.name(&buf, NAME_ID_VERSION)
    err = _tmp_1
    if err != nil {
        t.fatalf("Name(Version): %v", err)
    }
    let want_version = proprietary_versions[qualified_filename]
    if got_version != want_version {
        t.logf("font version provided differs from the one the tests were written against:" + "\ngot  %q\nwant %q", got_version, want_version)
    }
    let (got_full, _tmp_2) = f.name(&buf, NAME_ID_FULL)
    err = _tmp_2
    if err != nil {
        t.fatalf("Name(Full): %v", err)
    }
    let want_full = proprietary_full_names[qualified_filename]
    if got_full != want_full {
        t.fatalf("Name(Full):\ngot  %q\nwant %q", got_full, want_full)
    }
    let num_glyphs = f.num_glyphs()
    if num_glyphs < min_num_glyphs {
        t.fatalf("NumGlyphs: got %d, want at least %d", num_glyphs, min_num_glyphs)
    }
    let mutable i_max = num_glyphs
    if first_unsupported_glyph >= 0 {
        i_max = first_unsupported_glyph
    }
    {
        let (mutable i_1, mutable num_errors) = (0, 0)
        while i_1 < i_max {
            {
                let (_, mutable err_2) = f.load_glyph(&buf, (i_1 as GlyphIndex), ppem, nil)
                if (err_2 != nil) and (err_2 != err_colored_glyph) {
                    t.errorf("LoadGlyph(%d): %v", i_1, err_2)
                    num_errors += 1
                }
            }
            if num_errors == 10 {
                t.fatal("LoadGlyph: too many errors")
            }
            i_1 += 1
        }
    }
    for (r, want_1) in proprietary_glyph_index_test_cases[qualified_filename] {
        let (got_1, mutable err_3) = f.glyph_index(&buf, r)
        if err_3 != nil {
            t.errorf("GlyphIndex(%q): %v", r, err_3)
            continue
        }
        if got_1 != want_1 {
            t.errorf("GlyphIndex(%q): got %d, want %d", r, got_1, want_1)
            continue
        }
    }
    for (r_1, want_2) in proprietary_glyph_test_cases[qualified_filename] {
        let (x, mutable err_4) = f.glyph_index(&buf, r_1)
        if err_4 != nil {
            t.errorf("GlyphIndex(%q): %v", r_1, err_4)
            continue
        }
        let (got_2, _tmp_3) = f.load_glyph(&buf, x, ppem, nil)
        err_4 = _tmp_3
        if err_4 != nil {
            t.errorf("LoadGlyph(%q): %v", r_1, err_4)
            continue
        }
        {
            let mutable err_5 = check_segments_equal(got_2, want_2)
            if err_5 != nil {
                t.errorf("LoadGlyph(%q): %v", r_1, err_5)
                continue
            }
        }
    }
    for (r_2, tc) in proprietary_glyph_bounds_test_cases[qualified_filename] {
        let ppem_1 = (f.units_per_em() as fixed::Int26_6)
        let (x_1, mutable err_6) = f.glyph_index(&buf, r_2)
        if err_6 != nil {
            t.errorf("GlyphIndex(%q): %v", r_2, err_6)
            continue
        }
        let (got_bounds, got_adv, _tmp_4) = f.glyph_bounds(&buf, x_1, ppem_1, font::HINTING_NONE)
        err_6 = _tmp_4
        if err_6 != nil {
            t.errorf("GlyphBounds(%q): %v", r_2, err_6)
            continue
        }
        if got_bounds != tc.want_bounds {
            t.errorf("GlyphBounds(%q): got %#v, want %#v", r_2, got_bounds, tc.want_bounds)
        }
        if got_adv != tc.want_adv {
            t.errorf("GlyphBounds(%q): got %#v, want %#v", r_2, got_adv, tc.want_adv)
        }
    }
    label 'kern_loop:
    for tc_1 in proprietary_kern_test_cases[qualified_filename] {
        let mutable indexes: [GlyphIndex; 2] = ([GlyphIndex; 2])::zero()
        for i_2 in 0..<indexes.length() {
            let (x_2, mutable err_7) = f.glyph_index(&buf, tc_1.runes[i_2])
            if (x_2 == 0) and (err_7 == nil) {
                err_7 = errors::new("no glyph index found")
            }
            if err_7 != nil {
                t.errorf("GlyphIndex(%q): %v", tc_1.runes[0], err_7)
                continue 'kern_loop
            }
            indexes[i_2] = x_2
        }
        let (kern, mutable err_8) = f.kern(&buf, indexes[0], indexes[1], tc_1.ppem, tc_1.hinting)
        if err_8 != nil {
            t.errorf("Kern(%q, %q, ppem=%d, hinting=%v): %v", tc_1.runes[0], tc_1.runes[1], tc_1.ppem, tc_1.hinting, err_8)
            continue
        }
        {
            let got_3 = (kern as Units)
            if got_3 != tc_1.want {
                t.errorf("Kern(%q, %q, ppem=%d, hinting=%v): got %d, want %d", tc_1.runes[0], tc_1.runes[1], tc_1.ppem, tc_1.hinting, got_3, tc_1.want)
                continue
            }
        }
    }
    for (x_3, want_3) in proprietary_fd_select_test_cases[qualified_filename] {
        let (got_4, mutable err_9) = f.cached.glyph_data.fd_select.lookup(f, &buf, x_3)
        if err_9 != nil {
            t.errorf("fdSelect.lookup(%d): %v", x_3, err_9)
            continue
        }
        if got_4 != want_3 {
            t.errorf("fdSelect.lookup(%d): got %d, want %d", x_3, got_4, want_3)
            continue
        }
    }
}

// proprietaryNumFonts holds the expected number of fonts in each collection,
// or 1 for a single font. It is not necessarily an exhaustive list of all
// proprietary fonts tested.
let proprietary_num_fonts = ({string: integer}) { "apple/Helvetica.dfont?0": 6, "apple/ヒラギノ角ゴシック W0.ttc?0": 2, "microsoft/Arial.ttf?0": 1 }

// proprietaryVersions holds the expected version string of each proprietary
// font tested. If third parties such as Adobe or Microsoft update their fonts,
// and the tests subsequently fail, these versions should be updated too.
//
// Updates are expected to be infrequent. For example, as of 2017, the fonts
// installed by the Debian ttf-mscorefonts-installer package have last modified
// times no later than 2001.
let proprietary_versions = ({string: string}) { "adobe/SourceCodePro-Regular.otf": "Version 2.030;PS 1.0;hotconv 16.6.51;makeotf.lib2.5.65220", "adobe/SourceCodePro-Regular.ttf": "Version 2.030;PS 1.000;hotconv 16.6.51;makeotf.lib2.5.65220", "adobe/SourceHanSansSC-Regular.otf": "Version 1.004;PS 1.004;hotconv 1.0.82;makeotf.lib2.5.63406", "adobe/SourceSansPro-Black.otf": "Version 2.020;PS 2.0;hotconv 1.0.86;makeotf.lib2.5.63406", "adobe/SourceSansPro-Black.ttf": "Version 2.020;PS 2.000;hotconv 1.0.86;makeotf.lib2.5.63406", "adobe/SourceSansPro-Regular.otf": "Version 2.020;PS 2.0;hotconv 1.0.86;makeotf.lib2.5.63406", "adobe/SourceSansPro-Regular.ttf": "Version 2.020;PS 2.000;hotconv 1.0.86;makeotf.lib2.5.63406", "apple/Apple Symbols.ttf": "12.0d3e10", "apple/GeezaPro.ttc?0": "12.0d1e3", "apple/GeezaPro.ttc?1": "12.0d1e3", "apple/Helvetica.dfont?0": "12.0d1e3", "apple/Helvetica.dfont?1": "12.0d1e3", "apple/Helvetica.dfont?2": "12.0d1e3", "apple/Helvetica.dfont?3": "12.0d1e3", "apple/Helvetica.dfont?4": "12.0d1e3", "apple/Helvetica.dfont?5": "12.0d1e3", "apple/ヒラギノ角ゴシック W0.ttc?0": "11.0d7e1", "apple/ヒラギノ角ゴシック W0.ttc?1": "11.0d7e1", "dejavu/DejaVuSans-ExtraLight.ttf": "Version 2.37", "dejavu/DejaVuSans.ttf": "Version 2.37", "dejavu/DejaVuSansMono.ttf": "Version 2.37", "dejavu/DejaVuSerif.ttf": "Version 2.37", "microsoft/Arial.ttf": "Version 2.82", "microsoft/Arial.ttf?0": "Version 2.82", "microsoft/Comic_Sans_MS.ttf": "Version 2.10", "microsoft/Times_New_Roman.ttf": "Version 2.82", "microsoft/Webdings.ttf": "Version 1.03", "noto/NotoColorEmoji.ttf": "Version 1.33", "noto/NotoSans-Regular.ttf": "Version 1.06" }

// proprietaryFullNames holds the expected full name of each proprietary font
// tested.
let proprietary_full_names = ({string: string}) { "adobe/SourceCodePro-Regular.otf": "Source Code Pro", "adobe/SourceCodePro-Regular.ttf": "Source Code Pro", "adobe/SourceHanSansSC-Regular.otf": "Source Han Sans SC Regular", "adobe/SourceSansPro-Black.otf": "Source Sans Pro Black", "adobe/SourceSansPro-Black.ttf": "Source Sans Pro Black", "adobe/SourceSansPro-Regular.otf": "Source Sans Pro", "adobe/SourceSansPro-Regular.ttf": "Source Sans Pro", "apple/Apple Symbols.ttf": "Apple Symbols", "apple/GeezaPro.ttc?0": "Geeza Pro Regular", "apple/GeezaPro.ttc?1": "Geeza Pro Bold", "apple/Helvetica.dfont?0": "Helvetica", "apple/Helvetica.dfont?1": "Helvetica Bold", "apple/Helvetica.dfont?2": "Helvetica Oblique", "apple/Helvetica.dfont?3": "Helvetica Bold Oblique", "apple/Helvetica.dfont?4": "Helvetica Light", "apple/Helvetica.dfont?5": "Helvetica Light Oblique", "apple/ヒラギノ角ゴシック W0.ttc?0": "Hiragino Sans W0", "apple/ヒラギノ角ゴシック W0.ttc?1": ".Hiragino Kaku Gothic Interface W0", "dejavu/DejaVuSans-ExtraLight.ttf": "DejaVu Sans ExtraLight", "dejavu/DejaVuSans.ttf": "DejaVu Sans", "dejavu/DejaVuSansMono.ttf": "DejaVu Sans Mono", "dejavu/DejaVuSerif.ttf": "DejaVu Serif", "microsoft/Arial.ttf": "Arial", "microsoft/Arial.ttf?0": "Arial", "microsoft/Comic_Sans_MS.ttf": "Comic Sans MS", "microsoft/Times_New_Roman.ttf": "Times New Roman", "microsoft/Webdings.ttf": "Webdings", "noto/NotoColorEmoji.ttf": "Noto Color Emoji", "noto/NotoSans-Regular.ttf": "Noto Sans" }

// proprietaryGlyphIndexTestCases hold a sample of each font's rune to glyph
// index cmap. The numerical values can be verified by running the ttx tool.
let proprietary_glyph_index_test_cases = ({string: {character: GlyphIndex}}) { "adobe/SourceCodePro-Regular.otf": ({character: GlyphIndex}) { '\u0030': 877, '\u0041': 2, '\u0061': 28, '\u0104': 64, '\u0125': 323, '\u01f4': 111, '\u03a3': 623, '\u2569': 1500, '\U0001f100': 0 }, "adobe/SourceCodePro-Regular.ttf": ({character: GlyphIndex}) { '\u0030': 877, '\u0041': 2, '\u01f4': 111 }, "adobe/SourceHanSansSC-Regular.otf": ({character: GlyphIndex}) { '\u0030': 17, '\u0041': 34, '\u00d7': 150, '\u1100': 365, '\u25ca': 1254, '\u2e9c': 1359, '\u304b': 1463, '\u4e2d': 9893, '\ua960': 47537, '\ufb00': 58919, '\uffee': 59213, '\U0001f100': 59214, '\U0001f248': 59449, '\U0002f9f4': 61768 }, "adobe/SourceSansPro-Regular.otf": ({character: GlyphIndex}) { '\u0041': 2, '\u03a3': 592, '\u0435': 999, '\u2030': 1728 }, "adobe/SourceSansPro-Regular.ttf": ({character: GlyphIndex}) { '\u0041': 2, '\u03a3': 592, '\u0435': 999, '\u2030': 1728 }, "apple/Helvetica.dfont?0": ({character: GlyphIndex}) { '\u0041': 36, '\u00f1': 120, '\u0401': 473, '\u200d': 611, '\u20ab': 1743, '\u2229': 0, '\u04e9': 1208, '\U0001f100': 0 }, "dejavu/DejaVuSerif.ttf": ({character: GlyphIndex}) { '\u0041': 36, '\u1e00': 1418 }, "microsoft/Arial.ttf": ({character: GlyphIndex}) { '\u0041': 36, '\u00f1': 120, '\u0401': 556, '\u200d': 745, '\u20ab': 1150, '\u2229': 320, '\u04e9': 1319, '\U0001f100': 0 }, "microsoft/Comic_Sans_MS.ttf": ({character: GlyphIndex}) { '\u0041': 36, '\u03af': 573 }, "microsoft/Times_New_Roman.ttf": ({character: GlyphIndex}) { '\u0041': 36, '\u0042': 37, '\u266a': 392, '\uf041': 0, '\uf042': 0 }, "microsoft/Webdings.ttf": ({character: GlyphIndex}) { '\u0041': 0, '\u0042': 0, '\u266a': 0, '\uf041': 36, '\uf042': 37 } }

// proprietaryGlyphTestCases hold a sample of each font's glyph vectors. The
// numerical values can be verified by running the ttx tool, remembering that:
//   - for PostScript glyphs, ttx coordinates are relative.
//   - for TrueType glyphs, ttx coordinates are absolute, and consecutive
//     off-curve points implies an on-curve point at the midpoint.
let proprietary_glyph_test_cases = ({string: {character: [Segment]}}) { "adobe/SourceHanSansSC-Regular.otf": ({character: [Segment]}) { '!': ([Segment]) { move_to(130, 221), line_to(193, 221), line_to(205, 645), line_to(208, 749), line_to(115, 749), line_to(118, 645), line_to(130, 221), move_to(161, -13), cube_to(198, -13, 227, 15, 227, 56), cube_to(227, 97, 198, 127, 161, 127), cube_to(125, 127, 95, 97, 95, 56), cube_to(95, 15, 125, -13, 161, -13) }, '二': ([Segment]) { move_to(144, 693), line_to(144, 614), line_to(857, 614), line_to(857, 693), line_to(144, 693), move_to(60, 104), line_to(60, 23), line_to(941, 23), line_to(941, 104), line_to(60, 104) } }, "adobe/SourceSansPro-Black.otf": ({character: [Segment]}) { '¤': ([Segment]) { move_to(102, 76), line_to(173, 147), cube_to(204, 134, 237, 128, 270, 128), cube_to(302, 128, 336, 134, 367, 147), line_to(438, 76), line_to(523, 161), line_to(462, 221), cube_to(483, 251, 496, 287, 496, 330), cube_to(496, 372, 484, 408, 463, 437), line_to(523, 497), line_to(438, 582), line_to(368, 512), cube_to(337, 525, 303, 532, 270, 532), cube_to(237, 532, 203, 525, 172, 512), line_to(102, 582), line_to(17, 497), line_to(76, 437), cube_to(56, 408, 44, 372, 44, 330), cube_to(44, 287, 56, 251, 77, 221), line_to(17, 161), line_to(102, 76), move_to(270, 246), cube_to(228, 246, 196, 278, 196, 330), cube_to(196, 382, 228, 414, 270, 414), cube_to(312, 414, 344, 382, 344, 330), cube_to(344, 278, 312, 246, 270, 246) } }, "adobe/SourceSansPro-Regular.otf": ({character: [Segment]}) { ',': ([Segment]) { move_to(67, -170), cube_to(148, -136, 198, -69, 198, 17), cube_to(198, 77, 172, 114, 129, 114), cube_to(96, 114, 68, 92, 68, 56), cube_to(68, 19, 95, -1, 127, -1), cube_to(130, -1, 134, -1, 137, 0), cube_to(138, -53, 104, -97, 47, -122), line_to(67, -170) }, 'Q': ([Segment]) { move_to(332, 57), cube_to(215, 57, 138, 163, 138, 331), cube_to(138, 494, 215, 595, 332, 595), cube_to(449, 595, 526, 494, 526, 331), cube_to(526, 163, 449, 57, 332, 57), move_to(533, -165), cube_to(572, -165, 607, -158, 627, -150), line_to(611, -86), cube_to(593, -91, 571, -95, 542, -95), cube_to(471, -95, 411, -66, 381, -8), cube_to(520, 16, 613, 142, 613, 331), cube_to(613, 540, 497, 668, 332, 668), cube_to(167, 668, 52, 541, 52, 331), cube_to(52, 138, 148, 11, 291, -9), cube_to(329, -99, 412, -165, 533, -165) }, 'ĩ': ([Segment]) { move_to(82, 0), line_to(164, 0), line_to(164, 486), line_to(82, 486), line_to(82, 0), move_to(195, 577), cube_to(264, 577, 293, 635, 296, 712), line_to(241, 716), cube_to(238, 670, 224, 637, 195, 637), cube_to(148, 637, 122, 721, 51, 721), cube_to(-18, 721, -47, 663, -50, 585), line_to(5, 582), cube_to(8, 629, 22, 661, 52, 661), cube_to(98, 661, 124, 577, 195, 577) }, 'ī': ([Segment]) { move_to(82, 0), line_to(164, 0), line_to(164, 486), line_to(82, 486), line_to(82, 0), move_to(-10, 601), line_to(256, 601), line_to(256, 658), line_to(-10, 658), line_to(-10, 601) }, 'ĭ': ([Segment]) { move_to(82, 0), line_to(164, 0), line_to(164, 486), line_to(82, 486), line_to(82, 0), move_to(124, 571), cube_to(231, 571, 275, 648, 280, 722), line_to(229, 730), cube_to(221, 679, 189, 626, 124, 626), cube_to(59, 626, 27, 679, 19, 730), line_to(-32, 722), cube_to(-27, 648, 17, 571, 124, 571) }, 'Λ': ([Segment]) { move_to(0, 0), line_to(85, 0), line_to(190, 355), cube_to(213, 432, 229, 495, 253, 572), line_to(257, 572), cube_to(282, 495, 298, 432, 321, 355), line_to(427, 0), line_to(515, 0), line_to(305, 656), line_to(209, 656), line_to(0, 0) }, 'Ḫ': ([Segment]) { move_to(90, 0), line_to(173, 0), line_to(173, 309), line_to(478, 309), line_to(478, 0), line_to(562, 0), line_to(562, 656), line_to(478, 656), line_to(478, 381), line_to(173, 381), line_to(173, 656), line_to(90, 656), line_to(90, 0), move_to(325, -231), cube_to(432, -231, 476, -154, 481, -80), line_to(430, -72), cube_to(422, -123, 390, -176, 325, -176), cube_to(260, -176, 228, -123, 220, -72), line_to(169, -80), cube_to(174, -154, 218, -231, 325, -231) } }, "apple/Helvetica.dfont?0": ({character: [Segment]}) { 'i': ([Segment]) { move_to(132, 1066), line_to(315, 1066), line_to(315, 0), line_to(132, 0), line_to(132, 1066), move_to(132, 1469), line_to(315, 1469), line_to(315, 1265), line_to(132, 1265), line_to(132, 1469) } }, "apple/Helvetica.dfont?1": ({character: [Segment]}) { 'i': ([Segment]) { move_to(426, 1220), line_to(137, 1220), line_to(137, 1483), line_to(426, 1483), line_to(426, 1220), move_to(137, 1090), line_to(426, 1090), line_to(426, 0), line_to(137, 0), line_to(137, 1090) } }, "dejavu/DejaVuSans-ExtraLight.ttf": ({character: [Segment]}) { 'i': ([Segment]) { move_to(230, 1120), line_to(322, 1120), line_to(322, 0), line_to(230, 0), line_to(230, 1120), move_to(230, 1556), line_to(322, 1556), line_to(322, 1430), line_to(230, 1430), line_to(230, 1556) } }, "microsoft/Arial.ttf": ({character: [Segment]}) { ',': ([Segment]) { move_to(182, 0), line_to(182, 205), line_to(387, 205), line_to(387, 0), quad_to(387, -113, 347, -182), quad_to(307, -252, 220, -290), line_to(170, -213), quad_to(227, -188, 254, -139), quad_to(281, -91, 284, 0), line_to(182, 0) }, 'i': ([Segment]) { move_to(136, 1259), line_to(136, 1466), line_to(316, 1466), line_to(316, 1259), line_to(136, 1259), move_to(136, 0), line_to(136, 1062), line_to(316, 1062), line_to(316, 0), line_to(136, 0) }, 'o': ([Segment]) { move_to(68, 531), quad_to(68, 826, 232, 968), quad_to(369, 1086, 566, 1086), quad_to(785, 1086, 924, 942), quad_to(1063, 799, 1063, 546), quad_to(1063, 341, 1001, 223), quad_to(940, 106, 822, 41), quad_to(705, -24, 566, -24), quad_to(343, -24, 205, 119), quad_to(68, 262, 68, 531), move_to(253, 531), quad_to(253, 327, 342, 225), quad_to(431, 124, 566, 124), quad_to(700, 124, 789, 226), quad_to(878, 328, 878, 537), quad_to(878, 734, 788, 835), quad_to(699, 937, 566, 937), quad_to(431, 937, 342, 836), quad_to(253, 735, 253, 531) }, 'í': ([Segment]) { translate(0, 0, move_to(198, 0)), translate(0, 0, line_to(198, 1062)), translate(0, 0, line_to(378, 1062)), translate(0, 0, line_to(378, 0)), translate(0, 0, line_to(198, 0)), translate(-33, 0, move_to(222, 1194)), translate(-33, 0, line_to(355, 1474)), translate(-33, 0, line_to(591, 1474)), translate(-33, 0, line_to(371, 1194)), translate(-33, 0, line_to(222, 1194)) }, 'Ī': ([Segment]) { translate(0, 0, move_to(191, 0)), translate(0, 0, line_to(191, 1466)), translate(0, 0, line_to(385, 1466)), translate(0, 0, line_to(385, 0)), translate(0, 0, line_to(191, 0)), translate(-57, 336, move_to(29, 1227)), translate(-57, 336, line_to(29, 1375)), translate(-57, 336, line_to(653, 1375)), translate(-57, 336, line_to(653, 1227)), translate(-57, 336, line_to(29, 1227)) }, 'Ǻ': ([Segment]) { translate(0, 0, move_to(-3, 0)), translate(0, 0, line_to(560, 1466)), translate(0, 0, line_to(769, 1466)), translate(0, 0, line_to(1369, 0)), translate(0, 0, line_to(1148, 0)), translate(0, 0, line_to(977, 444)), translate(0, 0, line_to(364, 444)), translate(0, 0, line_to(203, 0)), translate(0, 0, line_to(-3, 0)), translate(0, 0, move_to(420, 602)), translate(0, 0, line_to(917, 602)), translate(0, 0, line_to(764, 1008)), translate(0, 0, quad_to(694, 1193, 660, 1312)), translate(0, 0, quad_to(632, 1171, 581, 1032)), translate(0, 0, line_to(420, 602)), translate(319, 263, move_to(162, 1338)), translate(319, 263, quad_to(162, 1411, 215, 1464)), translate(319, 263, quad_to(269, 1517, 342, 1517)), translate(319, 263, quad_to(416, 1517, 469, 1463)), translate(319, 263, quad_to(522, 1410, 522, 1334)), translate(319, 263, quad_to(522, 1257, 469, 1204)), translate(319, 263, quad_to(416, 1151, 343, 1151)), translate(319, 263, quad_to(268, 1151, 215, 1204)), translate(319, 263, quad_to(162, 1258, 162, 1338)), translate(319, 263, move_to(238, 1337)), translate(319, 263, quad_to(238, 1290, 269, 1258)), translate(319, 263, quad_to(301, 1226, 344, 1226)), translate(319, 263, quad_to(387, 1226, 418, 1258)), translate(319, 263, quad_to(450, 1290, 450, 1335)), translate(319, 263, quad_to(450, 1380, 419, 1412)), translate(319, 263, quad_to(388, 1444, 344, 1444)), translate(319, 263, quad_to(301, 1444, 269, 1412)), translate(319, 263, quad_to(238, 1381, 238, 1337)), translate(339, 650, move_to(222, 1194)), translate(339, 650, line_to(355, 1474)), translate(339, 650, line_to(591, 1474)), translate(339, 650, line_to(371, 1194)), translate(339, 650, line_to(222, 1194)) }, '﴾': ([Segment]) { move_to(560, -384), line_to(516, -429), quad_to(412, -304, 361, -226), quad_to(258, -68, 201, 106), quad_to(127, 334, 127, 595), quad_to(127, 845, 201, 1069), quad_to(259, 1246, 361, 1404), quad_to(414, 1487, 514, 1608), line_to(560, 1566), quad_to(452, 1328, 396, 1094), quad_to(336, 845, 336, 603), quad_to(336, 359, 370, 165), quad_to(398, 8, 454, -142), quad_to(482, -217, 560, -384) }, '﴿': ([Segment]) { transform(-1 << 14, 0, 0, +1 << 14, 653, 0, move_to(560, -384)), transform(-1 << 14, 0, 0, +1 << 14, 653, 0, line_to(516, -429)), transform(-1 << 14, 0, 0, +1 << 14, 653, 0, quad_to(412, -304, 361, -226)), transform(-1 << 14, 0, 0, +1 << 14, 653, 0, quad_to(258, -68, 201, 106)), transform(-1 << 14, 0, 0, +1 << 14, 653, 0, quad_to(127, 334, 127, 595)), transform(-1 << 14, 0, 0, +1 << 14, 653, 0, quad_to(127, 845, 201, 1069)), transform(-1 << 14, 0, 0, +1 << 14, 653, 0, quad_to(259, 1246, 361, 1404)), transform(-1 << 14, 0, 0, +1 << 14, 653, 0, quad_to(414, 1487, 514, 1608)), transform(-1 << 14, 0, 0, +1 << 14, 653, 0, line_to(560, 1566)), transform(-1 << 14, 0, 0, +1 << 14, 653, 0, quad_to(452, 1328, 396, 1094)), transform(-1 << 14, 0, 0, +1 << 14, 653, 0, quad_to(336, 845, 336, 603)), transform(-1 << 14, 0, 0, +1 << 14, 653, 0, quad_to(336, 359, 370, 165)), transform(-1 << 14, 0, 0, +1 << 14, 653, 0, quad_to(398, 8, 454, -142)), transform(-1 << 14, 0, 0, +1 << 14, 653, 0, quad_to(482, -217, 560, -384)) } }, "noto/NotoSans-Regular.ttf": ({character: [Segment]}) { 'i': ([Segment]) { move_to(354, 0), line_to(174, 0), line_to(174, 1098), line_to(354, 1098), line_to(354, 0), move_to(160, 1395), quad_to(160, 1455, 190, 1482), quad_to(221, 1509, 266, 1509), quad_to(308, 1509, 339, 1482), quad_to(371, 1455, 371, 1395), quad_to(371, 1336, 339, 1308), quad_to(308, 1280, 266, 1280), quad_to(221, 1280, 190, 1308), quad_to(160, 1336, 160, 1395) } } }

struct BoundsTestCase {
    want_bounds: fixed::Rectangle26_6,
    want_adv: fixed::Int26_6,
}

// proprietaryGlyphBoundsTestCases hold expected GlyphBounds. The
// numerical values can be verified by running the ttx tool.
// - Advance from hmtx width
// - Bounds from TTGlyph (with flipped Y axis)
let proprietary_glyph_bounds_test_cases = ({string: {character: BoundsTestCase}}) { "adobe/SourceHanSansSC-Regular.otf": ({character: BoundsTestCase}) { '!': BoundsTestCase { want_bounds: fixed::Rectangle26_6 { min: fixed::Point26_6 { x: 95, y: -749 }, max: fixed::Point26_6 { x: 227, y: 13 } }, want_adv: 323 } }, "apple/Helvetica.dfont?0": ({character: BoundsTestCase}) { 'i': BoundsTestCase { want_bounds: fixed::Rectangle26_6 { min: fixed::Point26_6 { x: 132, y: -1469 }, max: fixed::Point26_6 { x: 315, y: 0 } }, want_adv: 455 } }, "microsoft/Arial.ttf": ({character: BoundsTestCase}) { 'A': BoundsTestCase { want_bounds: fixed::Rectangle26_6 { min: fixed::Point26_6 { x: -3, y: -1466 }, max: fixed::Point26_6 { x: 1369, y: 0 } }, want_adv: 1366 }, 'Ǻ': BoundsTestCase { want_bounds: fixed::Rectangle26_6 { min: fixed::Point26_6 { x: -3, y: -2124 }, max: fixed::Point26_6 { x: 1369, y: 0 } }, want_adv: 1366 }, '﴾': BoundsTestCase { want_bounds: fixed::Rectangle26_6 { min: fixed::Point26_6 { x: 127, y: -1608 }, max: fixed::Point26_6 { x: 560, y: 429 } }, want_adv: 653 }, '﴿': BoundsTestCase { want_bounds: fixed::Rectangle26_6 { min: fixed::Point26_6 { x: 93, y: -1608 }, max: fixed::Point26_6 { x: 526, y: 429 } }, want_adv: 653 } }, "noto/NotoSans-Regular.ttf": ({character: BoundsTestCase}) { 'i': BoundsTestCase { want_bounds: fixed::Rectangle26_6 { min: fixed::Point26_6 { x: 160, y: -1509 }, max: fixed::Point26_6 { x: 371, y: 0 } }, want_adv: 528 } } }

struct KernTestCase {
    ppem: fixed::Int26_6,
    hinting: font::Hinting,
    runes: [character; 2],
    want: Units,
}

// proprietaryKernTestCases hold a sample of each font's kerning pairs. The
// numerical values can be verified by running the ttx tool.
let proprietary_kern_test_cases = ({string: [KernTestCase]}) { "adobe/SourceSansPro-Regular.otf": ([KernTestCase]) { KernTestCase { ppem: 1000, hinting: font::HINTING_NONE, runes: ([character; 2]) { 'A', 'V' }, want: -14 }, KernTestCase { ppem: 1000, hinting: font::HINTING_NONE, runes: ([character; 2]) { 'F', '\u0129' }, want: 36 } }, "adobe/SourceHanSansSC-Regular.otf": ([KernTestCase]) { KernTestCase { ppem: 1000, hinting: font::HINTING_NONE, runes: ([character; 2]) { '\u3043', '\u3067' }, want: -20 } }, "dejavu/DejaVuSans-ExtraLight.ttf": ([KernTestCase]) { KernTestCase { ppem: 2048, hinting: font::HINTING_NONE, runes: ([character; 2]) { 'A', 'A' }, want: 57 }, KernTestCase { ppem: 2048, hinting: font::HINTING_NONE, runes: ([character; 2]) { 'W', 'A' }, want: -112 }, KernTestCase { ppem: 2048, hinting: font::HINTING_NONE, runes: ([character; 2]) { '\u00c1', 'A' }, want: 57 }, KernTestCase { ppem: 2048, hinting: font::HINTING_NONE, runes: ([character; 2]) { '\u01fa', 'A' }, want: 57 }, KernTestCase { ppem: 2048, hinting: font::HINTING_NONE, runes: ([character; 2]) { '\u1e82', 'A' }, want: -112 } }, "dejavu/DejaVuSans.ttf": ([KernTestCase]) { KernTestCase { ppem: 2048, hinting: font::HINTING_NONE, runes: ([character; 2]) { '\uef13', '\uef19' }, want: -40 }, KernTestCase { ppem: 2048, hinting: font::HINTING_NONE, runes: ([character; 2]) { '\uef13', '\uef13' }, want: 0 }, KernTestCase { ppem: 2048, hinting: font::HINTING_NONE, runes: ([character; 2]) { 'A', '\uef13' }, want: 0 } }, "microsoft/Arial.ttf": ([KernTestCase]) { KernTestCase { ppem: 2048, hinting: font::HINTING_NONE, runes: ([character; 2]) { 'A', 'V' }, want: -152 }, KernTestCase { ppem: 2048, hinting: font::HINTING_NONE, runes: ([character; 2]) { '\u03b8', '\u03bb' }, want: -39 }, KernTestCase { ppem: 2048, hinting: font::HINTING_NONE, runes: ([character; 2]) { '\u03bb', '\u03b8' }, want: -0 } }, "microsoft/Comic_Sans_MS.ttf": ([KernTestCase]) { KernTestCase { ppem: 2048, hinting: font::HINTING_NONE, runes: ([character; 2]) { 'A', 'V' }, want: 0 } }, "microsoft/Times_New_Roman.ttf": ([KernTestCase]) { KernTestCase { ppem: 768, hinting: font::HINTING_NONE, runes: ([character; 2]) { 'A', 'V' }, want: -99 }, KernTestCase { ppem: 768, hinting: font::HINTING_FULL, runes: ([character; 2]) { 'A', 'V' }, want: -128 }, KernTestCase { ppem: 2048, hinting: font::HINTING_NONE, runes: ([character; 2]) { 'A', 'A' }, want: 0 }, KernTestCase { ppem: 2048, hinting: font::HINTING_NONE, runes: ([character; 2]) { 'A', 'T' }, want: -227 }, KernTestCase { ppem: 2048, hinting: font::HINTING_NONE, runes: ([character; 2]) { 'A', 'V' }, want: -264 }, KernTestCase { ppem: 2048, hinting: font::HINTING_NONE, runes: ([character; 2]) { 'T', 'A' }, want: -164 }, KernTestCase { ppem: 2048, hinting: font::HINTING_NONE, runes: ([character; 2]) { 'T', 'T' }, want: 0 }, KernTestCase { ppem: 2048, hinting: font::HINTING_NONE, runes: ([character; 2]) { 'T', 'V' }, want: 0 }, KernTestCase { ppem: 2048, hinting: font::HINTING_NONE, runes: ([character; 2]) { 'V', 'A' }, want: -264 }, KernTestCase { ppem: 2048, hinting: font::HINTING_NONE, runes: ([character; 2]) { 'V', 'T' }, want: 0 }, KernTestCase { ppem: 2048, hinting: font::HINTING_NONE, runes: ([character; 2]) { 'V', 'V' }, want: 0 }, KernTestCase { ppem: 2048, hinting: font::HINTING_NONE, runes: ([character; 2]) { '\u0390', '\u0393' }, want: 0 }, KernTestCase { ppem: 2048, hinting: font::HINTING_NONE, runes: ([character; 2]) { '\u0393', '\u0390' }, want: 76 } }, "microsoft/Webdings.ttf": ([KernTestCase]) { KernTestCase { ppem: 2048, hinting: font::HINTING_NONE, runes: ([character; 2]) { '\uf041', '\uf042' }, want: 0 } }, "noto/NotoSans-Regular.ttf": ([KernTestCase]) { KernTestCase { ppem: 2048, hinting: font::HINTING_NONE, runes: ([character; 2]) { 'A', 'V' }, want: -40 }, KernTestCase { ppem: 2048, hinting: font::HINTING_NONE, runes: ([character; 2]) { 'A', 'W' }, want: -40 }, KernTestCase { ppem: 2048, hinting: font::HINTING_NONE, runes: ([character; 2]) { 'A', 'T' }, want: -70 }, KernTestCase { ppem: 2048, hinting: font::HINTING_NONE, runes: ([character; 2]) { 'V', 'A' }, want: -40 }, KernTestCase { ppem: 2048, hinting: font::HINTING_NONE, runes: ([character; 2]) { 'W', 'A' }, want: -40 }, KernTestCase { ppem: 2048, hinting: font::HINTING_NONE, runes: ([character; 2]) { 'T', 'A' }, want: -70 }, KernTestCase { ppem: 2048, hinting: font::HINTING_NONE, runes: ([character; 2]) { '\u00c1', 'T' }, want: -70 }, KernTestCase { ppem: 2048, hinting: font::HINTING_NONE, runes: ([character; 2]) { '\u01fa', 'T' }, want: -70 }, KernTestCase { ppem: 2048, hinting: font::HINTING_NONE, runes: ([character; 2]) { '\u1e82', 'A' }, want: -40 }, KernTestCase { ppem: 2048, hinting: font::HINTING_NONE, runes: ([character; 2]) { 'F', '?' }, want: 20 }, KernTestCase { ppem: 2048, hinting: font::HINTING_NONE, runes: ([character; 2]) { '\u04c3', '\u0424' }, want: -20 }, KernTestCase { ppem: 2048, hinting: font::HINTING_NONE, runes: ([character; 2]) { '"', 'A' }, want: -70 }, KernTestCase { ppem: 2048, hinting: font::HINTING_NONE, runes: ([character; 2]) { '\u1f4d', '\u03d2' }, want: -10 } } }

// proprietaryFDSelectTestCases hold a sample of each font's Font Dict Select
// (FDSelect) map. The numerical values can be verified by grepping the output
// of the ttx tool:
//
//	grep CharString.*fdSelectIndex SourceHanSansSC-Regular.ttx
//
// will print lines like this:
//
//	<CharString name="cid00100" fdSelectIndex="15">
//	<CharString name="cid00101" fdSelectIndex="15">
//	<CharString name="cid00102" fdSelectIndex="3">
//	<CharString name="cid00103" fdSelectIndex="15">
//
// As for what the values like 3 or 15 actually mean, grepping that ttx file
// for "FontName" gives this list:
//
//	0:	<FontName value="SourceHanSansSC-Regular-Alphabetic"/>
//	1:	<FontName value="SourceHanSansSC-Regular-AlphabeticDigits"/>
//	2:	<FontName value="SourceHanSansSC-Regular-Bopomofo"/>
//	3:	<FontName value="SourceHanSansSC-Regular-Dingbats"/>
//	4:	<FontName value="SourceHanSansSC-Regular-DingbatsDigits"/>
//	5:	<FontName value="SourceHanSansSC-Regular-Generic"/>
//	6:	<FontName value="SourceHanSansSC-Regular-HDingbats"/>
//	7:	<FontName value="SourceHanSansSC-Regular-HHangul"/>
//	8:	<FontName value="SourceHanSansSC-Regular-HKana"/>
//	9:	<FontName value="SourceHanSansSC-Regular-HWidth"/>
//	10:	<FontName value="SourceHanSansSC-Regular-HWidthCJK"/>
//	11:	<FontName value="SourceHanSansSC-Regular-HWidthDigits"/>
//	12:	<FontName value="SourceHanSansSC-Regular-Hangul"/>
//	13:	<FontName value="SourceHanSansSC-Regular-Ideographs"/>
//	14:	<FontName value="SourceHanSansSC-Regular-Kana"/>
//	15:	<FontName value="SourceHanSansSC-Regular-Proportional"/>
//	16:	<FontName value="SourceHanSansSC-Regular-ProportionalCJK"/>
//	17:	<FontName value="SourceHanSansSC-Regular-ProportionalDigits"/>
//	18:	<FontName value="SourceHanSansSC-Regular-VKana"/>
//
// As a sanity check, the cmap table maps U+3127 BOPOMOFO LETTER I to the glyph
// named "cid65353", proprietaryFDSelectTestCases here maps 65353 to Font Dict
// 2, and the list immediately above maps 2 to "Bopomofo".
let proprietary_fd_select_test_cases = ({string: {GlyphIndex: integer}}) { "adobe/SourceHanSansSC-Regular.otf": ({GlyphIndex: integer}) { 0: 5, 1: 15, 2: 15, 16: 15, 17: 17, 26: 17, 27: 15, 100: 15, 101: 15, 102: 3, 103: 15, 777: 4, 1000: 3, 2000: 3, 3000: 13, 4000: 13, 20000: 13, 48000: 12, 59007: 1, 59024: 0, 59087: 8, 59200: 7, 59211: 6, 60000: 13, 63000: 16, 63039: 9, 63060: 11, 63137: 10, 65353: 2, 65486: 14, 65505: 18, 65506: 5, 65533: 5, 65534: 5 } }
