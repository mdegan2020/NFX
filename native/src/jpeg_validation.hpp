#pragma once

#include "nfx/reader.hpp"

#include <array>
#include <cstdint>

namespace nfx::jpeg {

// libjpeg may discard unread bits at a restart or silently narrow an invalid
// difference to the output type. Verify the decoded samples against the
// original Huffman codes and fill bits before exposing a block to the caller.
struct Code {
    unsigned value = 0, length = 0;
};
using Table = std::array<Code, 17>;

struct Scan {
    std::array<Table, 4> tables{};
    std::array<unsigned, 3> selectors{};
    unsigned predictor = 0, point = 0, restart = 0;
    std::size_t start = 0;
};

inline void check(bool ok, const JPEGBlock& block) {
    if (!ok) throw Error(ErrorCode::malformed, "Invalid lossless JPEG scan.", block.offset);
}

inline unsigned word(const std::uint8_t* p) {
    return static_cast<unsigned>(p[0]) * 256 + p[1];
}

inline Scan scan_header(Bytes src, const Layout& h, const JPEGBlock& block) {
    Scan scan{};
    std::array<unsigned, 3> ids{};
    bool frame = false;
    std::size_t pos = 2;
    while (pos < src.size) {
        check(src.data[pos] == 255, block);
        while (pos < src.size && src.data[pos] == 255) ++pos;
        check(src.size - pos >= 3, block);
        const auto marker = src.data[pos++];
        const std::size_t length = word(src.data + pos);
        check(length >= 2 && length <= src.size - pos, block);
        const auto* raw = src.data + pos + 2;
        auto left = length - 2;
        pos += length;
        if (marker == 0xc3) {
            check(!frame && left == 6 + 3 * h.bands && raw[0] == h.precision &&
                  word(raw + 1) == block.rows && word(raw + 3) == block.columns &&
                  raw[5] == h.bands, block);
            frame = true;
            for (std::size_t b = 0; b < h.bands; ++b) {
                ids[b] = raw[6 + 3 * b];
                check(raw[7 + 3 * b] == 17 && raw[8 + 3 * b] == 0, block);
                for (std::size_t j = 0; j < b; ++j) check(ids[b] != ids[j], block);
            }
        } else if (marker == 0xc4) {
            check(left > 0, block);
            while (left) {
                check(left >= 17 && raw[0] < 4, block);
                auto& table = scan.tables[raw[0]];
                table = {};
                unsigned code = 0;
                std::size_t at = 17;
                for (unsigned i = 1; i <= 16; ++i) {
                    code <<= 1;
                    check(code + raw[i] < (1u << i) && at + raw[i] <= left, block);
                    for (unsigned j = 0; j < raw[i]; ++j) {
                        const auto symbol = raw[at++];
                        check(symbol <= 16 && !table[symbol].length, block);
                        table[symbol] = {code++, i};
                    }
                }
                check(at > 17, block);
                raw += at;
                left -= at;
            }
        } else if (marker == 0xdd) {
            check(left == 2, block);
            scan.restart = word(raw);
        } else if (marker == 0xda) {
            check(frame && left == 4 + 2 * h.bands && raw[0] == h.bands &&
                  scan.restart % block.columns == 0, block);
            for (std::size_t b = 0; b < h.bands; ++b) {
                const auto table = raw[2 + 2 * b];
                check(raw[1 + 2 * b] == ids[b] && table % 16 == 0 && table / 16 < 4, block);
                scan.selectors[b] = table / 16;
            }
            scan.predictor = raw[left - 3];
            scan.point = raw[left - 1];
            check(scan.predictor >= 1 && scan.predictor <= 7 && !raw[left - 2] &&
                  scan.point < h.precision, block);
            scan.start = pos;
            return scan;
        } else {
            check((marker >= 0xe0 && marker <= 0xef) || marker == 0xfe, block);
        }
    }
    throw Error(ErrorCode::malformed, "Missing JPEG scan.", block.offset);
}

class Entropy {
    Bytes src_;
    const JPEGBlock& block_;
    std::size_t pos_;
    std::uint64_t buffer_ = 0;
    unsigned bits_ = 0;

