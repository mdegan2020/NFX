#include "nfx/reader.hpp"
#include <turbojpeg.h>

#include <cstdlib>
#include <iostream>
#include <memory>
#include <vector>

namespace {
using namespace nfx;

void expect(bool ok) {
    if (!ok) throw std::runtime_error("Unexpected predictive JPEG result.");
}

template<class F> void fails(F run) {
    try { run(); }
    catch (const Error&) { return; }
    throw std::runtime_error("Expected a controlled JPEG error.");
}

template<class T>
void test(int precision, int bands, int predictor) {
    const auto mask = (1U << precision) - 1;
    std::vector<T> plane(9 * 11 * bands);
    for (std::size_t i = 0; i < plane.size(); ++i)
        plane[i] = static_cast<T>((i * i * 797 + i * 23) & mask);
    std::unique_ptr<void, decltype(&tj3Destroy)> enc(tj3Init(TJINIT_COMPRESS), &tj3Destroy);
    expect(enc && tj3Set(enc.get(), TJPARAM_LOSSLESS, 1) == 0 &&
           tj3Set(enc.get(), TJPARAM_LOSSLESSPSV, predictor) == 0 &&
           tj3Set(enc.get(), TJPARAM_PRECISION, precision) == 0 &&
           tj3Set(enc.get(), TJPARAM_RESTARTROWS, 3) == 0);
    unsigned char* raw = nullptr;
    std::size_t length = 0;
    int rc;
    if constexpr (sizeof(T) == 1) {
        rc = tj3Compress8(enc.get(), plane.data(), 11, 0, 9,
                          bands == 1 ? TJPF_GRAY : TJPF_RGB, &raw, &length);
    } else if (precision <= 12) {
        std::vector<short> tmp(plane.begin(), plane.end());
        rc = tj3Compress12(enc.get(), tmp.data(), 11, 0, 9, TJPF_GRAY, &raw, &length);
    } else {
        rc = tj3Compress16(enc.get(), plane.data(), 11, 0, 9, TJPF_GRAY, &raw, &length);
    }
    std::unique_ptr<unsigned char, decltype(&tj3Free)> jpeg(raw, &tj3Free);
    if (rc) throw std::runtime_error(tj3GetErrorStr(enc.get()));

    const Layout h{15, 19, static_cast<std::size_t>(bands), 1, 9, 11,
                   static_cast<std::size_t>(precision), bands == 1 ? 'B' : 'P'};
    std::vector<unsigned char> payload;
    std::vector<JPEGBlock> directory;
    for (int k = 0; k < 4; ++k) {
        directory.push_back({payload.size(), length, 9, 11});
        payload.insert(payload.end(), raw, raw + length);
    }
    Bytes input{payload.data(), payload.size()};
    const JPEGIndex index{directory.data(), directory.size()};
    const auto shape = plan_jpeg(input, h, index, 1000);
    std::vector<T> values(shape.samples());
    Output output{values.data(), shape.bytes()};
    decode_jpeg(input, h, index, shape.samples(), output, 4);
    for (std::size_t i = 0; i < values.size(); ++i) {
        const auto r = i % 15, c = i / 15 % 19, b = i / (15 * 19);
        expect(values[i] == plane[((r % 9) * 11 + c % 11) * bands + b]);
    }

    fails([&] { plan_jpeg(input, h, index, shape.samples() - 1); });
    fails([&] { plan_jpeg(input, h, index, 0); });
    fails([&] { plan_jpeg(input, h, {nullptr, index.count}, 1000); });
    auto invalid = h;
    invalid.block_columns = 65501;
    fails([&] { plan_jpeg(input, invalid, index, 1000); });
    invalid = h;
    invalid.frames = 2;
    fails([&] { plan_jpeg(input, invalid, index, 1000); });
    fails([&] { plan_jpeg(input, h, {index.data, 3}, 1000); });
    fails([&] { decode_jpeg(input, h, index, 1000, {values.data(), shape.bytes() - 1}); });
    --input.size;
    fails([&] { plan_jpeg(input, h, index, 1000); });
    ++input.size;
    ++directory[2].offset;
    fails([&] { plan_jpeg(input, h, index, 1000); });
    --directory[2].offset;
    directory[3].rows = 6;
    fails([&] { plan_jpeg(input, h, index, 1000); });
    directory[3].rows = 9;
    fails([&] { decode_jpeg(input, h, index, 1000, output, 0); });
    for (std::size_t n = 0; n < length; ++n) {
        const Bytes prefix{input.data, input.size - length + n};
        directory[3].length = n;
        // Zero length is reserved for a completely zeroed omitted entry.
        fails([&] { plan_jpeg(prefix, h, index, shape.samples()); });
    }
    directory[3].length = length;

    // Independently supplied M5 mask with opposite corners omitted.
    std::vector<unsigned char> masked(48, 0);
    std::vector<JPEGBlock> plan(4);
    for (int k : {1, 2}) {
        plan[k] = {masked.size(), length, 9, 11};
        masked.insert(masked.end(), raw, raw + length);
    }
    Bytes data{masked.data(), masked.size()};
    JPEGIndex sparse{plan.data(), plan.size(), 48, mask};
    decode_jpeg(data, h, sparse, 1000, output, 8);
    for (std::size_t i = 0; i < values.size(); ++i) {
        const auto r = i % 15, c = i / 15 % 19, b = i / (15 * 19);
        const auto expected = (r < 9) == (c < 11)
            ? mask : plane[((r % 9) * 11 + (c % 11)) * bands + b];
        expect(values[i] == expected);
    }
    bool pads[4]{false, true, false, false};
    auto flagged = sparse;
    flagged.has_pad = pads;
    flagged.fill = 0;
    // The first sample equals zero. RGB also needs the other two bands.
    if (bands == 1) {
        decode_jpeg(data, h, flagged, 1000, output, 3);
        expect(values[11 * h.rows] == 0);
    } else {
        fails([&] { decode_jpeg(data, h, flagged, 1000, output, 3); });
    }
    if (precision == 16) {
        flagged.fill = 65535;
        fails([&] { decode_jpeg(data, h, flagged, 1000, output, 1); });
    }
    decode_jpeg(data, h, sparse, 1000, output, 2);
    // A crop spanning both stored blocks, missing corners and both edges.
    for (std::size_t i = 0; i < 16; ++i) {
        const auto row = (11 * i + predictor) % h.rows;
        const auto col = (7 * i + precision) % h.columns;
        Region r{row, col, 1 + (i * 131) % (h.rows - row),
                 1 + (i * 43) % (h.columns - col)};
        const auto region = plan_jpeg(data, h, sparse, 1000, r);
        std::vector<T> buffer(region.samples() + 2, T{91});
        Output dst{buffer.data() + 1, region.bytes()};
        decode_jpeg(data, h, sparse, region.samples(), dst, 1 + i % 4, r);
        expect(buffer.front() == T{91} && buffer.back() == T{91});
        for (std::size_t j = 0; j < region.samples(); ++j) {
            const auto y = r.row + j % r.rows;
            const auto x = r.column + j / r.rows % r.columns;
            const auto b = j / (r.rows * r.columns);
            expect(buffer[j + 1] == values[y + h.rows * (x + h.columns * b)]);
        }
    }
    Region area{7, 10, 8, 9};
    auto sub = plan_jpeg(data, h, sparse, 8 * 9 * h.bands, area);
    expect(sub.rows == 8 && sub.columns == 9 && sub.bands == h.bands);
    std::vector<T> chip(sub.samples());
    Output child{chip.data(), sub.bytes()};
    decode_jpeg(data, h, sparse, sub.samples(), child, 4, area);
    for (std::size_t i = 0; i < chip.size(); ++i) {
        const auto y = i % 8, x = i / 8 % 9, b = i / 72;
        expect(chip[i] == values[y + 7 + (x + 10 + 19 * b) * 15]);
    }
    fails([&] { plan_jpeg(data, h, sparse, sub.samples() - 1, area); });
    fails([&] { plan_jpeg(data, h, sparse, 1000, {14, 18, 2, 1}); });
    fails([&] { plan_jpeg(data, h, sparse, 1000, {0, 0, 1, 1, 1}); });
    fails([&] { plan_jpeg(data, h, sparse, 1000, {1, 1, 1, ~std::size_t{0}}); });
    fails([&] { decode_jpeg(data, h, sparse, 1000, output, 4, area); });
    bool omittedPad[] = {true, false, false, false};
    sparse.has_pad = omittedPad;
    fails([&] { plan_jpeg(data, h, sparse, 1000, area); });
    sparse.has_pad = nullptr;
    plan[0].offset = 1;
    fails([&] { plan_jpeg(data, h, sparse, 1000); });
    plan[0].offset = 0;
    ++sparse.fill;
    fails([&] { plan_jpeg(data, h, sparse, 1000); });
    --sparse.fill;
    ++sparse.data_offset;
    fails([&] { plan_jpeg(data, h, sparse, 1000); });
    --sparse.data_offset;
    // Both entropy streams are damaged. The diagnostic must name the
    // first stored block regardless of how the workers are scheduled.
    for (int k : {1, 2}) {
        auto at = plan[k].offset + 2;
        while (at + 4 < plan[k].offset + length && masked[at + 1] != 0xda)
            at += 2 + masked[at + 2] * 256 + masked[at + 3];
        expect(at + 4 < plan[k].offset + length);
        at += 2 + masked[at + 2] * 256 + masked[at + 3];
        expect(at + 2 < plan[k].offset + length);
        masked[at] = 255;
        masked[at + 1] = 217;
    }
    // Skipped blocks still require valid framing but no entropy decode.
    std::vector<T> one(h.bands);
    decode_jpeg(data, h, sparse, h.bands, {one.data(), h.bands * sizeof(T)}, 1,
                {14, 18, 1, 1});
    for (auto value : one) expect(value == mask);
    try {
        decode_jpeg(data, h, sparse, 1000, output, 4);
        throw std::runtime_error("Accepted incorrect entropy data.");
    } catch (const Error& e) {
        expect(e.offset == plan[1].offset);
    }
    payload.back() = 0;
    fails([&] { plan_jpeg(input, h, index, 1000); });
}
} // namespace

int main() {
    try {
        for (int p = 1; p <= 7; ++p) {
            for (int bits = 2; bits <= 8; ++bits) test<std::uint8_t>(bits, 1, p);
            for (int bits = 9; bits <= 16; ++bits) test<std::uint16_t>(bits, 1, p);
            test<std::uint8_t>(8, 3, p);
        }
        std::cout << "Predictive JPEG tests passed.\n";
        return EXIT_SUCCESS;
    } catch (const std::exception& error) {
        std::cerr << error.what() << '\n';
        return EXIT_FAILURE;
    }
}
