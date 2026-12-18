// Copyright 2016 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

//x:generate go run gen.go

// Package sfnt implements a decoder for TTF (TrueType Fonts) and OTF (OpenType
// Fonts). Such fonts are also known as SFNT fonts.
//
// This package provides a low-level API and does not depend on vector
// rasterization packages. Glyphs are represented as vectors, not pixels.
//
// The sibling golang.org/x/image/font/opentype package provides a high-level
// API, including glyph rasterization.
//
// This package provides a decoder in that it produces a TTF's glyphs (and
// other metadata such as advance width and kerning pairs): give me the 'A'
// from times_new_roman.ttf.
//
// Unlike the image.Image decoder functions (gif.Decode, jpeg.Decode and
// png.Decode) in Go's standard library, an sfnt.Font needs ongoing access to
// the TTF data (as a []byte or io.ReaderAt) after the sfnt.ParseXxx functions
// return. If parsing a []byte, its elements are assumed immutable while the
// sfnt.Font remains in use. If parsing an *os.File, you should not close the
// file until after you're done with the sfnt.Font.
//
// The []byte or io.ReaderAt data given to ParseXxx can be re-written to
// another io.Writer, copying the underlying TTF file, but this package does
// not provide an encoder. Specifically, there is no API to build a different
// TTF file, whether 'from scratch' or by modifying an existing one.
//
// # Security Considerations
//
// This package is not hardened against malicious inputs.
// Crashes, excessive CPU or memory consumption, or similar misbehavior
// caused by malicious or corrupt inputs will be handled as ordinary bugs,
// not vulnerabilities.

module sfnt

import errors
import image
import io
import "golang.org/x/image/font"
import "golang.org/x/image/math/fixed"
import "golang.org/x/text/encoding/charmap"

// These constants are not part of the specifications, but are limitations used
// by this implementation.
// This value is arbitrary, but defends against parsing malicious font
// files causing excessive memory allocations. For reference, Adobe's
// SourceHanSansSC-Regular.otf has 65535 glyphs and:
//	- its format-4  cmap table has  1581 segments.
//	- its format-12 cmap table has 16498 segments.
//
// TODO: eliminate this constraint? If the cmap table is very large, load
// some or all of it lazily (at the time Font.GlyphIndex is called) instead
// of all of it eagerly (at the time Font.initialize is called), while
// keeping an upper bound on the memory used? This will make the code in
// cmap.go more complicated, considering that all of the Font methods are
// safe to call concurrently, as long as each call has a different *Buffer.
const MAX_CMAP_SEGMENTS = 20000
// TODO: similarly, load subroutine locations lazily. Adobe's
// SourceHanSansSC-Regular.otf has up to 30000 subroutines.
const MAX_NUM_SUBROUTINES = 40000
const MAX_COMPOUND_RECURSION_DEPTH = 8
const MAX_COMPOUND_STACK_SIZE = 64
const MAX_GLYPH_DATA_LENGTH = 64 * 1024
const MAX_HINT_BITS = 256
const MAX_NUM_FONT_DICTS = 256
const MAX_NUM_FONTS = 256
const MAX_NUM_TABLES = 256
const MAX_REAL_NUMBER_STR_LEN = 64
// (maxTableOffset + maxTableLength) will not overflow an int32.
const MAX_TABLE_LENGTH = 1 << 29
const MAX_TABLE_OFFSET = 1 << 29

// ErrColoredGlyph indicates that the requested glyph is not a monochrome
// vector glyph, such as a colored (bitmap or vector) emoji glyph.
export let err_colored_glyph = errors::new("sfnt: colored glyph")
// ErrNotFound indicates that the requested value was not found.
export let err_not_found = errors::new("sfnt: not found")
let err_invalid_bounds = errors::new("sfnt: invalid bounds")
let err_invalid_cff_table = errors::new("sfnt: invalid CFF table")
let err_invalid_cmap_table = errors::new("sfnt: invalid cmap table")
let err_invalid_dfont = errors::new("sfnt: invalid dfont")
let err_invalid_font = errors::new("sfnt: invalid font")
let err_invalid_font_collection = errors::new("sfnt: invalid font collection")
let err_invalid_gpos_table = errors::new("sfnt: invalid GPOS table")
let err_invalid_glyph_data = errors::new("sfnt: invalid glyph data")
let err_invalid_glyph_data_length = errors::new("sfnt: invalid glyph data length")
let err_invalid_head_table = errors::new("sfnt: invalid head table")
let err_invalid_hhea_table = errors::new("sfnt: invalid hhea table")
let err_invalid_hmtx_table = errors::new("sfnt: invalid hmtx table")
let err_invalid_kern_table = errors::new("sfnt: invalid kern table")
let err_invalid_loca_table = errors::new("sfnt: invalid loca table")
let err_invalid_location_data = errors::new("sfnt: invalid location data")
let err_invalid_maxp_table = errors::new("sfnt: invalid maxp table")
let err_invalid_name_table = errors::new("sfnt: invalid name table")
let err_invalid_os2_table = errors::new("sfnt: invalid OS/2 table")
let err_invalid_post_table = errors::new("sfnt: invalid post table")
let err_invalid_single_font = errors::new("sfnt: invalid single font (data is a font collection)")
let err_invalid_source_data = errors::new("sfnt: invalid source data")
let err_invalid_table_offset = errors::new("sfnt: invalid table offset")
let err_invalid_table_tag_order = errors::new("sfnt: invalid table tag order")
let err_invalid_ucs2_string = errors::new("sfnt: invalid UCS-2 string")
let err_unsupported_cfffd_select_table = errors::new("sfnt: unsupported CFF FDSelect table")
let err_unsupported_cff_version = errors::new("sfnt: unsupported CFF version")
let err_unsupported_class_def_format = errors::new("sfnt: unsupported class definition format")
let err_unsupported_cmap_encodings = errors::new("sfnt: unsupported cmap encodings")
let err_unsupported_collection = errors::new("sfnt: unsupported collection")
let err_unsupported_compound_glyph = errors::new("sfnt: unsupported compound glyph")
let err_unsupported_coverage_format = errors::new("sfnt: unsupported coverage format")
let err_unsupported_extension_pos_format = errors::new("sfnt: unsupported extension positioning format")
let err_unsupported_gpos_table = errors::new("sfnt: unsupported GPOS table")
let err_unsupported_glyph_data_length = errors::new("sfnt: unsupported glyph data length")
let err_unsupported_kern_table = errors::new("sfnt: unsupported kern table")
let err_unsupported_number_of_cmap_segments = errors::new("sfnt: unsupported number of cmap segments")
let err_unsupported_number_of_font_dicts = errors::new("sfnt: unsupported number of font dicts")
let err_unsupported_number_of_fonts = errors::new("sfnt: unsupported number of fonts")
let err_unsupported_number_of_hints = errors::new("sfnt: unsupported number of hints")
let err_unsupported_number_of_subroutines = errors::new("sfnt: unsupported number of subroutines")
let err_unsupported_number_of_tables = errors::new("sfnt: unsupported number of tables")
let err_unsupported_platform_encoding = errors::new("sfnt: unsupported platform encoding")
let err_unsupported_post_table = errors::new("sfnt: unsupported post table")
let err_unsupported_real_number_encoding = errors::new("sfnt: unsupported real number encoding")
let err_unsupported_table_offset_length = errors::new("sfnt: unsupported table offset or length")
let err_unsupported_type2_charstring = errors::new("sfnt: unsupported Type 2 Charstring")

// GlyphIndex is a glyph index in a Font.
export type GlyphIndex = uint16

// NameID identifies a name table entry.
//
// See the "Name IDs" section of
// https://www.microsoft.com/typography/otspec/name.htm
export type NameID = uint16

export const NAME_ID_COPYRIGHT: NameID = 0
export const NAME_ID_FAMILY: NameID = 1
export const NAME_ID_SUBFAMILY: NameID = 2
export const NAME_ID_UNIQUE_IDENTIFIER: NameID = 3
export const NAME_ID_FULL: NameID = 4
export const NAME_ID_VERSION: NameID = 5
export const NAME_ID_POST_SCRIPT: NameID = 6
export const NAME_ID_TRADEMARK: NameID = 7
export const NAME_ID_MANUFACTURER: NameID = 8
export const NAME_ID_DESIGNER: NameID = 9
export const NAME_ID_DESCRIPTION: NameID = 10
export const NAME_ID_VENDOR_URL: NameID = 11
export const NAME_ID_DESIGNER_URL: NameID = 12
export const NAME_ID_LICENSE: NameID = 13
export const NAME_ID_LICENSE_URL: NameID = 14
export const NAME_ID_TYPOGRAPHIC_FAMILY: NameID = 16
export const NAME_ID_TYPOGRAPHIC_SUBFAMILY: NameID = 17
export const NAME_ID_COMPATIBLE_FULL: NameID = 18
export const NAME_ID_SAMPLE_TEXT: NameID = 19
export const NAME_ID_POST_SCRIPT_CID: NameID = 20
export const NAME_IDWWS_FAMILY: NameID = 21
export const NAME_IDWWS_SUBFAMILY: NameID = 22
export const NAME_ID_LIGHT_BACKGROUND_PALETTE: NameID = 23
export const NAME_ID_DARK_BACKGROUND_PALETTE: NameID = 24
export const NAME_ID_VARIATIONS_POST_SCRIPT_PREFIX: NameID = 25

