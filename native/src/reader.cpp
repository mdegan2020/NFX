#include "nfx/reader.hpp"
#include "nfx/version.hpp"

#include <algorithm>
#include <limits>

namespace nfx {

const char* version() noexcept { return detail::release; }

Error::Error(ErrorCode code_, const char* message, std::size_t offset_)
    : std::runtime_error(message), code(code_), offset(offset_) {}

Bytes Bytes::subspan(std::size_t offset, std::size_t length) const {
    if (!data || offset > size || length > size - offset)
        throw Error(ErrorCode::malformed, "Truncated image data.", offset);
    return {data + offset, length};
}

std::size_t product(std::size_t a, std::size_t b) {
    if (b && a > std::numeric_limits<std::size_t>::max() / b)
        throw Error(ErrorCode::limit, "Image size exceeds addressable memory.");
    return a * b;
}

std::size_t sum(std::size_t a, std::size_t b) {
    if (b > std::numeric_limits<std::size_t>::max() - a)
        throw Error(ErrorCode::limit, "Image offset exceeds addressable memory.");
    return a + b;
}

std::size_t blocks(std::size_t extent, std::size_t width) {
    if (!extent || !width)
        throw Error(ErrorCode::invalid, "Empty image or block dimension.");
    return 1 + (extent - 1) / width;
}

std::size_t Shape::samples() const {
    if (!rows || !columns || !bands || !frames)
        throw Error(ErrorCode::invalid, "Empty image dimension.");
    return product(product(rows, columns), product(bands, frames));
}

std::size_t Shape::bytes() const {
    if (precision < 1 || precision > 16)
        throw Error(ErrorCode::unsupported, "Unsupported sample precision.");
    return product(samples(), precision > 8 ? 2 : 1);
}

void Shape::validate(Output output) const {
    if (!output.data || output.bytes != bytes() ||
        (precision > 8 && reinterpret_cast<std::uintptr_t>(output.data) % alignof(std::uint16_t)))
        throw Error(ErrorCode::invalid, "Incorrect output size or alignment.");
}

Region Region::resolve(const Shape& h, bool wavelet) const {
    if ((!wavelet && reduction) || reduction > 5)
        throw Error(ErrorCode::unsupported, "Unsupported resolution reduction.");
    const auto scale = std::size_t{1} << reduction;
    const auto height = blocks(h.rows, scale);
    const auto width = blocks(h.columns, scale);
    if (!row && !column && !rows && !columns && !reduction)
        return {0, 0, height, width, 0};
    if (!rows || !columns || row >= height || column >= width ||
        rows > height - row || columns > width - column)
        throw Error(ErrorCode::invalid, "Invalid image region.");
    return *this;
}

Shape Region::shape(const Shape& h) const {
    return {rows, columns, h.bands, h.frames, h.precision};
}

Region Region::overlap(const Region& block) const {
    const auto y = std::max(row, block.row);
    const auto x = std::max(column, block.column);
    const auto bottom = std::min(sum(row, rows), sum(block.row, block.rows));
    const auto right = std::min(sum(column, columns), sum(block.column, block.columns));
    if (y >= bottom || x >= right) return {};
    return {y, x, bottom - y, right - x};
}

Shape plan_nc(Bytes input, const Layout& h, std::size_t max_samples) {
    if (!input.data || !max_samples)
        throw Error(ErrorCode::invalid, "Missing NC input or sample budget.");
    if (h.precision != 8 && h.precision != 16)
        throw Error(ErrorCode::unsupported, "Expected NC with 8 or 16 bits.");
    const bool mode_ok = (h.mode == 'B' && h.frames == 1) ||
        (h.mode == 'F' && h.frames > 1 && h.bands == 1) ||
        (h.mode == 'T' && h.frames > 1 && h.bands > 1);
    if (!mode_ok)
        throw Error(ErrorCode::malformed, "Inconsistent NC band and frame layout.");
    const Shape shape{h.rows, h.columns, h.bands, h.frames, h.precision};
    if (shape.samples() > max_samples)
        throw Error(ErrorCode::limit, "Decoded samples exceed MaxPixels.");
    const auto count = product(blocks(h.rows, h.block_rows),
                               blocks(h.columns, h.block_columns));
    const auto pixels = product(count, product(h.block_rows, h.block_columns));
    const auto bytes = product(product(pixels, h.bands), product(h.frames, h.precision / 8));
    if (input.size != bytes)
        throw Error(ErrorCode::malformed, "NC data length disagrees with the block layout.");
    return shape;
}

namespace {
template<class T>
void unpack(Bytes input, const Layout& h, T* target) {
    const auto plane = h.rows * h.columns;
    const auto block_bytes = h.block_rows * h.block_columns * sizeof(T);
    std::size_t offset = 0;
    for (std::size_t by = 0; by < blocks(h.rows, h.block_rows); ++by) {
        const auto y = by * h.block_rows;
        const auto height = std::min(h.block_rows, h.rows - y);
        for (std::size_t bx = 0; bx < blocks(h.columns, h.block_columns); ++bx) {
            const auto x = bx * h.block_columns;
            const auto width = std::min(h.block_columns, h.columns - x);
            for (std::size_t p = 0; p < h.bands * h.frames; ++p) {
                const auto src = input.subspan(offset, block_bytes);
                auto* dst = target + p * plane + x * h.rows + y;
                // Traverse narrow strips to keep destination columns in cache.
                for (std::size_t c0 = 0; c0 < h.block_columns; ) {
                    const auto end = c0 + std::min<std::size_t>(32, h.block_columns - c0);
                    for (std::size_t r = 0; r < h.block_rows; ++r) {
                        auto* ptr = src.data + (r * h.block_columns + c0) * sizeof(T);
                        for (std::size_t c = c0; c < end; ++c, ptr += sizeof(T)) {
                            const auto value = sizeof(T) == 1 ? ptr[0] : (ptr[0] << 8) | ptr[1];
                            if (r < height && c < width)
                                dst[c * h.rows + r] = static_cast<T>(value);
                            else if (value)
                                throw Error(ErrorCode::unsupported,
                                    "Nonzero edge padding is outside the NFX encoding.", offset);
                        }
                    }
                    c0 = end;
                }
                offset += block_bytes;
            }
        }
    }
}
} // namespace

void decode_nc(Bytes input, const Layout& layout, std::size_t max_samples,
               Output output) {
    plan_nc(input, layout, max_samples).validate(output);
    if (layout.precision == 8)
        unpack(input, layout, static_cast<std::uint8_t*>(output.data));
    else
        unpack(input, layout, static_cast<std::uint16_t*>(output.data));
}

} // namespace nfx
