// Copyright 2011 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

// Package vp8 implements a decoder for the VP8 lossy image format.
//
// The VP8 specification is RFC 6386.

module vp8

import errors
import image
import io

// limitReader wraps an io.Reader to read at most n bytes from it.
struct LimitReader {
    r: io::Reader,
    n: integer,
}

// ReadFull reads exactly len(p) bytes into p.
export function (mutable r: &LimitReader).read_full(p: [byte]) -> Error {
    if p.length() > r.n {
        return io::err_unexpected_eof
    }
    let (n, err) = io::read_full(r.r, p)
    r.n -= n
    return err
}

// FrameHeader is a frame header, as specified in section 9.1.
export struct FrameHeader {
    export key_frame: boolean `json:"KeyFrame" xml:"KeyFrame,xdefault"`,
    export version_number: uint8 `json:"VersionNumber" xml:"VersionNumber,xdefault"`,
    export show_frame: boolean `json:"ShowFrame" xml:"ShowFrame,xdefault"`,
    export first_partition_len: uint32 `json:"FirstPartitionLen" xml:"FirstPartitionLen,xdefault"`,
    export width: integer `json:"Width" xml:"Width,xdefault"`,
    export height: integer `json:"Height" xml:"Height,xdefault"`,
    export x_scale: uint8 `json:"XScale" xml:"XScale,xdefault"`,
    export y_scale: uint8 `json:"YScale" xml:"YScale,xdefault"`,
}

const N_SEGMENT = 4
const N_SEGMENT_PROB = 3

// segmentHeader holds segment-related header information.
struct SegmentHeader {
    use_segment: boolean,
    update_map: boolean,
    relative_delta: boolean,
    quantizer: [int8; N_SEGMENT],
    filter_strength: [int8; N_SEGMENT],
    prob: [uint8; N_SEGMENT_PROB],
}

const N_REF_LF_DELTA = 4
const N_MODE_LF_DELTA = 4

// filterHeader holds filter-related header information.
struct FilterHeader {
    simple: boolean,
    level: int8,
    sharpness: uint8,
    use_lf_delta: boolean,
    ref_lf_delta: [int8; N_REF_LF_DELTA],
    mode_lf_delta: [int8; N_MODE_LF_DELTA],
    per_segment_level: [int8; N_SEGMENT],
}

// mb is the per-macroblock decode state. A decoder maintains mbw+1 of these
// as it is decoding macroblocks left-to-right and top-to-bottom: mbw for the
// macroblocks in the row above, and one for the macroblock to the left.
struct Mb {
    pred: [uint8; 4],
    nz_mask: uint8,
    nz_y16: uint8,
}

// Decoder decodes VP8 bitstreams into frames. Decoding one frame consists of
// calling Init, DecodeFrameHeader and then DecodeFrame in that order.
// A Decoder can be re-used to decode multiple frames.
export struct Decoder {
    r: LimitReader,
    scratch: [byte; 8],
    img: &image::YCbCr,
    mbw: integer,
    mbh: integer,
    frame_header: FrameHeader,
    segment_header: SegmentHeader,
    filter_header: FilterHeader,
    fp: Partition,
    op: [Partition; 8],
    n_op: integer,
    quant: [Quant; N_SEGMENT],
    token_prob: [[[[uint8; N_PROB]; N_CONTEXT]; N_BAND]; N_PLANE],
    use_skip_prob: boolean,
    skip_prob: uint8,
    filter_params: [[FilterParam; 2]; N_SEGMENT],
    per_mb_filter_params: [FilterParam],
    segment: integer,
    left_mb: Mb,
    up_mb: [Mb],
    nz_dc_mask: uint32,
    nz_ac_mask: uint32,
    use_pred_y16: boolean,
    pred_y16: uint8,
    pred_c8: uint8,
    pred_y4: [[uint8; 4]; 4],
    coeff: [int16; (1 * 16 * 16) + (2 * 8 * 8) + (1 * 4 * 4)],
    ybr: [[uint8; 32]; 1 + 16 + 1 + 8],
}

// NewDecoder returns a new Decoder.
export function new_decoder() -> &Decoder {
    return &Decoder {}
}

// Init initializes the decoder to read at most n bytes from r.
export function (mutable d: &Decoder).init(r: io::Reader, n: integer) {
    d.r = LimitReader { r: r, n: n }
}

