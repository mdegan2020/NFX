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
    decode_jpeg(input, h, index, shape.samples(), output);
    for (std::size_t i = 0; i < values.size(); ++i) {
        const auto r = i % 15, c = i / 15 % 19, b = i / (15 * 19);
        expect(values[i] == plane[((r % 9) * 11 + c % 11) * bands + b]);
    }

    fails([&] { plan_jpeg(input, h, index, shape.samples() - 1); });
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
