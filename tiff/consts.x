// Copyright 2011 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

module tiff

const LE_HEADER = "II\x2A\x00"
const BE_HEADER = "MM\x00\x2A"
const IFD_LEN = 12

// Data types (p. 14-16 of the spec).
const DT_BYTE = 1
const DT_ASCII = 2
const DT_SHORT = 3
const DT_LONG = 4
const DT_RATIONAL = 5

// The length of one instance of each data type in bytes.
let lengths = ([uint32; 6]) { 0, 1, 1, 2, 4, 8 }

// Tags (see p. 28-41 of the spec).
const T_IMAGE_WIDTH = 256
const T_IMAGE_LENGTH = 257
const T_BITS_PER_SAMPLE = 258
const T_COMPRESSION = 259
const T_PHOTOMETRIC_INTERPRETATION = 262
const T_FILL_ORDER = 266
const T_STRIP_OFFSETS = 273
const T_SAMPLES_PER_PIXEL = 277
const T_ROWS_PER_STRIP = 278
const T_STRIP_BYTE_COUNTS = 279
const T_T4_OPTIONS = 292
const T_T6_OPTIONS = 293
const T_TILE_WIDTH = 322
const T_TILE_LENGTH = 323
const T_TILE_OFFSETS = 324
const T_TILE_BYTE_COUNTS = 325
const T_X_RESOLUTION = 282
const T_Y_RESOLUTION = 283
const T_RESOLUTION_UNIT = 296
const T_PREDICTOR = 317
const T_COLOR_MAP = 320
const T_EXTRA_SAMPLES = 338
const T_SAMPLE_FORMAT = 339

// Compression types (defined in various places in the spec and supplements).
const C_NONE = 1
const C_CCITT = 2
const C_G3 = 3
const C_G4 = 4
const C_LZW = 5
const C_JPEG_OLD = 6
const C_JPEG = 7
const C_DEFLATE = 8
const C_PACK_BITS = 32773
const C_DEFLATE_OLD = 32946

// Photometric interpretation values (see p. 37 of the spec).
const P_WHITE_IS_ZERO = 0
const P_BLACK_IS_ZERO = 1
const P_RGB = 2
const P_PALETTED = 3
const P_TRANS_MASK = 4
const P_CMYK = 5
const P_Y_CB_CR = 6
const P_CIE_LAB = 8

// Values for the tPredictor tag (page 64-65 of the spec).
const PR_NONE = 1
const PR_HORIZONTAL = 2

// Values for the tResolutionUnit tag (page 18).
const RES_NONE = 1
const RES_PER_INCH = 2
const RES_PER_CM = 3

// imageMode represents the mode of the image.
type ImageMode = integer

const M_BILEVEL: ImageMode = 0
const M_PALETTED: ImageMode = 1
const M_GRAY: ImageMode = 2
const M_GRAY_INVERT: ImageMode = 3
const M_RGB: ImageMode = 4
const M_RGBA: ImageMode = 5
const M_NRGBA: ImageMode = 6
const M_CMYK: ImageMode = 7

// CompressionType describes the type of compression used in Options.
export type CompressionType = integer

// Constants for supported compression types.
export const UNCOMPRESSED: CompressionType = 0
export const DEFLATE: CompressionType = 1
export const LZW: CompressionType = 2
export const CCITT_GROUP3: CompressionType = 3
export const CCITT_GROUP4: CompressionType = 4

// specValue returns the compression type constant from the TIFF spec that
// is equivalent to c.
function (c: CompressionType).spec_value() -> uint32 {
    when c is {
        LZW => {
            return C_LZW
        }
        DEFLATE => {
            return C_DEFLATE
        }
        CCITT_GROUP3 => {
            return C_G3
        }
        CCITT_GROUP4 => {
            return C_G4
        }
    }
    return C_NONE
}