// DecodeFrameHeader decodes the frame header.
export function (mutable d: &Decoder).decode_frame_header() -> (FrameHeader, Error) {
    let mutable err: Error = nil
    _ = err
    let mutable b = d.scratch[..<3]
    {
        err = d.r.read_full(b)
        if err != nil {
            return (FrameHeader {}, err)
        }
    }
    d.frame_header.key_frame = (b[0] & 1) == 0
    d.frame_header.version_number = (b[0] >> 1) & 7
    d.frame_header.show_frame = ((b[0] >> 4) & 1) == 1
    d.frame_header.first_partition_len = ((b[0] as uint32) >> 5) | ((b[1] as uint32) << 3) | ((b[2] as uint32) << 11)
    if not d.frame_header.key_frame {
        return (d.frame_header, nil)
    }
    b = d.scratch[..<7]
    {
        err = d.r.read_full(b)
        if err != nil {
            return (FrameHeader {}, err)
        }
    }
    if (b[0] != 0x9d) or (b[1] != 0x01) or (b[2] != 0x2a) {
        err = errors::new("vp8: invalid format")
        return (FrameHeader {}, err)
    }
    d.frame_header.width = (((b[4] & 0x3f) as integer) << 8) | (b[3] as integer)
    d.frame_header.height = (((b[6] & 0x3f) as integer) << 8) | (b[5] as integer)
    d.frame_header.x_scale = b[4] >> 6
    d.frame_header.y_scale = b[6] >> 6
    d.mbw = (d.frame_header.width + 0x0f) >> 4
    d.mbh = (d.frame_header.height + 0x0f) >> 4
    d.segment_header = SegmentHeader { prob: ([uint8; 3]) { 0xff, 0xff, 0xff } }
    d.token_prob = default_token_prob
    d.segment = 0
    return (d.frame_header, nil)
}

// ensureImg ensures that d.img is large enough to hold the decoded frame.
function (mutable d: &Decoder).ensure_img() {
    if d.img != nil {
        let (p0, p1) = (d.img.rect.min, d.img.rect.max)
        if (p0.x == 0) and (p0.y == 0) and (p1.x >= (16 * d.mbw)) and (p1.y >= (16 * d.mbh)) {
            return
        }
    }
    let m = image::new_y_cb_cr(image::rect(0, 0, 16 * d.mbw, 16 * d.mbh), image::Y_CB_CR_SUBSAMPLE_RATIO420)
    d.img = assert_as<&image::YCbCr>(m.sub_image(image::rect(0, 0, d.frame_header.width, d.frame_header.height)))
    d.per_mb_filter_params = ([FilterParam])::with_length(d.mbw * d.mbh)
    d.up_mb = ([Mb])::with_length(d.mbw)
}

// parseSegmentHeader parses the segment header, as specified in section 9.3.
function (mutable d: &Decoder).parse_segment_header() {
    d.segment_header.use_segment = d.fp.read_bit(UNIFORM_PROB)
    if not d.segment_header.use_segment {
        d.segment_header.update_map = false
        return
    }
    d.segment_header.update_map = d.fp.read_bit(UNIFORM_PROB)
    if d.fp.read_bit(UNIFORM_PROB) {
        d.segment_header.relative_delta = not d.fp.read_bit(UNIFORM_PROB)
        for i in 0..<d.segment_header.quantizer.length() {
            d.segment_header.quantizer[i] = (d.fp.read_optional_int(UNIFORM_PROB, 7) as int8)
        }
        for i_1 in 0..<d.segment_header.filter_strength.length() {
            d.segment_header.filter_strength[i_1] = (d.fp.read_optional_int(UNIFORM_PROB, 6) as int8)
        }
    }
    if not d.segment_header.update_map {
        return
    }
    for i_2 in 0..<d.segment_header.prob.length() {
        if d.fp.read_bit(UNIFORM_PROB) {
            d.segment_header.prob[i_2] = (d.fp.read_uint(UNIFORM_PROB, 8) as uint8)
        } else {
            d.segment_header.prob[i_2] = 0xff
        }
    }
}

// parseFilterHeader parses the filter header, as specified in section 9.4.
function (mutable d: &Decoder).parse_filter_header() {
    d.filter_header.simple = d.fp.read_bit(UNIFORM_PROB)
    d.filter_header.level = (d.fp.read_uint(UNIFORM_PROB, 6) as int8)
    d.filter_header.sharpness = (d.fp.read_uint(UNIFORM_PROB, 3) as uint8)
    d.filter_header.use_lf_delta = d.fp.read_bit(UNIFORM_PROB)
    if d.filter_header.use_lf_delta and d.fp.read_bit(UNIFORM_PROB) {
        for i in 0..<d.filter_header.ref_lf_delta.length() {
            d.filter_header.ref_lf_delta[i] = (d.fp.read_optional_int(UNIFORM_PROB, 6) as int8)
        }
        for i_1 in 0..<d.filter_header.mode_lf_delta.length() {
            d.filter_header.mode_lf_delta[i_1] = (d.fp.read_optional_int(UNIFORM_PROB, 6) as int8)
        }
    }
    if d.filter_header.level == 0 {
        return
    }
    if d.segment_header.use_segment {
        for i_2 in 0..<d.filter_header.per_segment_level.length() {
            let mutable strength = d.segment_header.filter_strength[i_2]
            if d.segment_header.relative_delta {
                strength += d.filter_header.level
            }
            d.filter_header.per_segment_level[i_2] = strength
        }
    } else {
        d.filter_header.per_segment_level[0] = d.filter_header.level
    }
    d.compute_filter_params()
}