// Units are an integral number of abstract, scalable "font units". The em
// square is typically 1000 or 2048 "font units". This would map to a certain
// number (e.g. 30 pixels) of physical pixels, depending on things like the
// display resolution (DPI) and font size (e.g. a 12 point font).
export type Units = int32

// scale returns x divided by unitsPerEm, rounded to the nearest fixed.Int26_6
// value (1/64th of a pixel).
function scale(mutable x: fixed::Int26_6, units_per_em: Units) -> fixed::Int26_6 {
    if x >= 0 {
        x += (units_per_em as fixed::Int26_6) / 2
    } else {
        x -= (units_per_em as fixed::Int26_6) / 2
    }
    return x / (units_per_em as fixed::Int26_6)
}

function u16(b: [byte]) -> uint16 {
    _ = b[1]
    return ((b[0] as uint16) << 8) | ((b[1] as uint16) << 0)
}

function u32(b: [byte]) -> uint32 {
    _ = b[3]
    return ((b[0] as uint32) << 24) | ((b[1] as uint32) << 16) | ((b[2] as uint32) << 8) | ((b[3] as uint32) << 0)
}

// source is a source of byte data. Conceptually, it is like an io.ReaderAt,
// except that a common source of SFNT font data is in-memory instead of
// on-disk: a []byte containing the entire data, either as a global variable
// (e.g. "goregular.TTF") or the result of an ioutil.ReadFile call. In such
// cases, as an optimization, we skip the io.Reader / io.ReaderAt model of
// copying from the source to a caller-supplied buffer, and instead provide
// direct access to the underlying []byte data.
struct Source {
    b: [byte],
    r: io::ReaderAt,
    min_size: integer,
}

// valid returns whether exactly one of s.b and s.r is nil.
function (s: &Source).valid() -> boolean {
    return (s.b == nil) != (s.r == nil)
}

// viewBufferWritable returns whether the []byte returned by source.view can be
// written to by the caller, including by passing it to the same method
// (source.view) on other receivers (i.e. different sources).
//
// In other words, it returns whether the source's underlying data is an
// io.ReaderAt, not a []byte.
function (s: &Source).view_buffer_writable() -> boolean {
    return s.b == nil
}

// view returns the length bytes at the given offset. buf is an optional
// scratch buffer to reduce allocations when calling view multiple times. A nil
// buf is valid. The []byte returned may be a sub-slice of buf[:cap(buf)], or
// it may be an unrelated slice. In any case, the caller should not modify the
// contents of the returned []byte, other than passing that []byte back to this
// method on the same source s.
function (mutable s: &Source).view(mutable buf: [byte], offset: integer, length: integer) -> ([byte], Error) {
    if (0 > offset) or (offset > (offset + length)) {
        return (nil, err_invalid_bounds)
    }
    if s.b != nil {
        if (offset + length) > s.b.length() {
            return (nil, err_invalid_bounds)
        }
        return (s.b[offset..<offset + length], nil)
    }
    {
        let end = offset + length
        if (end > s.min_size) and (length > (1 << 20)) {
            let one_byte: [byte; 1] = ([byte; 1])::zero()
            {
                let (mutable n, err) = s.r.read_at(one_byte[..], (end as int64) - 1)
                if (err != nil) or (n != 1) {
                    return (nil, err_invalid_bounds)
                }
            }
            s.min_size = end
        }
    }
    if length <= buf.capacity() {
        buf = buf[..<length]
    } else {
        let mutable n_1 = length
        n_1 += 1023
        n_1 &= ~(1023 as integer)
        buf = ([byte])::with_length_and_capacity(length, n_1)
    }
    {
        let (mutable n_2, err_1) = s.r.read_at(buf, (offset as int64))
        if n_2 != length {
            return (nil, err_1)
        }
    }
    return (buf, nil)
}

// varLenView returns bytes from the given offset for sub-tables with varying
// length. The length of bytes is determined by staticLength plus n*itemLength,
// where n is read as uint16 from countOffset (relative to offset). buf is an
// optional scratch buffer (see source.view())
function (s: &Source).var_len_view(mutable buf: [byte], offset: integer, static_length: integer, count_offset: integer, item_length: integer) -> ([byte], integer, Error) {
    if (0 > offset) or (offset > (offset + static_length)) {
        return (nil, 0, err_invalid_bounds)
    }
    if (0 > count_offset) or ((count_offset + 1) >= static_length) {
        return (nil, 0, err_invalid_bounds)
    }
    let (_tmp, mutable err) = s.view(buf, offset, static_length)
    buf = _tmp
    if err != nil {
        return (nil, 0, err)
    }
    let count = (u16(buf[count_offset..]) as integer)
    (buf, err) = s.view(buf, offset, static_length + (count * item_length))
    if err != nil {
        return (nil, 0, err)
    }
    return (buf, count, nil)
}

// u16 returns the uint16 in the table t at the relative offset i.
//
// buf is an optional scratch buffer as per the source.view method.
function (s: &Source).u16(mutable buf: [byte], t: Table, i: integer) -> (uint16, Error) {
    if (i < 0) or ((t.length as uint) < ((i + 2) as uint)) {
        return (0, err_invalid_bounds)
    }
    let (_tmp, err) = s.view(buf, (t.offset as integer) + i, 2)
    buf = _tmp
    if err != nil {
        return (0, err)
    }
    return (u16(buf), nil)
}

// u32 returns the uint32 in the table t at the relative offset i.
//
// buf is an optional scratch buffer as per the source.view method.
function (s: &Source).u32(mutable buf: [byte], t: Table, i: integer) -> (uint32, Error) {
    if (i < 0) or ((t.length as uint) < ((i + 4) as uint)) {
        return (0, err_invalid_bounds)
    }
    let (_tmp, err) = s.view(buf, (t.offset as integer) + i, 4)
    buf = _tmp
    if err != nil {
        return (0, err)
    }
    return (u32(buf), nil)
}

// table is a section of the font data.
struct Table {
    offset: uint32,
    length: uint32,
}

// ParseCollection parses an SFNT font collection, such as TTC or OTC data,
// from a []byte data source.
//
// If passed data for a single font, a TTF or OTF instead of a TTC or OTC, it
// will return a collection containing 1 font.
//
// The caller should not modify src while the Collection or its Fonts remain in
// use. See the package documentation for details.
export function parse_collection(src: [byte]) -> (&Collection, Error) {
    let c = &Collection { src: Source { b: src } }
    {
        let err = c.initialize()
        if err != nil {
            return (nil, err)
        }
    }
    return (c, nil)
}

// ParseCollectionReaderAt parses an SFNT collection, such as TTC or OTC data,
// from an io.ReaderAt data source.
//
// If passed data for a single font, a TTF or OTF instead of a TTC or OTC, it
// will return a collection containing 1 font.
//
// The caller should not modify or close src while the Collection or its Fonts
// remain in use. See the package documentation for details.
export function parse_collection_reader_at(src: io::ReaderAt) -> (&Collection, Error) {
    let c = &Collection { src: Source { r: src } }
    {
        let err = c.initialize()
        if err != nil {
            return (nil, err)
        }
    }
    return (c, nil)
}

// Collection is a collection of one or more fonts.
//
// All of the Collection methods are safe to call concurrently.
export struct Collection {
    src: Source,
    offsets: [uint32],
    is_dfont: boolean,
}

// NumFonts returns the number of fonts in the collection.
export function (c: &Collection).num_fonts() -> integer {
    return c.offsets.length()
}

function (mutable c: &Collection).initialize() -> Error {
    let (mutable buf, mutable err) = c.src.view(nil, 0, 16)
    if err != nil {
        return err
    }
    when u32(buf) is {
        _ => {
            return err_invalid_font_collection
        }
        DFONT_RESOURCE_DATA_OFFSET => {
            return c.parse_dfont(buf, u32(buf[4..]), u32(buf[12..]))
        }
        0x00010000 | 0x4f54544f | 0x74727565 => {
            c.offsets = ([uint32]) { 0 }
        }
        0x74746366 => {
            let num_fonts = u32(buf[8..])
            if (num_fonts == 0) or (num_fonts > MAX_NUM_FONTS) {
                return err_unsupported_number_of_fonts
            }
            (buf, err) = c.src.view(nil, 12, ((4 * num_fonts) as integer))
            if err != nil {
                return err
            }
            c.offsets = ([uint32])::with_length(num_fonts)
            for i in 0..<c.offsets.length() {
                let o = u32(buf[4 * i..])
                if o > MAX_TABLE_OFFSET {
                    return err_unsupported_table_offset_length
                }
                c.offsets[i] = o
            }
        }
    }
    return nil
}