    void take(unsigned value) {
        check(pos_ < src_.size && src_.data[pos_] == value, block_);
        ++pos_;
    }
public:
    Entropy(Bytes src, const JPEGBlock& block, std::size_t pos)
        : src_(src), block_(block), pos_(pos) {}

    void difference(int delta, const Table& table) {
        const auto magnitude = static_cast<unsigned>(delta < 0 ? -delta : delta);
        unsigned category = 0;
        for (auto i = magnitude; i; i >>= 1) ++category;
        const auto code = table[category];
        check(code.length != 0, block_);
        const auto extra = category == 16 ? 0u : category;
        const auto mask = (1u << extra) - 1;
        buffer_ = (buffer_ << code.length) | code.value;
        buffer_ = (buffer_ << extra) | (static_cast<unsigned>(delta - (delta < 0)) & mask);
        bits_ += code.length + extra;
        while (bits_ >= 8) {
            bits_ -= 8;
            const auto value = static_cast<unsigned>((buffer_ >> bits_) & 255);
            take(value);
            if (value == 255) take(0);
        }
    }

    void finish(unsigned marker) {
        if (bits_) {
            const unsigned mask = (1u << bits_) - 1;
            const auto value = static_cast<unsigned>((buffer_ & mask) << (8 - bits_)) |
                               ((1u << (8 - bits_)) - 1);
            take(value);
            if (value == 255) take(0);
            bits_ = 0;
        }
        take(255);
        while (pos_ < src_.size && src_.data[pos_] == 255) ++pos_;
        take(marker);
        if (marker == 217) check(pos_ == src_.size, block_);
    }
};

inline int predict(unsigned predictor, int a, int b, int c) {
    // Divide negative odd differences toward minus infinity (T.81 H.1.2).
    switch (predictor) {
        case 1: return a;
        case 2: return b;
        case 3: return c;
        case 4: return a + b - c;
        case 5: return a + (b - c - (b < c)) / 2;
        case 6: return b + (a - c - (a < c)) / 2;
        default: return (a + b) / 2;
    }
}

template<class T>
void verify(Bytes src, const Layout& h, const JPEGBlock& block, const T* pixels) {
    const auto scan = scan_header(src, h, block);
    Entropy coded(src, block, scan.start);
    const auto interval = scan.restart ? scan.restart / block.columns : block.rows;
    const auto stride = block.columns * h.bands;
    const int initial = 1 << (h.precision - scan.point - 1);
    unsigned rst = 0;
    for (std::size_t row = 0; row < block.rows; ++row) {
        const bool first = row % interval == 0;
        if (first && row) coded.finish(208 + (rst++ % 8));
        for (std::size_t col = 0; col < block.columns; ++col) {
            for (std::size_t b = 0; b < h.bands; ++b) {
                const auto index = row * stride + col * h.bands + b;
                const auto value = static_cast<unsigned>(pixels[index]);
                check(value < (1u << h.precision) && !(value & ((1u << scan.point) - 1)), block);
                const auto sample = [&](std::size_t i) {
                    return static_cast<int>(pixels[i]) >> scan.point;
                };
                int estimate = initial;
                if (first) {
                    if (col) estimate = sample(index - h.bands);
                } else if (col == 0) {
                    estimate = sample(index - stride);
                } else {
                    estimate = predict(scan.predictor, sample(index - h.bands),
                        sample(index - stride), sample(index - stride - h.bands));
                }
                const int delta = sample(index) - estimate;
                const auto wrapped = static_cast<unsigned>(delta + 32768) & 65535;
                coded.difference(static_cast<int>(wrapped) - 32768, scan.tables[scan.selectors[b]]);
            }
        }
    }
    coded.finish(217);
}

} // namespace nfx::jpeg
