#pragma once

#include <cstddef>
#include <cstdint>
#include <stdexcept>

namespace nfx {

enum class ErrorCode { invalid, malformed, unsupported, limit, codec };

struct Error : std::runtime_error {
    ErrorCode code;
    std::size_t offset;
    std::size_t job = 0; // One-based for a failed batch member, zero otherwise.
    Error(ErrorCode code, const char* message, std::size_t offset = 0);
};

// All buffers are borrowed for a single synchronous call. A failed decode
// invalidates the output. Callers must supply separate input/output storage.
struct Bytes {
    const std::uint8_t* data;
    std::size_t size;
    Bytes subspan(std::size_t offset, std::size_t length) const;
};

struct Output {
    void* data;
    std::size_t bytes;
};

struct Layout {
    std::size_t rows, columns, bands, frames;
    std::size_t block_rows, block_columns;
    std::size_t precision;
    char mode;
};

struct Shape {
    std::size_t rows, columns, bands, frames;
    std::size_t precision;

    std::size_t samples() const;
    std::size_t bytes() const;
    void validate(Output output) const;
};

std::size_t product(std::size_t a, std::size_t b);
std::size_t sum(std::size_t a, std::size_t b);
std::size_t blocks(std::size_t extent, std::size_t width);

// Preflight the entire layout and budget before allocating storage.
// Samples in Output are column-major in row, column, band, frame order.
Shape plan_nc(Bytes input, const Layout& layout, std::size_t max_samples);
void decode_nc(Bytes input, const Layout& layout, std::size_t max_samples,
               Output output);

// Row-major NITF block directory. Each entry describes an entire SOI..EOI
// frame, including stored padding, with offsets relative to the segment.
// A zero-initialized entry denotes an omitted M5 block. The NITF layer
// validates the mask table and supplies its size and decoded fill value.
struct JPEGBlock {
    std::size_t offset, length, rows, columns;
};
struct JPEGIndex {
    const JPEGBlock* data;
    std::size_t count;
    std::size_t data_offset = 0;
    std::size_t fill = 0;
};
Shape plan_jpeg(Bytes input, const Layout& layout, JPEGIndex index,
                std::size_t max_samples);
void decode_jpeg(Bytes input, const Layout& layout, JPEGIndex index,
                 std::size_t max_samples, Output output, std::size_t threads = 1);

// Zero-origin, unsigned full-resolution JPEG 2000. Profile and TRE
// constraints are enforced by the NITF layer. The decoder checks SIZ,
// component geometry, output bounds and the aggregate allocation limit.
struct WaveletJob {
    Bytes input;
    Shape shape;
    Output output;
};
Shape plan_wavelet(Bytes input, std::size_t max_samples);
void decode_wavelets(const WaveletJob* jobs, std::size_t count,
                     std::size_t max_samples, std::size_t threads);

} // namespace nfx