// dfontResourceDataOffset is the assumed value of a dfont file's resource data
// offset.
//
// https://github.com/kreativekorp/ksfl/wiki/Macintosh-Resource-File-Format
// says that "A Mac OS resource file... [starts with an] offset from start of
// file to start of resource data section... [usually] 0x0100". In theory,
// 0x00000100 isn't always a magic number for identifying dfont files. In
// practice, it seems to work.
const DFONT_RESOURCE_DATA_OFFSET = 0x00000100

// parseDfont parses a dfont resource map, as per
// https://github.com/kreativekorp/ksfl/wiki/Macintosh-Resource-File-Format
//
// That unofficial wiki page lists all of its fields as *signed* integers,
// which looks unusual. The actual file format might use *unsigned* integers in
// various places, but until we have either an official specification or an
// actual dfont file where this matters, we'll use signed integers and treat
// negative values as invalid.
function (mutable c: &Collection).parse_dfont(mutable buf: [byte], resource_map_offset: uint32, resource_map_length: uint32) -> Error {
    if (resource_map_offset > MAX_TABLE_OFFSET) or (resource_map_length > MAX_TABLE_LENGTH) {
        return err_unsupported_table_offset_length
    }
    const HEADER_SIZE = 28
    if resource_map_length < HEADER_SIZE {
        return err_invalid_dfont
    }
    let (_tmp, mutable err) = c.src.view(buf, ((resource_map_offset + 24) as integer), 2)
    buf = _tmp
    if err != nil {
        return err
    }
    let type_list_offset = ((u16(buf) as int16) as integer)
    if (type_list_offset < HEADER_SIZE) or (resource_map_length < ((type_list_offset as uint32) + 2)) {
        return err_invalid_dfont
    }
    (buf, err) = c.src.view(buf, (resource_map_offset as integer) + type_list_offset, 2)
    if err != nil {
        return err
    }
    let type_count = ((u16(buf) as int16) as integer)
    const T_SIZE = 8
    if (type_count < 0) or ((T_SIZE * (type_count as uint32)) > (resource_map_length - (type_list_offset as uint32) - 2)) {
        return err_invalid_dfont
    }
    (buf, err) = c.src.view(buf, (resource_map_offset as integer) + type_list_offset + 2, T_SIZE * type_count)
    if err != nil {
        return err
    }
    let (mutable resource_count, mutable resource_list_offset) = (0, 0)
    {
        let mutable i = 0
        while i < type_count {
            if u32(buf[T_SIZE * i..]) != 0x73666e74 {
                i += 1
                continue
            }
            resource_count = ((u16(buf[(T_SIZE * i) + 4..]) as int16) as integer)
            if resource_count < 0 {
                return err_invalid_dfont
            }
            resource_count += 1
            resource_list_offset = ((u16(buf[(T_SIZE * i) + 6..]) as int16) as integer)
            if resource_list_offset < 0 {
                return err_invalid_dfont
            }
            break
            i += 1
        }
    }
    if resource_count == 0 {
        return err_invalid_dfont
    }
    if resource_count > MAX_NUM_FONTS {
        return err_unsupported_number_of_fonts
    }
    const R_SIZE = 12
    {
        let (mutable o, n) = (((type_list_offset + resource_list_offset) as uint32), R_SIZE * (resource_count as uint32))
        if (o > resource_map_length) or (n > (resource_map_length - o)) {
            return err_invalid_dfont
        } else {
            (buf, err) = c.src.view(buf, ((resource_map_offset + o) as integer), (n as integer))
            if err != nil {
                return err
            }
        }
    }
    c.offsets = ([uint32])::with_length(resource_count)
    for i_1 in 0..<c.offsets.length() {
        let mutable o_1 = 0xffffff & u32(buf[(R_SIZE * i_1) + 4..])
        o_1 += DFONT_RESOURCE_DATA_OFFSET + 4
        if o_1 > MAX_TABLE_OFFSET {
            return err_unsupported_table_offset_length
        }
        c.offsets[i_1] = o_1
    }
    c.is_dfont = true
    return nil
}

// Font returns the i'th font in the collection.
export function (c: &Collection).font(i: integer) -> (&Font, Error) {
    if (i < 0) or (c.offsets.length() <= i) {
        return (nil, err_not_found)
    }
    let f = &Font { src: c.src }
    {
        let err = f.initialize((c.offsets[i] as integer), c.is_dfont)
        if err != nil {
            return (nil, err)
        }
    }
    return (f, nil)
}

// Parse parses an SFNT font, such as TTF or OTF data, from a []byte data
// source.
//
// The caller should not modify src while the Font remains in use. See the
// package documentation for details.
export function parse(src: [byte]) -> (&Font, Error) {
    let f = &Font { src: Source { b: src } }
    {
        let err = f.initialize(0, false)
        if err != nil {
            return (nil, err)
        }
    }
    return (f, nil)
}

// ParseReaderAt parses an SFNT font, such as TTF or OTF data, from an
// io.ReaderAt data source.
//
// The caller should not modify or close src while the Font remains in use. See
// the package documentation for details.
export function parse_reader_at(src: io::ReaderAt) -> (&Font, Error) {
    let f = &Font { src: Source { r: src } }
    {
        let err = f.initialize(0, false)
        if err != nil {
            return (nil, err)
        }
    }
    return (f, nil)
}

// Font is an SFNT font.
//
// Many of its methods take a *Buffer argument, as re-using buffers can reduce
// the total memory allocation of repeated Font method calls, such as measuring
// and rasterizing every unique glyph in a string of text. If efficiency is not
// a concern, passing a nil *Buffer is valid, and implies using a temporary
// buffer for a single call.
//
// It is valid to re-use a *Buffer with multiple Font method calls, even with
// different *Font receivers, as long as they are not concurrent calls.
//
// All of the Font methods are safe to call concurrently, as long as each call
// has a different *Buffer (or nil).
//
// The Font methods that don't take a *Buffer argument are always safe to call
// concurrently.
//
// Some methods provide lengths or coordinates, e.g. bounds, font metrics and
// control points. All of these methods take a ppem parameter, which is the
// number of pixels in 1 em, expressed as a 26.6 fixed point value. For
// example, if 1 em is 10 pixels then ppem is fixed.I(10), which equals
// fixed.Int26_6(10 << 6).
//
// To get those lengths or coordinates in terms of font units instead of
// pixels, use ppem = fixed.Int26_6(f.UnitsPerEm()) and if those methods take a
// font.Hinting parameter, use font.HintingNone. The return values will have
// type fixed.Int26_6, but those numbers can be converted back to Units with no
// further scaling necessary.
export struct Font {
    src: Source,
    initial_offset: int32,
    cmap: Table,
    head: Table,
    hhea: Table,
    hmtx: Table,
    maxp: Table,
    name_field: Table,
    os2: Table,
    post: Table,
    glyf: Table,
    loca: Table,
    cff: Table,
    cblc: Table,
    gpos: Table,
    kern_field: Table,
    cached: struct { ascent: int32, cap_height: int32, final_table_offset: int32, glyph_data: GlyphData, glyph_index: GlyphIndexFunc, bounds: [int16; 4], descent: int32, index_to_loc_format: boolean, is_color_bitmap: boolean, is_post_script: boolean, kern_num_pairs: int32, kern_offset: int32, kern_funcs: [KernFunc], line_gap: int32, num_h_metrics: int32, post: &PostTable, slope: [int32; 2], units_per_em: Units, x_height: int32 },
}

// NumGlyphs returns the number of glyphs in f.
export function (f: &Font).num_glyphs() -> integer {
    return f.cached.glyph_data.locations.length() - 1
}

// UnitsPerEm returns the number of units per em for f.
export function (f: &Font).units_per_em() -> Units {
    return f.cached.units_per_em
}

