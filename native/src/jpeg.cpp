#include "nfx/reader.hpp"
#include "jpeg_validation.hpp"
#include "parallel.hpp"

#include <turbojpeg.h>

#include <algorithm>
#include <memory>
#include <vector>

namespace nfx {
namespace {

using Decoder = std::unique_ptr<void, decltype(&tj3Destroy)>;

void checked(int result, tjhandle handle, std::size_t offset) {
    if (result != 0) throw Error(ErrorCode::codec, tj3GetErrorStr(handle), offset);
}

Region position(const Layout& h, std::size_t k) {
    const auto across = blocks(h.columns, h.block_columns);
    const auto y = k / across * h.block_rows;
    const auto x = k % across * h.block_columns;
    return {y, x, std::min(h.block_rows, h.rows - y), std::min(h.block_columns, h.columns - x)};
}

Decoder header(Bytes src, const Layout& h, const JPEGBlock& block) {
    if (src.size < 4 || src.data[0] != 255 || src.data[1] != 216 ||
        src.data[src.size - 2] != 255 || src.data[src.size - 1] != 217)
        throw Error(ErrorCode::malformed, "Expected one complete JPEG frame.", block.offset);
    Decoder decoder(tj3Init(TJINIT_DECOMPRESS), &tj3Destroy);
    if (!decoder) throw std::bad_alloc();
    const auto d = decoder.get();
    checked(tj3Set(d, TJPARAM_STOPONWARNING, 1), d, block.offset);
    checked(tj3Set(d, TJPARAM_SCANLIMIT, 1), d, block.offset);
    checked(tj3DecompressHeader(d, src.data, src.size), d, block.offset);
    if (tj3Get(d, TJPARAM_LOSSLESS) != 1 ||
        tj3Get(d, TJPARAM_PRECISION) != static_cast<int>(h.precision) ||
        tj3Get(d, TJPARAM_JPEGWIDTH) != static_cast<int>(block.columns) ||
        tj3Get(d, TJPARAM_JPEGHEIGHT) != static_cast<int>(block.rows) ||
        tj3Get(d, TJPARAM_COLORSPACE) != (h.bands == 1 ? TJCS_GRAY : TJCS_RGB))
        throw Error(ErrorCode::malformed, "Lossless JPEG block header mismatch.", block.offset);
    return decoder;
}

template<class In>
void check_pad(const In* pixels, const Layout& h, const JPEGBlock& block,
               Region extent, std::size_t fill) {
    // TMR describes all significant pixels of a touched block. The match
    // can be outside the requested crop. Ignore physical edge padding.
    for (std::size_t y = 0; y < extent.rows; ++y) {
        const auto* src = pixels + y * block.columns * h.bands;
        for (std::size_t x = 0; x < extent.columns; ++x, src += h.bands) {
            if (src[0] == static_cast<In>(fill) &&
                (h.bands == 1 || (src[1] == src[0] && src[2] == src[0])))
                return;
        }
    }
    throw Error(ErrorCode::malformed, "No pad pixel in a block flagged by TMR.", block.offset);
}

template<class Out, class In>
void copy_block(Out* target, const Layout& h, const JPEGBlock& block, Region extent,
                const In* pixels, Region area, Region overlap, bool pad, std::size_t fill) {
    if (pad) check_pad(pixels, h, block, extent, fill);
    const auto plane = area.rows * area.columns;
    const auto y = overlap.row - area.row;
    const auto x = overlap.column - area.column;
    const auto sy = overlap.row - extent.row;
    const auto sx = overlap.column - extent.column;
    for (std::size_t c0 = 0; c0 < overlap.columns; c0 += 32) {
        const auto end = std::min(c0 + 32, overlap.columns);
        for (std::size_t r = 0; r < overlap.rows; ++r) {
            auto* dst = target + y + r + (x + c0) * area.rows;
            const auto* src = pixels + ((sy + r) * block.columns + sx + c0) * h.bands;
            for (std::size_t c = c0; c < end; ++c) {
                for (std::size_t b = 0; b < h.bands; ++b)
                    dst[(c - c0) * area.rows + b * plane] = static_cast<Out>(*src++);
            }
        }
    }
}

template<class T>
void fill_block(T* target, const Shape& h, Region p, std::size_t value) {
    for (std::size_t b = 0; b < h.bands; ++b) {
        for (std::size_t c = 0; c < p.columns; ++c) {
            T* dst = target + p.row + (p.column + c + b * h.columns) * h.rows;
            std::fill_n(dst, p.rows, static_cast<T>(value));
        }
    }
}

void decode_block(Bytes src, const Layout& h, const JPEGBlock& block, Region p,
                  Output output, Region area, Region overlap, bool pad, std::size_t fill) {
    auto decoder = header(src, h, block);
    const auto d = decoder.get();
    const auto count = product(product(block.rows, block.columns), h.bands);
    const int format = h.bands == 1 ? TJPF_GRAY : TJPF_RGB;
    if (h.precision <= 8) {
        std::vector<unsigned char> values(count);
        checked(tj3Decompress8(d, src.data, src.size, values.data(), 0, format), d, block.offset);
        jpeg::verify(src, h, block, values.data());
        copy_block(static_cast<std::uint8_t*>(output.data), h, block, p,
                   values.data(), area, overlap, pad, fill);
    } else if (h.precision <= 12) {
        std::vector<short> values(count);
        checked(tj3Decompress12(d, src.data, src.size, values.data(), 0, format), d, block.offset);
        jpeg::verify(src, h, block, values.data());
        copy_block(static_cast<std::uint16_t*>(output.data), h, block, p,
                   values.data(), area, overlap, pad, fill);
    } else {
        std::vector<unsigned short> values(count);
        checked(tj3Decompress16(d, src.data, src.size, values.data(), 0, format), d, block.offset);
        jpeg::verify(src, h, block, values.data());
        copy_block(static_cast<std::uint16_t*>(output.data), h, block, p,
                   values.data(), area, overlap, pad, fill);
    }
}
} // namespace

Shape plan_jpeg(Bytes input, const Layout& h, JPEGIndex index,
                std::size_t max_samples, Region region) {
    if (!input.data || !index.data || !max_samples)
        throw Error(ErrorCode::invalid, "Missing JPEG payload, directory or sample budget.");
    const bool mono = h.bands == 1 && h.mode == 'B' && h.precision >= 2 && h.precision <= 16;
    const bool rgb = h.bands == 3 && h.mode == 'P' && h.precision == 8;
    if ((!mono && !rgb) || h.frames != 1 || h.block_rows > 65500 || h.block_columns > 65500)
        throw Error(ErrorCode::unsupported, "Unsupported predictive JPEG layout.");
    const Shape source{h.rows, h.columns, h.bands, 1, h.precision};
    const auto shape = region.resolve(source).shape(source);
    if (shape.samples() > max_samples)
        throw Error(ErrorCode::limit, "Decoded samples exceed MaxPixels.");
    shape.bytes();
    const auto count = product(blocks(h.rows, h.block_rows), blocks(h.columns, h.block_columns));
    if (count != index.count)
        throw Error(ErrorCode::malformed, "JPEG block count disagrees with the image grid.");
    if (index.data_offset > input.size || (index.data_offset && index.data_offset < 10) ||
        (!index.data_offset && index.fill) || index.fill >= (std::size_t{1} << h.precision))
        throw Error(ErrorCode::malformed, "Invalid JPEG mask length or fill value.");
    std::size_t end = index.data_offset;
    for (std::size_t k = 0; k < count; ++k) {
        const auto& b = index.data[k];
        if (!b.length && index.data_offset) {
            if (b.rows || b.columns || b.offset || (index.has_pad && index.has_pad[k]))
                throw Error(ErrorCode::malformed, "Invalid omitted JPEG block.");
            continue;
        }
        const auto p = position(h, k);
        const auto src = input.subspan(b.offset, b.length);
        if (b.offset != end || (b.rows != p.rows && b.rows != h.block_rows) ||
            (b.columns != p.columns && b.columns != h.block_columns) ||
            b.length < (product(product(b.rows, b.columns), h.bands) + 7) / 8)
            throw Error(ErrorCode::malformed, "Invalid JPEG block dimensions or length.", b.offset);
        if (src.size < 4 || src.data[0] != 255 || src.data[1] != 216 ||
            src.data[src.size - 2] != 255 || src.data[src.size - 1] != 217)
            throw Error(ErrorCode::malformed, "Truncated lossless JPEG frame.", b.offset);
        jpeg::scan_header(src, h, b);
        end = b.offset + b.length;
    }
    if (end != input.size) throw Error(ErrorCode::malformed, "Unexpected bytes after JPEG.", end);
    return shape;
}

void decode_jpeg(Bytes input, const Layout& h, JPEGIndex index,
                 std::size_t max_samples, Output output, std::size_t threads, Region region) {
    const auto shape = plan_jpeg(input, h, index, max_samples, region);
    shape.validate(output);
    const auto area = region.resolve({h.rows, h.columns, h.bands, 1, h.precision});
    const auto across = blocks(h.columns, h.block_columns);
    const auto top = area.row / h.block_rows, left = area.column / h.block_columns;
    const auto down = blocks(area.row + area.rows, h.block_rows) - top;
    const auto wide = blocks(area.column + area.columns, h.block_columns) - left;
    detail::parallel_for(product(down, wide), threads, [&](std::size_t j) {
        const auto k = (top + j / wide) * across + left + j % wide;
        const auto& b = index.data[k];
        const auto p = position(h, k);
        auto overlap = area.overlap(p);
        if (b.length) {
            decode_block(input.subspan(b.offset, b.length), h, b, p, output, area, overlap,
                         index.has_pad && index.has_pad[k], index.fill);
            return;
        }
        overlap.row -= area.row;
        overlap.column -= area.column;
        if (h.precision <= 8)
            fill_block(static_cast<std::uint8_t*>(output.data), shape, overlap, index.fill);
        else
            fill_block(static_cast<std::uint16_t*>(output.data), shape, overlap, index.fill);
    });
}

} // namespace nfx