// parseOtherPartitions parses the other partitions, as specified in section 9.5.
function (mutable d: &Decoder).parse_other_partitions() -> Error {
    const MAX_NOP = 1 << 3
    let mutable part_lens: [integer; MAX_NOP] = ([integer; MAX_NOP])::zero()
    d.n_op = 1 << d.fp.read_uint(UNIFORM_PROB, 2)
    let n = 3 * (d.n_op - 1)
    part_lens[d.n_op - 1] = d.r.n - n
    if part_lens[d.n_op - 1] < 0 {
        return io::err_unexpected_eof
    }
    if n > 0 {
        let mutable buf = ([byte])::with_length(n)
        {
            let err = d.r.read_full(buf)
            if err != nil {
                return err
            }
        }
        {
            let mutable i = 0
            while i < (d.n_op - 1) {
                let pl = (buf[(3 * i) + 0] as integer) | ((buf[(3 * i) + 1] as integer) << 8) | ((buf[(3 * i) + 2] as integer) << 16)
                if pl > part_lens[d.n_op - 1] {
                    return io::err_unexpected_eof
                }
                part_lens[i] = pl
                part_lens[d.n_op - 1] -= pl
                i += 1
            }
        }
    }
    if (1 << 24) <= part_lens[d.n_op - 1] {
        return errors::new("vp8: too much data to decode")
    }
    let mutable buf_1 = ([byte])::with_length(d.r.n)
    {
        let err_1 = d.r.read_full(buf_1)
        if err_1 != nil {
            return err_1
        }
    }
    for (i_1, pl_1) in part_lens {
        if i_1 == d.n_op {
            break
        }
        d.op[i_1].init_1(buf_1[..<pl_1])
        buf_1 = buf_1[pl_1..]
    }
    return nil
}

// parseOtherHeaders parses header information other than the frame header.
function (mutable d: &Decoder).parse_other_headers() -> Error {
    let first_partition = ([byte])::with_length(d.frame_header.first_partition_len)
    {
        let err = d.r.read_full(first_partition)
        if err != nil {
            return err
        }
    }
    d.fp.init_1(first_partition)
    if d.frame_header.key_frame {
        d.fp.read_bit(UNIFORM_PROB)
        d.fp.read_bit(UNIFORM_PROB)
    }
    d.parse_segment_header()
    d.parse_filter_header()
    {
        let err_1 = d.parse_other_partitions()
        if err_1 != nil {
            return err_1
        }
    }
    d.parse_quant()
    if not d.frame_header.key_frame {
        return errors::new("vp8: Golden / AltRef frames are not implemented")
    }
    d.fp.read_bit(UNIFORM_PROB)
    d.parse_token_prob()
    d.use_skip_prob = d.fp.read_bit(UNIFORM_PROB)
    if d.use_skip_prob {
        d.skip_prob = (d.fp.read_uint(UNIFORM_PROB, 8) as uint8)
    }
    if d.fp.unexpected_eof {
        return io::err_unexpected_eof
    }
    return nil
}

// DecodeFrame decodes the frame and returns it as an YCbCr image.
// The image's contents are valid up until the next call to Decoder.Init.
export function (mutable d: &Decoder).decode_frame() -> (&image::YCbCr, Error) {
    d.ensure_img()
    {
        let err = d.parse_other_headers()
        if err != nil {
            return (nil, err)
        }
    }
    {
        let mutable mbx = 0
        while mbx < d.mbw {
            d.up_mb[mbx] = Mb {}
            mbx += 1
        }
    }
    {
        let mutable mby = 0
        while mby < d.mbh {
            d.left_mb = Mb {}
            {
                let mutable mbx_1 = 0
                while mbx_1 < d.mbw {
                    let skip = d.reconstruct(mbx_1, mby)
                    let mutable fs = d.filter_params[d.segment][btou(not d.use_pred_y16)]
                    fs.inner = fs.inner or not skip
                    d.per_mb_filter_params[(d.mbw * mby) + mbx_1] = fs
                    mbx_1 += 1
                }
            }
            mby += 1
        }
    }
    if d.fp.unexpected_eof {
        return (nil, io::err_unexpected_eof)
    }
    {
        let mutable i = 0
        while i < d.n_op {
            if d.op[i].unexpected_eof {
                return (nil, io::err_unexpected_eof)
            }
            i += 1
        }
    }
    if d.filter_header.level != 0 {
        if d.filter_header.simple {
            d.simple_filter()
        } else {
            d.normal_filter()
        }
    }
    return (d.img, nil)
}