function (mutable f: &Font).initialize(offset: integer, is_dfont: boolean) -> Error {
    if not f.src.valid() {
        return err_invalid_source_data
    }
    let (mutable buf, final_table_offset, is_post_script, mutable err) = f.initialize_tables(offset, is_dfont)
    if err != nil {
        return err
    }
    let (_tmp, bounds, index_to_loc_format, units_per_em, _tmp_1) = f.parse_head(buf)
    buf = _tmp
    err = _tmp_1
    if err != nil {
        return err
    }
    let (_tmp_2, num_glyphs, _tmp_3) = f.parse_maxp(buf, is_post_script)
    buf = _tmp_2
    err = _tmp_3
    if err != nil {
        return err
    }
    let (_tmp_4, glyph_data, is_color_bitmap, _tmp_5) = f.parse_glyph_data(buf, num_glyphs, index_to_loc_format, is_post_script)
    buf = _tmp_4
    err = _tmp_5
    if err != nil {
        return err
    }
    let (_tmp_6, glyph_index, _tmp_7) = f.parse_cmap(buf)
    buf = _tmp_6
    err = _tmp_7
    if err != nil {
        return err
    }
    let (_tmp_8, kern_num_pairs, kern_offset, _tmp_9) = f.parse_kern(buf)
    buf = _tmp_8
    err = _tmp_9
    if err != nil {
        return err
    }
    let (_tmp_10, kern_funcs, _tmp_11) = f.parse_gpos_kern(buf)
    buf = _tmp_10
    err = _tmp_11
    if err != nil {
        return err
    }
    let (_tmp_12, ascent, descent, line_gap, run, rise, num_h_metrics, _tmp_13) = f.parse_hhea(buf, num_glyphs)
    buf = _tmp_12
    err = _tmp_13
    if err != nil {
        return err
    }
    (buf, err) = f.parse_hmtx(buf, num_glyphs, num_h_metrics)
    if err != nil {
        return err
    }
    let (_tmp_14, has_x_height_cap_height, x_height, cap_height, _tmp_15) = f.parse_os2(buf)
    buf = _tmp_14
    err = _tmp_15
    if err != nil {
        return err
    }
    let (_tmp_16, post, _tmp_17) = f.parse_post(buf, num_glyphs)
    buf = _tmp_16
    err = _tmp_17
    if err != nil {
        return err
    }
    f.cached.ascent = ascent
    f.cached.cap_height = cap_height
    f.cached.final_table_offset = final_table_offset
    f.cached.glyph_data = glyph_data
    f.cached.glyph_index = glyph_index
    f.cached.bounds = bounds
    f.cached.descent = descent
    f.cached.index_to_loc_format = index_to_loc_format
    f.cached.is_color_bitmap = is_color_bitmap
    f.cached.is_post_script = is_post_script
    f.cached.kern_num_pairs = kern_num_pairs
    f.cached.kern_offset = kern_offset
    f.cached.kern_funcs = kern_funcs
    f.cached.line_gap = line_gap
    f.cached.num_h_metrics = num_h_metrics
    f.cached.post = post
    f.cached.slope = ([int32; 2]) { run, rise }
    f.cached.units_per_em = units_per_em
    f.cached.x_height = x_height
    if not has_x_height_cap_height {
        let (xh, ch, mutable err_1) = f.init_os2_version_below2()
        if err_1 != nil {
            return err_1
        }
        f.cached.x_height = xh
        f.cached.cap_height = ch
    }
    return nil
}

function (mutable f: &Font).initialize_tables(offset: integer, is_dfont: boolean) -> ([byte], int32, boolean, Error) {
    let mutable final_table_offset: int32 = 0
    _ = final_table_offset
    let mutable is_post_script: boolean = false
    _ = is_post_script
    let mutable err: Error = nil
    _ = err
    f.initial_offset = (offset as int32)
    if (f.initial_offset as integer) != offset {
        return (nil, 0, false, err_unsupported_table_offset_length)
    }
    let (mutable buf, _tmp) = f.src.view(nil, offset, 12)
    err = _tmp
    if err != nil {
        return (nil, 0, false, err)
    }
    when u32(buf) is {
        _ => {
            return (nil, 0, false, err_invalid_font)
        }
        DFONT_RESOURCE_DATA_OFFSET => {
            return (nil, 0, false, err_invalid_single_font)
        }
        0x00010000 => {
        }
        0x4f54544f => {
            is_post_script = true
        }
        0x74727565 => {
        }
        0x74746366 => {
            return (nil, 0, false, err_invalid_single_font)
        }
    }
    let num_tables = (u16(buf[4..]) as integer)
    if num_tables > MAX_NUM_TABLES {
        return (nil, 0, false, err_unsupported_number_of_tables)
    }
    (buf, err) = f.src.view(buf, offset + 12, 16 * num_tables)
    if err != nil {
        return (nil, 0, false, err)
    }
    {
        let (mutable b, mutable first, mutable prev_tag) = (buf, true, (0 as uint32))
        while b.length() > 0 {
            let tag = u32(b)
            if first {
                first = false
            } else if tag <= prev_tag {
                return (nil, 0, false, err_invalid_table_tag_order)
            }
            prev_tag = tag
            let (mutable o, n) = (u32(b[8..<12]), u32(b[12..<16]))
            if is_dfont {
                let orig_o = o
                o += (offset as uint32)
                if o < orig_o {
                    return (nil, 0, false, err_unsupported_table_offset_length)
                }
            }
            if (o > MAX_TABLE_OFFSET) or (n > MAX_TABLE_LENGTH) {
                return (nil, 0, false, err_unsupported_table_offset_length)
            }
            if (o & 3) != 0 {
                return (nil, 0, false, err_invalid_table_offset)
            }
            if final_table_offset < ((o + n) as int32) {
                final_table_offset = ((o + n) as int32)
            }
            when tag is {
                0x43424c43 => {
                    f.cblc = Table { offset: o, length: n }
                }
                0x43464620 => {
                    f.cff = Table { offset: o, length: n }
                }
                0x4f532f32 => {
                    f.os2 = Table { offset: o, length: n }
                }
                0x636d6170 => {
                    f.cmap = Table { offset: o, length: n }
                }
                0x676c7966 => {
                    f.glyf = Table { offset: o, length: n }
                }
                0x47504f53 => {
                    f.gpos = Table { offset: o, length: n }
                }
                0x68656164 => {
                    f.head = Table { offset: o, length: n }
                }
                0x68686561 => {
                    f.hhea = Table { offset: o, length: n }
                }
                0x686d7478 => {
                    f.hmtx = Table { offset: o, length: n }
                }
                0x6b65726e => {
                    f.kern_field = Table { offset: o, length: n }
                }
                0x6c6f6361 => {
                    f.loca = Table { offset: o, length: n }
                }
                0x6d617870 => {
                    f.maxp = Table { offset: o, length: n }
                }
                0x6e616d65 => {
                    f.name_field = Table { offset: o, length: n }
                }
                0x706f7374 => {
                    f.post = Table { offset: o, length: n }
                }
            }
            b = b[16..]
        }
    }
    if (f.src.b != nil) and ((final_table_offset as integer) > f.src.b.length()) {
        return (nil, 0, false, err_invalid_source_data)
    }
    return (buf, final_table_offset, is_post_script, nil)
}

function (f: &Font).parse_cmap(mutable buf: [byte]) -> ([byte], GlyphIndexFunc, Error) {
    let mutable err: Error = nil
    _ = err
    const HEADER_SIZE = 4
    const ENTRY_SIZE = 8
    if f.cmap.length < HEADER_SIZE {
        return (nil, nil, err_invalid_cmap_table)
    }
    let (u, _tmp) = f.src.u16(buf, f.cmap, 2)
    err = _tmp
    if err != nil {
        return (nil, nil, err)
    }
    let num_subtables = (u as integer)
    if f.cmap.length < (HEADER_SIZE + (ENTRY_SIZE * (num_subtables as uint32))) {
        return (nil, nil, err_invalid_cmap_table)
    }
    let mutable best_width: integer = 0
    let mutable best_offset: uint32 = 0
    let mutable best_length: uint32 = 0
    let mutable best_format: uint16 = 0
    {
        let mutable i = 0
        while i < num_subtables {
            (buf, err) = f.src.view(buf, (f.cmap.offset as integer) + HEADER_SIZE + (ENTRY_SIZE * i), ENTRY_SIZE)
            if err != nil {
                return (nil, nil, err)
            }
            let pid = u16(buf)
            let psid = u16(buf[2..])
            let width = platform_encoding_width(pid, psid)
            if width <= best_width {
                i += 1
                continue
            }
            let offset = u32(buf[4..])
            if offset > (f.cmap.length - 4) {
                return (nil, nil, err_invalid_cmap_table)
            }
            (buf, err) = f.src.view(buf, ((f.cmap.offset + offset) as integer), 4)
            if err != nil {
                return (nil, nil, err)
            }
            let format = u16(buf)
            if not supported_cmap_format(format, pid, psid) {
                i += 1
                continue
            }
            let length = (u16(buf[2..]) as uint32)
            best_width = width
            best_offset = offset
            best_length = length
            best_format = format
            i += 1
        }
    }
    if best_width == 0 {
        return (nil, nil, err_unsupported_cmap_encodings)
    }
    return f.make_cached_glyph_index(buf, best_offset, best_length, best_format)
}

function (f: &Font).parse_head(buf: [byte]) -> ([byte], [int16; 4], boolean, Units, Error) {
    let mutable bounds: [int16; 4] = ([int16; 4])::zero()
    _ = bounds
    let mutable index_to_loc_format: boolean = false
    _ = index_to_loc_format
    let mutable units_per_em: Units = 0
    _ = units_per_em
    let mutable err: Error = nil
    _ = err
    if f.head.length != 54 {
        return (nil, ([int16; 4])::zero(), false, 0, err_invalid_head_table)
    }
    let (mutable u, _tmp) = f.src.u16(buf, f.head, 18)
    err = _tmp
    if err != nil {
        return (nil, ([int16; 4])::zero(), false, 0, err)
    }
    if u == 0 {
        return (nil, ([int16; 4])::zero(), false, 0, err_invalid_head_table)
    }
    units_per_em = (u as Units)
    for i in 0..<bounds.length() {
        let (mutable u_1, mutable err_1) = f.src.u16(buf, f.head, 36 + (2 * i))
        if err_1 != nil {
            return (nil, ([int16; 4])::zero(), false, 0, err_1)
        }
        bounds[i] = (u_1 as int16)
    }
    (u, err) = f.src.u16(buf, f.head, 50)
    if err != nil {
        return (nil, ([int16; 4])::zero(), false, 0, err)
    }
    index_to_loc_format = u != 0
    return (buf, bounds, index_to_loc_format, units_per_em, nil)
}

