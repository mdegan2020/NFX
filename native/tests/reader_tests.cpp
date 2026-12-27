#include "nfx/reader.hpp"

#include <cstdint>
#include <cstdlib>
#include <iostream>
#include <limits>
#include <vector>

namespace {
using namespace nfx;
void expect(bool condition) {
    if (!condition) throw std::runtime_error("Native reader test assertion failed.");
}

template<class F>
void fails(ErrorCode code, F run, std::size_t offset = 0) {
    try { run(); }
    catch (const Error& error) {
        expect(error.code == code && error.offset == offset);
        return;
    }
    throw std::runtime_error("Expected a native reader error.");
}

void bounds() {
    constexpr auto max = std::numeric_limits<std::size_t>::max();
    expect(product(max, 0) == 0 && product(max, 1) == max && sum(max, 0) == max);
    expect(blocks(max, 2) == max / 2 + 1);
    fails(ErrorCode::limit, [=] { product(max, 2); });
    fails(ErrorCode::limit, [=] { sum(max, 1); });
    fails(ErrorCode::invalid, [] { blocks(2, 0); });
    const std::uint8_t raw[] = {1, 2, 3};
    const Bytes bytes{raw, 3};
    expect(bytes.subspan(2, 1).data[0] == 3);
    fails(ErrorCode::malformed, [&] { bytes.subspan(2, max); }, 2);
    fails(ErrorCode::malformed, [&] { bytes.subspan(4, 0); }, 4);
    fails(ErrorCode::malformed, [] { Bytes{nullptr, 1}.subspan(0, 1); });
    Layout h{1, 3, 1, 1, 1, 1, 8, 'B'};
    fails(ErrorCode::invalid, [&] { plan_nc(bytes, h, 0); });
    fails(ErrorCode::invalid, [&] { plan_nc({nullptr, 3}, h, 3); });
    fails(ErrorCode::invalid, [] { Shape{0,1,1,1,8}.samples(); });
    fails(ErrorCode::unsupported, [] { Shape{1,1,1,1,17}.bytes(); });
    std::uint8_t dst[4]{};
    fails(ErrorCode::limit, [&] { plan_nc(bytes, h, 2); });
    fails(ErrorCode::invalid, [&] { decode_nc(bytes, h, 3, {dst, 2}); });
    fails(ErrorCode::invalid, [&] { decode_nc(bytes, h, 3, {nullptr, 3}); });
    h.mode = 'T';
    fails(ErrorCode::malformed, [&] { plan_nc(bytes, h, 3); });
    h.mode = 'B'; h.precision = 12;
    fails(ErrorCode::unsupported, [&] { plan_nc(bytes, h, 3); });
    h.precision = 16;
    fails(ErrorCode::malformed, [&] { plan_nc(bytes, h, 3); });
    h.columns = max; h.rows = 2;
    fails(ErrorCode::limit, [&] { plan_nc(bytes, h, max); });
    alignas(std::uint16_t) std::uint8_t storage[3]{};
    fails(ErrorCode::invalid, [&] { Shape{1,1,1,1,16}.validate({storage + 1, 2}); });
}

template<class T>
void layout(std::size_t bands, std::size_t frames, char mode) {
    // Several partial blocks, odd dimensions and crossing a 32-column strip.
    const Layout h{5, 77, bands, frames, 3, 38, 8 * sizeof(T), mode};
    std::vector<T> expected(h.rows * h.columns * bands * frames);
    std::vector<std::uint8_t> raw(2 * 3 * 3 * 38 * bands * frames * sizeof(T));
    for (std::size_t i = 0; i < expected.size(); ++i) {
        const auto r = i % 5, c = i / 5 % 77, p = i / (5 * 77);
        const auto block = r / 3 * 3 + c / 38;
        const auto index = ((block * frames * bands + p) * 114 + r % 3 * 38 + c % 38);
        expected[i] = static_cast<T>(i * 397 + 259);
        raw[(index + 1) * sizeof(T) - 1] = static_cast<std::uint8_t>(expected[i]);
        if constexpr (sizeof(T) == 2)
            raw[index * 2] = static_cast<std::uint8_t>(expected[i] >> 8);
    }
    Bytes data{raw.data(), raw.size()};
    const auto shape = plan_nc(data, h, expected.size());
    std::vector<T> decoded(shape.samples());
    Output out{decoded.data(), decoded.size() * sizeof(T)};
    decode_nc(data, h, shape.samples(), out);
    expect(expected == decoded);
    // No prefix is a complete set of padded blocks. Leave the output and
    // both guard samples untouched on every failed preflight.
    std::vector<T> guarded(shape.samples() + 2, T{73});
    const Output target{guarded.data() + 1, shape.bytes()};
    for (std::size_t n = 0; n < raw.size(); n += 1 + raw.size() / 128) {
        fails(ErrorCode::malformed, [&] {
            decode_nc({raw.data(), n}, h, shape.samples(), target);
        });
    }
    for (auto value : guarded) expect(value == T{73});
    decode_nc(data, h, shape.samples(), target);
    expect(guarded.front() == T{73} && guarded.back() == T{73});
    for (std::size_t i = 0; i < decoded.size(); ++i) expect(guarded[i + 1] == decoded[i]);
    raw.back() = 1;
    fails(ErrorCode::unsupported, [&] { decode_nc(data, h, shape.samples(), out); },
          raw.size() - 114 * sizeof(T));
    --data.size;
    fails(ErrorCode::malformed, [&] { plan_nc(data, h, shape.samples()); });
}
} // namespace

int main() {
    try {
        bounds();
        layout<std::uint8_t>(1, 1, 'B');
        layout<std::uint16_t>(3, 1, 'B');
        layout<std::uint8_t>(1, 3, 'F');
        layout<std::uint16_t>(5, 3, 'T');
        std::cout << "NFX native reader tests passed.\n";
        return EXIT_SUCCESS;
    } catch (const std::exception& error) {
        std::cerr << error.what() << '\n';
        return EXIT_FAILURE;
    }
}
