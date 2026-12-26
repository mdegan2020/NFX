#pragma once

#include <cstddef>
#include <cstdint>
#include <stdexcept>

namespace nfx {

enum class ErrorCode { invalid, malformed, unsupported, limit, codec };

struct Error : std::runtime_error {
    ErrorCode code;
    std::size_t offset;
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

} // namespace nfx