function (f: &Font).parse_hhea(buf: [byte], num_glyphs: int32) -> ([byte], int32, int32, int32, int32, int32, int32, Error) {
    let mutable err: Error = nil
    _ = err
    if f.hhea.length != 36 {
        return (nil, 0, 0, 0, 0, 0, 0, err_invalid_hhea_table)
    }
    let (u, _tmp) = f.src.u16(buf, f.hhea, 34)
    err = _tmp
    if err != nil {
        return (nil, 0, 0, 0, 0, 0, 0, err)
    }
    if ((u as int32) > num_glyphs) or (u == 0) {
        return (nil, 0, 0, 0, 0, 0, 0, err_invalid_hhea_table)
    }
    let (a, _tmp_1) = f.src.u16(buf, f.hhea, 4)
    err = _tmp_1
    if err != nil {
        return (nil, 0, 0, 0, 0, 0, 0, err)
    }
    let (d, _tmp_2) = f.src.u16(buf, f.hhea, 6)
    err = _tmp_2
    if err != nil {
        return (nil, 0, 0, 0, 0, 0, 0, err)
    }
    let (l, _tmp_3) = f.src.u16(buf, f.hhea, 8)
    err = _tmp_3
    if err != nil {
        return (nil, 0, 0, 0, 0, 0, 0, err)
    }
    let (ru, _tmp_4) = f.src.u16(buf, f.hhea, 20)
    err = _tmp_4
    if err != nil {
        return (nil, 0, 0, 0, 0, 0, 0, err)
    }
    let (ri, _tmp_5) = f.src.u16(buf, f.hhea, 18)
    err = _tmp_5
    if err != nil {
        return (nil, 0, 0, 0, 0, 0, 0, err)
    }
    return (buf, ((a as int16) as int32), ((d as int16) as int32), ((l as int16) as int32), ((ru as int16) as int32), ((ri as int16) as int32), (u as int32), nil)
}

function (f: &Font).parse_hmtx(buf: [byte], num_glyphs: int32, num_h_metrics: int32) -> ([byte], Error) {
    if (f.hmtx.length != ((4 * num_h_metrics) as uint32)) and (f.hmtx.length != (((4 * num_h_metrics) + (2 * (num_glyphs - num_h_metrics))) as uint32)) {
        return (nil, err_invalid_hmtx_table)
    }
    return (buf, nil)
}

function (f: &Font).parse_kern(mutable buf: [byte]) -> ([byte], int32, int32, Error) {
    let mutable err: Error = nil
    _ = err
    if f.kern_field.length == 0 {
        return (buf, 0, 0, nil)
    }
    const HEADER_SIZE = 4
    if f.kern_field.length < HEADER_SIZE {
        return (nil, 0, 0, err_invalid_kern_table)
    }
    (buf, err) = f.src.view(buf, (f.kern_field.offset as integer), HEADER_SIZE)
    if err != nil {
        return (nil, 0, 0, err)
    }
    let offset = (f.kern_field.offset as integer) + HEADER_SIZE
    let length = (f.kern_field.length as integer) - HEADER_SIZE
    {
        let version = u16(buf)
        when version is {
            0 => {
                {
                    let num_tables = (u16(buf[2..]) as integer)
                    if num_tables == 0 {
                        return (buf, 0, 0, nil)
                    } else if num_tables > 1 {
                    }
                }
                return f.parse_kern_version0(buf, offset, length)
            }
            1 => {
                if (buf[2] != 0) or (buf[3] != 0) {
                    return (nil, 0, 0, err_unsupported_kern_table)
                }
                return (buf, 0, 0, nil)
            }
        }
    }
    return (nil, 0, 0, err_unsupported_kern_table)
}

function (f: &Font).parse_kern_version0(mutable buf: [byte], mutable offset: integer, mutable length: integer) -> ([byte], int32, int32, Error) {
    let mutable err: Error = nil
    _ = err
    const HEADER_SIZE = 6
    if length < HEADER_SIZE {
        return (nil, 0, 0, err_invalid_kern_table)
    }
    (buf, err) = f.src.view(buf, offset, HEADER_SIZE)
    if err != nil {
        return (nil, 0, 0, err)
    }
    {
        let version = u16(buf)
        if version != 0 {
            return (nil, 0, 0, err_unsupported_kern_table)
        }
    }
    let mutable subtable_length_u16 = u16(buf[2..])
    if ((subtable_length_u16 as integer) < HEADER_SIZE) or (length < (subtable_length_u16 as integer)) {
        return (nil, 0, 0, err_invalid_kern_table)
    }
    {
        let coverage_bits = buf[5]
        if coverage_bits != 0x01 {
            return (nil, 0, 0, err_unsupported_kern_table)
        }
    }
    offset += HEADER_SIZE
    length -= HEADER_SIZE
    subtable_length_u16 -= HEADER_SIZE
    {
        let format = buf[4]
        when format is {
            0 => {
                return f.parse_kern_format0(buf, offset, length, subtable_length_u16)
            }
            2 => {
            }
        }
    }
    return (nil, 0, 0, err_unsupported_kern_table)
}

function (f: &Font).parse_kern_format0(mutable buf: [byte], offset: integer, length: integer, subtable_length_u16: uint16) -> ([byte], int32, int32, Error) {
    let mutable kern_num_pairs: int32 = 0
    _ = kern_num_pairs
    let mutable err: Error = nil
    _ = err
    const HEADER_SIZE = 8
    const ENTRY_SIZE = 6
    if length < HEADER_SIZE {
        return (nil, 0, 0, err_invalid_kern_table)
    }
    (buf, err) = f.src.view(buf, offset, HEADER_SIZE)
    if err != nil {
        return (nil, 0, 0, err)
    }
    kern_num_pairs = (u16(buf) as int32)
    let n = HEADER_SIZE + (ENTRY_SIZE * (kern_num_pairs as integer))
    if (length < n) or (subtable_length_u16 != (n as uint16)) {
        return (nil, 0, 0, err_invalid_kern_table)
    }
    return (buf, kern_num_pairs, (offset as int32) + HEADER_SIZE, nil)
}

function (f: &Font).parse_maxp(buf: [byte], is_post_script: boolean) -> ([byte], int32, Error) {
    let mutable err: Error = nil
    _ = err
    if is_post_script {
        if f.maxp.length != 6 {
            return (nil, 0, err_invalid_maxp_table)
        }
    } else {
        if f.maxp.length != 32 {
            return (nil, 0, err_invalid_maxp_table)
        }
    }
    let (u, _tmp) = f.src.u16(buf, f.maxp, 4)
    err = _tmp
    if err != nil {
        return (nil, 0, err)
    }
    return (buf, (u as int32), nil)
}

struct GlyphData {
    locations: [uint32],
    gsubrs: [uint32],
    single_subrs: [uint32],
    multi_subrs: [[uint32]],
    fd_select: FdSelect,
}

function (f: &Font).parse_glyph_data(buf: [byte], num_glyphs: int32, index_to_loc_format: boolean, is_post_script: boolean) -> ([byte], GlyphData, boolean, Error) {
    let mutable ret: GlyphData = GlyphData {}
    _ = ret
    let mutable is_color_bitmap: boolean = false
    _ = is_color_bitmap
    let mutable err: Error = nil
    _ = err
    if is_post_script {
        let p = CffParser { src: &f.src, base: (f.cff.offset as integer), offset: (f.cff.offset as integer), end: ((f.cff.offset + f.cff.length) as integer) }
        (ret, err) = p.parse(num_glyphs)
        if err != nil {
            return (nil, GlyphData {}, false, err)
        }
    } else if f.loca.length != 0 {
        (ret.locations, err) = parse_loca(&f.src, f.loca, f.glyf.offset, index_to_loc_format, num_glyphs)
        if err != nil {
            return (nil, GlyphData {}, false, err)
        }
    } else if f.cblc.length != 0 {
        is_color_bitmap = true
        ret.locations = ([uint32])::with_length(num_glyphs + 1)
    }
    if ret.locations.length() != ((num_glyphs + 1) as integer) {
        return (nil, GlyphData {}, false, err_invalid_location_data)
    }
    return (buf, ret, is_color_bitmap, nil)
}

function (f: &Font).glyph_top_os2(b: &Buffer, ppem: fixed::Int26_6, r: character) -> (int32, Error) {
    let (ind, mutable err) = f.glyph_index(b, r)
    if (err != nil) and (err != err_not_found) {
        return (0, err)
    } else if ind == 0 {
        return (0, nil)
    }
    let mutable min_1: fixed::Int26_6 = 0
    let (seg, _tmp) = f.load_glyph(b, ind, ppem, nil)
    err = _tmp
    if err != nil {
        return (0, err)
    }
    for s in seg {
        for p in s.args {
            if p.y < min_1 {
                min_1 = p.y
            }
        }
    }
    return ((min_1 as int32), nil)
}

