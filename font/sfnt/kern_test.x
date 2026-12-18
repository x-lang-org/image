// Copyright 2019 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

module sfnt

import flag
import io.ioutil
import log
import os
import path.filepath
import strings
import testing
import "golang.org/x/image/font"
import "golang.org/x/image/math/fixed"

let bulk = flag::bool_val("bulk", false, "")
let font_dirs = flag::string_val("bulkFontDirs", "./", "separated directories to search for fonts")
let max_kern_pairs = flag::int_val("bulkMaxKernPairs", 20000000, "skip testing of kerning after this many tested pairs")

export function test_bulk_kern(t: &testing::T) {
    if not *bulk {
        t.skip("skipping bulk font test")
    }
    for font_dir in filepath::split_list(*font_dirs) {
        let err_1 = filepath::walk(font_dir, function(path: string, info: os::FileInfo, err: Error) -> Error {
            if err != nil {
                return err
            }
            if info.is_dir() {
                return nil
            }
            if strings::has_suffix(path, ".ttf") or strings::has_suffix(path, ".otf") {
                t.run(info.name(), test_font_kerning(filepath::join(path)))
            }
            return nil
        })
        if err_1 != nil {
            t.fatal("error finding fonts", err_1)
        }
    }
}

function test_font_kerning(fname: string) -> (&testing::T) -> unit {
    return function(t: &testing::T) {
        t.parallel()
        let (b, mutable err) = ioutil::read_file(fname)
        if err != nil {
            t.fatal(err)
        }
        let (fnt, _tmp) = parse(b)
        err = _tmp
        if err != nil {
            t.fatal(err)
        }
        let buf = &Buffer {}
        let mutable glyphs = ([GlyphIndex])::with_length_and_capacity(1, fnt.num_glyphs())
        glyphs[0] = (0 as GlyphIndex)
        let mutable r = (0 as character)
        while r < 0xffff {
            let (g, mutable err_1) = fnt.glyph_index(buf, r)
            r += 1
            if (g == 0) or (err_1 == err_not_found) {
                continue
            }
            if err_1 != nil {
                t.fatal(err_1)
            }
            glyphs = glyphs.appending(g)
            if glyphs.length() == fnt.num_glyphs() {
                break
            }
        }
        let mutable kerned: integer = 0
        let mutable tested: integer = 0
        for g1 in glyphs {
            for g2 in glyphs {
                if tested >= *max_kern_pairs {
                    log::printf("stop testing after %d or %d kerning pairs (found %d pairs)", tested, glyphs.length() * glyphs.length(), kerned)
                    return
                }
                tested += 1
                let (adv, mutable err_2) = fnt.kern(buf, g1, g2, fixed::i(20), font::HINTING_NONE)
                if err_2 == err_not_found {
                    continue
                }
                if err_2 != nil {
                    t.fatal(err_2)
                }
                if adv != 0 {
                    kerned += 1
                }
            }
        }
        log::printf("found %d kerning pairs for %d glyphs (%.1f%%) in %q", kerned, glyphs.length(), (100 * (kerned as float)) / ((glyphs.length() * glyphs.length()) as float), fname)
    }
}