function (f: &Font).init_os2_version_below2() -> (int32, int32, Error) {
    let mutable err: Error = nil
    _ = err
    let ppem = (f.units_per_em() as fixed::Int26_6)
    let b: Buffer = Buffer {}
    let (xh, _tmp) = f.glyph_top_os2(&b, ppem, 'x')
    err = _tmp
    if err != nil {
        return (0, 0, err)
    }
    let (ch, _tmp_1) = f.glyph_top_os2(&b, ppem, 'H')
    err = _tmp_1
    if err != nil {
        return (0, 0, err)
    }
    return ((xh as int32), (ch as int32), nil)
}

function (f: &Font).parse_os2(buf: [byte]) -> ([byte], boolean, int32, int32, Error) {
    let mutable err: Error = nil
    _ = err
    if f.os2.length == 0 {
        return (buf, false, 0, 0, nil)
    } else if f.os2.length < 2 {
        return (nil, false, 0, 0, err_invalid_os2_table)
    }
    let (vers, _tmp) = f.src.u16(buf, f.os2, 0)
    err = _tmp
    if err != nil {
        return (nil, false, 0, 0, err)
    }
    if vers < 2 {
        const HEADER_SIZE = 68
        if f.os2.length < HEADER_SIZE {
            return (nil, false, 0, 0, err_invalid_os2_table)
        }
        return (buf, false, 0, 0, nil)
    }
    const HEADER_SIZE_1 = 96
    if f.os2.length < HEADER_SIZE_1 {
        return (nil, false, 0, 0, err_invalid_os2_table)
    }
    let (xh, _tmp_1) = f.src.u16(buf, f.os2, 86)
    err = _tmp_1
    if err != nil {
        return (nil, false, 0, 0, err)
    }
    let (ch, _tmp_2) = f.src.u16(buf, f.os2, 88)
    err = _tmp_2
    if err != nil {
        return (nil, false, 0, 0, err)
    }
    return (buf, true, ((xh as int16) as int32), ((ch as int16) as int32), nil)
}

// PostTable represents an information stored in the PostScript font section.
export struct PostTable {
    export version: uint32 `json:"Version" xml:"Version,xdefault"`,
    export italic_angle: float `json:"ItalicAngle" xml:"ItalicAngle,xdefault"`,
    export underline_position: int16 `json:"UnderlinePosition" xml:"UnderlinePosition,xdefault"`,
    export underline_thickness: int16 `json:"UnderlineThickness" xml:"UnderlineThickness,xdefault"`,
    export is_fixed_pitch: boolean `json:"IsFixedPitch" xml:"IsFixedPitch,xdefault"`,
}

// PostTable returns the information from the font's "post" table. It can
// return nil, if the font doesn't have such a table.
//
// See https://docs.microsoft.com/en-us/typography/opentype/spec/post
export function (f: &Font).post_table() -> &PostTable {
    return f.cached.post
}

function (f: &Font).parse_post(buf: [byte], num_glyphs: int32) -> ([byte], &PostTable, Error) {
    let mutable post: &PostTable = nil
    _ = post
    let mutable err: Error = nil
    _ = err
    const HEADER_SIZE = 32
    if f.post.length < HEADER_SIZE {
        return (nil, nil, err_invalid_post_table)
    }
    let (u, _tmp) = f.src.u32(buf, f.post, 0)
    err = _tmp
    if err != nil {
        return (nil, nil, err)
    }
    when u is {
        0x10000 => {
        }
        0x20000 => {
            if f.post.length < (HEADER_SIZE + 2 + (2 * (num_glyphs as uint32))) {
                return (nil, nil, err_invalid_post_table)
            }
        }
        0x30000 => {
        }
        _ => {
            return (nil, nil, err_unsupported_post_table)
        }
    }
    let (ang, _tmp_1) = f.src.u32(buf, f.post, 4)
    err = _tmp_1
    if err != nil {
        return (nil, nil, err)
    }
    let (up, _tmp_2) = f.src.u16(buf, f.post, 8)
    err = _tmp_2
    if err != nil {
        return (nil, nil, err)
    }
    let (ut, _tmp_3) = f.src.u16(buf, f.post, 10)
    err = _tmp_3
    if err != nil {
        return (nil, nil, err)
    }
    let (fp, _tmp_4) = f.src.u32(buf, f.post, 12)
    err = _tmp_4
    if err != nil {
        return (nil, nil, err)
    }
    post = &PostTable { version: u, italic_angle: ((ang as int32) as float) / 0x10000, underline_position: (up as int16), underline_thickness: (ut as int16), is_fixed_pitch: fp != 0 }
    return (buf, post, nil)
}

// Bounds returns the union of a Font's glyphs' bounds.
//
// In the returned Rectangle26_6's (x, y) coordinates, the Y axis increases
// down.
export function (f: &Font).bounds(b: &Buffer, ppem: fixed::Int26_6, h: font::Hinting) -> (fixed::Rectangle26_6, Error) {
    let mutable r = fixed::Rectangle26_6 { min: fixed::Point26_6 { x: +scale((f.cached.bounds[0] as fixed::Int26_6) * ppem, f.cached.units_per_em), y: -scale((f.cached.bounds[3] as fixed::Int26_6) * ppem, f.cached.units_per_em) }, max: fixed::Point26_6 { x: +scale((f.cached.bounds[2] as fixed::Int26_6) * ppem, f.cached.units_per_em), y: -scale((f.cached.bounds[1] as fixed::Int26_6) * ppem, f.cached.units_per_em) } }
    if h == font::HINTING_FULL {
        r.min.x = (r.min.x + 0) & ~(63 as fixed::Int26_6)
        r.min.y = (r.min.y + 0) & ~(63 as fixed::Int26_6)
        r.max.x = (r.max.x + 63) & ~(63 as fixed::Int26_6)
        r.max.y = (r.max.y + 63) & ~(63 as fixed::Int26_6)
    }
    return (r, nil)
}

type GlyphIndexFunc = (f: &Font, b: &Buffer, r: character) -> (GlyphIndex, Error)

// GlyphIndex returns the glyph index for the given rune.
//
// It returns (0, nil) if there is no glyph for r.
// https://www.microsoft.com/typography/OTSPEC/cmap.htm says that "Character
// codes that do not correspond to any glyph in the font should be mapped to
// glyph index 0. The glyph at this location must be a special glyph
// representing a missing character, commonly known as .notdef."
export function (f: &Font).glyph_index(b: &Buffer, r: character) -> (GlyphIndex, Error) {
    return f.cached.glyph_index(f, b, r)
}

function (f: &Font).view_glyph_data(b: &Buffer, x: GlyphIndex) -> ([byte], uint32, uint32, Error) {
    let mutable buf: [byte] = nil
    _ = buf
    let mutable err: Error = nil
    _ = err
    let xx = (x as integer)
    if f.num_glyphs() <= xx {
        return (nil, 0, 0, err_not_found)
    }
    let i = f.cached.glyph_data.locations[xx + 0]
    let j = f.cached.glyph_data.locations[xx + 1]
    if j < i {
        return (nil, 0, 0, err_invalid_glyph_data_length)
    }
    if (j - i) > MAX_GLYPH_DATA_LENGTH {
        return (nil, 0, 0, err_unsupported_glyph_data_length)
    }
    (buf, err) = b.view(&f.src, (i as integer), ((j - i) as integer))
    return (buf, i, j - i, err)
}

// LoadGlyphOptions are the options to the Font.LoadGlyph method.
export struct LoadGlyphOptions {
}

// LoadGlyph returns the vector segments for the x'th glyph. ppem is the number
// of pixels in 1 em.
//
// If b is non-nil, the segments become invalid to use once b is re-used.
//
// In the returned Segments' (x, y) coordinates, the Y axis increases down.
//
// It returns ErrNotFound if the glyph index is out of range. It returns
// ErrColoredGlyph if the glyph is not a monochrome vector glyph, such as a
// colored (bitmap or vector) emoji glyph.
export function (f: &Font).load_glyph(mutable b: &Buffer, x: GlyphIndex, ppem: fixed::Int26_6, opts: &LoadGlyphOptions) -> (Segments, Error) {
    if b == nil {
        b = &Buffer {}
    }
    b.segments = b.segments[..<0]
    if f.cached.is_color_bitmap {
        return (nil, err_colored_glyph)
    }
    if f.cached.is_post_script {
        let (buf, offset, length, err) = f.view_glyph_data(b, x)
        if err != nil {
            return (nil, err)
        }
        b.psi.type2_charstrings.initialize(f, b, x)
        {
            let err_1 = b.psi.run(PS_CONTEXT_TYPE2_CHARSTRING, buf, offset, length)
            if err_1 != nil {
                return (nil, err_1)
            }
        }
        if not b.psi.type2_charstrings.ended {
            return (nil, err_invalid_cff_table)
        }
    } else {
        {
            let err_2 = load_glyf(f, b, x, 0, 0)
            if err_2 != nil {
                return (nil, err_2)
            }
        }
    }
    for i in 0..<b.segments.length() {
        let mutable a = &b.segments[i].args
        for j in 0..<a.length() {
            a[j].x = +scale(a[j].x * ppem, f.cached.units_per_em)
            a[j].y = -scale(a[j].y * ppem, f.cached.units_per_em)
        }
    }
    return (b.segments, nil)
}

function (f: &Font).glyph_name_format10(x: GlyphIndex) -> (string, Error) {
    if x >= NUM_BUILT_IN_POST_NAMES {
        return ("", err_not_found)
    }
    let i = built_in_post_names_offsets[x + 0]
    let j = built_in_post_names_offsets[x + 1]
    return (BUILT_IN_POST_NAMES_DATA[i..<j], nil)
}

function (f: &Font).glyph_name_format20(mutable b: &Buffer, x: GlyphIndex) -> (string, Error) {
    if b == nil {
        b = &Buffer {}
    }
    const GLYPH_NAME_INDEX_OFFSET = 34
    let (mutable buf, mutable err) = b.view(&f.src, (f.post.offset as integer) + GLYPH_NAME_INDEX_OFFSET + (2 * (x as integer)), 2)
    if err != nil {
        return ("", err)
    }
    let mutable u = u16(buf)
    if u < NUM_BUILT_IN_POST_NAMES {
        let i = built_in_post_names_offsets[u + 0]
        let j = built_in_post_names_offsets[u + 1]
        return (BUILT_IN_POST_NAMES_DATA[i..<j], nil)
    }
    if u > 32767 {
        return ("", err_unsupported_post_table)
    }
    u -= NUM_BUILT_IN_POST_NAMES
    let offset = GLYPH_NAME_INDEX_OFFSET + (2 * f.num_glyphs())
    (buf, err) = b.view(&f.src, (f.post.offset as integer) + offset, (f.post.length as integer) - offset)
    if err != nil {
        return ("", err)
    }
    loop {
        if buf.length() == 0 {
            return ("", err_invalid_post_table)
        }
        let n = 1 + (buf[0] as integer)
        if buf.length() < n {
            return ("", err_invalid_post_table)
        }
        if u == 0 {
            return ((buf[1..<n] as string), nil)
        }
        buf = buf[n..]
        u -= 1
    }
}

// GlyphName returns the name of the x'th glyph.
//
// Not every font contains glyph names. If not present, GlyphName will return
// ("", nil).
//
// If present, the glyph name, provided by the font, is assumed to follow the
// Adobe Glyph List Specification:
// https://github.com/adobe-type-tools/agl-specification/blob/master/README.md
//
// This is also known as the "Adobe Glyph Naming convention", the "Adobe
// document [for] Unicode and Glyph Names" or "PostScript glyph names".
//
// It returns ErrNotFound if the glyph index is out of range.
export function (f: &Font).glyph_name(b: &Buffer, x: GlyphIndex) -> (string, Error) {
    if (x as integer) >= f.num_glyphs() {
        return ("", err_not_found)
    }
    if f.cached.post == nil {
        return ("", nil)
    }
    when f.cached.post.version is {
        0x10000 => {
            return f.glyph_name_format10(x)
        }
        0x20000 => {
            return f.glyph_name_format20(b, x)
        }
        _ => {
            return ("", nil)
        }
    }
}

// GlyphBounds returns the bounding box of the x'th glyph, drawn at a dot equal
// to the origin, and that glyph's advance width. ppem is the number of pixels
// in 1 em.
//
// It returns ErrNotFound if the glyph index is out of range.
//
// The glyph's ascent and descent are equal to -bounds.Min.Y and +bounds.Max.Y.
// The glyph's left-side and right-side bearings are equal to bounds.Min.X and
// advance-bounds.Max.X. A visual depiction of what these metrics are is at
// https://developer.apple.com/library/archive/documentation/TextFonts/Conceptual/CocoaTextArchitecture/Art/glyphterms_2x.png
export function (f: &Font).glyph_bounds(mutable b: &Buffer, x: GlyphIndex, ppem: fixed::Int26_6, h: font::Hinting) -> (fixed::Rectangle26_6, fixed::Int26_6, Error) {
    let mutable advance: fixed::Int26_6 = 0
    _ = advance
    let mutable err: Error = nil
    _ = err
    if (x as integer) >= f.num_glyphs() {
        return (fixed::Rectangle26_6 {}, 0, err_not_found)
    }
    if b == nil {
        b = &Buffer {}
    }
    let mutable metric_index = x
    {
        let n = ((f.cached.num_h_metrics - 1) as GlyphIndex)
        if x > n {
            metric_index = n
        }
    }
    let (buf, _tmp) = b.view(&f.src, (f.hmtx.offset as integer) + (4 * (metric_index as integer)), 2)
    err = _tmp
    if err != nil {
        return (fixed::Rectangle26_6 {}, 0, err)
    }
    advance = (u16(buf) as fixed::Int26_6)
    advance = scale(advance * ppem, f.cached.units_per_em)
    if h == font::HINTING_FULL {
        advance = (advance + 32) & ~63
    }
    let (segments, _tmp_1) = f.load_glyph(b, x, ppem, &LoadGlyphOptions {})
    err = _tmp_1
    if err != nil {
        return (fixed::Rectangle26_6 {}, 0, err)
    }
    return (segments.bounds(), advance, nil)
}

// GlyphAdvance returns the advance width for the x'th glyph. ppem is the
// number of pixels in 1 em.
//
// It returns ErrNotFound if the glyph index is out of range.
export function (f: &Font).glyph_advance(mutable b: &Buffer, mutable x: GlyphIndex, ppem: fixed::Int26_6, h: font::Hinting) -> (fixed::Int26_6, Error) {
    if (x as integer) >= f.num_glyphs() {
        return (0, err_not_found)
    }
    if b == nil {
        b = &Buffer {}
    }
    {
        let n = ((f.cached.num_h_metrics - 1) as GlyphIndex)
        if x > n {
            x = n
        }
    }
    let (buf, err) = b.view(&f.src, (f.hmtx.offset as integer) + (4 * (x as integer)), 2)
    if err != nil {
        return (0, err)
    }
    let mutable adv = (u16(buf) as fixed::Int26_6)
    adv = scale(adv * ppem, f.cached.units_per_em)
    if h == font::HINTING_FULL {
        adv = (adv + 32) & ~63
    }
    return (adv, nil)
}

// Kern returns the horizontal adjustment for the kerning pair (x0, x1). A
// positive kern means to move the glyphs further apart. ppem is the number of
// pixels in 1 em.
//
// It returns ErrNotFound if either glyph index is out of range.
export function (f: &Font).kern(mutable b: &Buffer, x0: GlyphIndex, x1: GlyphIndex, ppem: fixed::Int26_6, h: font::Hinting) -> (fixed::Int26_6, Error) {
    if f.cached.kern_funcs != nil {
        for kf in f.cached.kern_funcs {
            let (adv, err) = kf(x0, x1)
            if err == err_not_found {
                continue
            }
            if err != nil {
                return (0, err)
            }
            let mutable kern = (adv as fixed::Int26_6)
            kern = scale(kern * ppem, f.cached.units_per_em)
            if h == font::HINTING_FULL {
                kern = (kern + 32) & ~63
            }
            return (kern, nil)
        }
        return (0, err_not_found)
    }
    {
        let n = f.num_glyphs()
        if ((x0 as integer) >= n) or ((x1 as integer) >= n) {
            return (0, err_not_found)
        }
    }
    if f.cached.kern_num_pairs == 0 {
        return (0, nil)
    }
    if b == nil {
        b = &Buffer {}
    }
    let key = ((x0 as uint32) << 16) | (x1 as uint32)
    let (mutable lo, mutable hi) = ((0 as int32), f.cached.kern_num_pairs)
    while lo < hi {
        let i = (lo + hi) / 2
        const ENTRY_SIZE = 6
        let (buf, err_1) = b.view(&f.src, ((f.cached.kern_offset + (i * ENTRY_SIZE)) as integer), ENTRY_SIZE)
        if err_1 != nil {
            return (0, err_1)
        }
        let k = u32(buf)
        if k < key {
            lo = i + 1
        } else if k > key {
            hi = i
        } else {
            let mutable kern_1 = ((u16(buf[4..]) as int16) as fixed::Int26_6)
            kern_1 = scale(kern_1 * ppem, f.cached.units_per_em)
            if h == font::HINTING_FULL {
                kern_1 = (kern_1 + 32) & ~63
            }
            return (kern_1, nil)
        }
    }
    return (0, nil)
}

// Metrics returns the metrics of this font.
export function (f: &Font).metrics(b: &Buffer, ppem: fixed::Int26_6, h: font::Hinting) -> (font::Metrics, Error) {
    let mutable m = font::Metrics { height: scale((((f.cached.ascent - f.cached.descent) + f.cached.line_gap) as fixed::Int26_6) * ppem, f.cached.units_per_em), ascent: +scale((f.cached.ascent as fixed::Int26_6) * ppem, f.cached.units_per_em), descent: -scale((f.cached.descent as fixed::Int26_6) * ppem, f.cached.units_per_em), x_height: scale((f.cached.x_height as fixed::Int26_6) * ppem, f.cached.units_per_em), cap_height: scale((f.cached.cap_height as fixed::Int26_6) * ppem, f.cached.units_per_em), caret_slope: image::Point { x: (f.cached.slope[0] as integer), y: (f.cached.slope[1] as integer) } }
    if h == font::HINTING_FULL {
        m.height = (m.height + 63) & ~63
        m.ascent = (m.ascent + 63) & ~63
        m.descent = (m.descent + 63) & ~63
        m.x_height = (m.x_height + 63) & ~63
        m.cap_height = (m.cap_height + 63) & ~63
    }
    return (m, nil)
}

// WriteSourceTo writes the source data (the []byte or io.ReaderAt passed to
// Parse or ParseReaderAt) to w.
//
// It returns the number of bytes written. On success, this is the final offset
// of the furthest SFNT table in the source. This may be less than the length
// of the []byte or io.ReaderAt originally passed.
export function (f: &Font).write_source_to(mutable b: &Buffer, w: io::Writer) -> (int64, Error) {
    if f.initial_offset != 0 {
        return (0, err_unsupported_collection)
    }
    if f.src.b != nil {
        let (n, mutable err) = w.write(f.src.b[..<f.cached.final_table_offset])
        return ((n as int64), err)
    }
    if b == nil {
        b = &Buffer {}
    }
    let final_table_offset = (f.cached.final_table_offset as integer)
    let mutable num_bytes_written = (0 as int64)
    {
        let mutable offset = 0
        while offset < final_table_offset {
            let mutable length = final_table_offset - offset
            if length > 4096 {
                length = 4096
            }
            let (view, mutable err_1) = b.view(&f.src, offset, length)
            if err_1 != nil {
                return (num_bytes_written, err_1)
            }
            let (n_1, _tmp) = w.write(view)
            err_1 = _tmp
            num_bytes_written += (n_1 as int64)
            if err_1 != nil {
                return (num_bytes_written, err_1)
            }
            offset += length
        }
    }
    return (num_bytes_written, nil)
}

// Name returns the name value keyed by the given NameID.
//
// It returns ErrNotFound if there is no value for that key.
export function (f: &Font).name(mutable b: &Buffer, id: NameID) -> (string, Error) {
    if b == nil {
        b = &Buffer {}
    }
    const HEADER_SIZE = 6
    const ENTRY_SIZE = 12
    if f.name_field.length < HEADER_SIZE {
        return ("", err_invalid_name_table)
    }
    let (mutable buf, mutable err) = b.view(&f.src, (f.name_field.offset as integer), HEADER_SIZE)
    if err != nil {
        return ("", err)
    }
    let num_subtables = u16(buf[2..])
    if f.name_field.length < (HEADER_SIZE + (ENTRY_SIZE * (num_subtables as uint32))) {
        return ("", err_invalid_name_table)
    }
    let string_offset = u16(buf[4..])
    let mutable seen = false
    {
        let (mutable i, n) = (0, (num_subtables as integer))
        while i < n {
            let (mutable buf_1, mutable err_1) = b.view(&f.src, (f.name_field.offset as integer) + HEADER_SIZE + (ENTRY_SIZE * i), ENTRY_SIZE)
            if err_1 != nil {
                return ("", err_1)
            }
            if u16(buf_1[6..]) != (id as uint16) {
                i += 1
                continue
            }
            seen = true
            let mutable stringify: ([byte]) -> (string, Error) = nil
            when u32(buf_1) is {
                _ => {
                    i += 1
                    continue
                }
                ((PID_MACINTOSH << 16) | PSID_MACINTOSH_ROMAN) => {
                    stringify = stringify_macintosh
                }
                ((PID_WINDOWS << 16) | PSID_WINDOWS_UCS2) => {
                    stringify = stringify_ucs2
                }
            }
            let name_length = u16(buf_1[8..])
            let name_offset = u16(buf_1[10..])
            (buf_1, err_1) = b.view(&f.src, (f.name_field.offset as integer) + (name_offset as integer) + (string_offset as integer), (name_length as integer))
            if err_1 != nil {
                return ("", err_1)
            }
            return stringify(buf_1)
            i += 1
        }
    }
    if seen {
        return ("", err_unsupported_platform_encoding)
    }
    return ("", err_not_found)
}

function stringify_macintosh(b: [byte]) -> (string, Error) {
    for c in b {
        if c >= 0x80 {
            let (s, _) = charmap::macintosh.new_decoder().bytes(b)
            return ((s as string), nil)
        }
    }
    return ((b as string), nil)
}

function stringify_ucs2(mutable b: [byte]) -> (string, Error) {
    if (b.length() & 1) != 0 {
        return ("", err_invalid_ucs2_string)
    }
    let mutable r = ([character])::with_length(b.length() / 2)
    for i in 0..<r.length() {
        r[i] = (u16(b) as character)
        b = b[2..]
    }
    return ((r as string), nil)
}

// Buffer holds re-usable buffers that can reduce the total memory allocation
// of repeated Font method calls.
//
// See the Font type's documentation comment for more details.
export struct Buffer {
    buf: [byte],
    segments: Segments,
    compound_stack: [struct { glyph_index: GlyphIndex, dx: int16, dy: int16, has_transform: boolean, transform_xx: int16, transform_xy: int16, transform_yx: int16, transform_yy: int16 }; MAX_COMPOUND_STACK_SIZE],
    psi: PsInterpreter,
}

function (mutable b: &Buffer).view(src: &Source, offset: integer, length: integer) -> ([byte], Error) {
    let (buf, err) = src.view(b.buf, offset, length)
    if err != nil {
        return (nil, err)
    }
    if src.view_buffer_writable() {
        b.buf = buf
    }
    return (buf, nil)
}

// Segment is a segment of a vector path.
export struct Segment {
    export op: SegmentOp `json:"Op" xml:"Op,xdefault"`,
    export args: [fixed::Point26_6; 3] `json:"Args" xml:"Args,xdefault"`,
}

// SegmentOp is a vector path segment's operator.
export type SegmentOp = uint32

export const SEGMENT_OP_MOVE_TO: SegmentOp = 0
export const SEGMENT_OP_LINE_TO: SegmentOp = 1
export const SEGMENT_OP_QUAD_TO: SegmentOp = 2
export const SEGMENT_OP_CUBE_TO: SegmentOp = 3

// Segments is a slice of Segment.
export type Segments = [Segment]

// Bounds returns s' bounding box. It returns an empty rectangle if s is empty.
export function (s: Segments).bounds() -> fixed::Rectangle26_6 {
    let mutable bounds: fixed::Rectangle26_6 = fixed::Rectangle26_6 {}
    _ = bounds
    if s.length() == 0 {
        return fixed::Rectangle26_6 {}
    }
    bounds.min.x = ((+(1 << 31) - 1) as fixed::Int26_6)
    bounds.min.y = ((+(1 << 31) - 1) as fixed::Int26_6)
    bounds.max.x = ((-(1 << 31) + 0) as fixed::Int26_6)
    bounds.max.y = ((-(1 << 31) + 0) as fixed::Int26_6)
    for seg in s {
        let mutable n = 1
        when seg.op is {
            SEGMENT_OP_QUAD_TO => {
                n = 2
            }
            SEGMENT_OP_CUBE_TO => {
                n = 3
            }
        }
        {
            let mutable i = 0
            while i < n {
                if bounds.max.x < seg.args[i].x {
                    bounds.max.x = seg.args[i].x
                }
                if bounds.min.x > seg.args[i].x {
                    bounds.min.x = seg.args[i].x
                }
                if bounds.max.y < seg.args[i].y {
                    bounds.max.y = seg.args[i].y
                }
                if bounds.min.y > seg.args[i].y {
                    bounds.min.y = seg.args[i].y
                }
                i += 1
            }
        }
    }
    return bounds
}

// translateArgs applies a translation to args.
function translate_args(mutable args: &[fixed::Point26_6; 3], dx: fixed::Int26_6, dy: fixed::Int26_6) {
    args[0].x += dx
    args[0].y += dy
    args[1].x += dx
    args[1].y += dy
    args[2].x += dx
    args[2].y += dy
}

// transformArgs applies an affine transformation to args. The t?? arguments
// are 2.14 fixed point values.
function transform_args(mutable args: &[fixed::Point26_6; 3], txx: int16, txy: int16, tyx: int16, tyy: int16, dx: fixed::Int26_6, dy: fixed::Int26_6) {
    args[0] = tform(txx, txy, tyx, tyy, dx, dy, args[0])
    args[1] = tform(txx, txy, tyx, tyy, dx, dy, args[1])
    args[2] = tform(txx, txy, tyx, tyy, dx, dy, args[2])
}

function tform(txx: int16, txy: int16, tyx: int16, tyy: int16, dx: fixed::Int26_6, dy: fixed::Int26_6, p: fixed::Point26_6) -> fixed::Point26_6 {
    const HALF = 1 << 13
    return fixed::Point26_6 { x: dx + (((((p.x as int64) * (txx as int64)) + HALF) >> 14) as fixed::Int26_6) + (((((p.y as int64) * (tyx as int64)) + HALF) >> 14) as fixed::Int26_6), y: dy + (((((p.x as int64) * (txy as int64)) + HALF) >> 14) as fixed::Int26_6) + (((((p.y as int64) * (tyy as int64)) + HALF) >> 14) as fixed::Int26_6) }
}
