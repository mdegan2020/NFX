#include "nfx/reader.hpp"
#include <openjpeg.h>

#include <algorithm>
#include <array>
#include <cstdlib>
#include <cstring>
#include <iostream>
#include <memory>
#include <vector>

namespace {
using namespace nfx;

void expect(bool ok) {
    if (!ok) throw std::runtime_error("Unexpected JPEG2000 result.");
}

template<class F> void fails(std::size_t member, F run) {
    try { run(); }
    catch (const Error& e) { expect(e.job == member); return; }
    throw std::runtime_error("Expected a controlled JPEG2000 error.");
}

// A small, bounded encoder entirely independent of MATLAB's adapters.
struct Buffer {
    std::vector<std::uint8_t> data;
    std::size_t at = 0;
};

OPJ_SIZE_T write_bytes(void* source, OPJ_SIZE_T length, void* ctx) {
    auto& b = *static_cast<Buffer*>(ctx);
    if (length > b.data.size() - b.at) return static_cast<OPJ_SIZE_T>(-1);
    std::memcpy(b.data.data() + b.at, source, length);
    b.at += length;
    return length;
}
OPJ_BOOL seek(OPJ_OFF_T target, void* ctx) {
    auto& b = *static_cast<Buffer*>(ctx);
    if (target < 0 || static_cast<std::uint64_t>(target) > b.data.size()) return OPJ_FALSE;
    b.at = static_cast<std::size_t>(target);
    return OPJ_TRUE;
}
OPJ_OFF_T skip(OPJ_OFF_T length, void* ctx) {
    auto& b = *static_cast<Buffer*>(ctx);
    if (length < 0 || static_cast<std::uint64_t>(length) > b.data.size() - b.at) return -1;
    b.at += static_cast<std::size_t>(length);
    return length;
}

unsigned sample(std::size_t y, std::size_t x, std::size_t band, std::size_t bits) {
    return static_cast<unsigned>((x * 107 + y * 31 + band * 6551 + x * y) & ((1u << bits) - 1));
}

std::vector<std::uint8_t> encode(unsigned rows, unsigned cols, unsigned bands,
                                 unsigned precision, bool split) {
    opj_image_cmptparm_t c{};
    c.dx = c.dy = 1; c.w = cols; c.h = rows; c.prec = precision;
    std::vector<opj_image_cmptparm_t> components(bands, c);
    std::unique_ptr<opj_image_t, decltype(&opj_image_destroy)> image(
        opj_image_create(bands, components.data(), OPJ_CLRSPC_UNSPECIFIED), &opj_image_destroy);
    expect(image != nullptr);
    image->x1 = cols; image->y1 = rows;
    for (unsigned b = 0; b < bands; ++b)
        for (unsigned y = 0; y < rows; ++y)
            for (unsigned x = 0; x < cols; ++x)
                image->comps[b].data[y * cols + x] = sample(y, x, b, precision);
    Buffer buffer{std::vector<std::uint8_t>(65536 + rows * cols * bands * 4)};
    std::unique_ptr<opj_stream_t, decltype(&opj_stream_destroy)> stream(
        opj_stream_create(8192, OPJ_FALSE), &opj_stream_destroy);
    std::unique_ptr<opj_codec_t, decltype(&opj_destroy_codec)> codec(
        opj_create_compress(OPJ_CODEC_J2K), &opj_destroy_codec);
    expect(stream && codec);
    opj_stream_set_user_data(stream.get(), &buffer, nullptr);
    opj_stream_set_write_function(stream.get(), write_bytes);
    opj_stream_set_seek_function(stream.get(), seek);
    opj_stream_set_skip_function(stream.get(), skip);
    opj_cparameters_t p;
    opj_set_default_encoder_parameters(&p);
    p.tile_size_on = OPJ_TRUE; p.cp_tdx = p.cp_tdy = 1024;
    p.numresolution = 6; p.tcp_numlayers = 20; p.cp_disto_alloc = 1;
    p.prog_order = split ? OPJ_RLCP : OPJ_LRCP;
    if (split) { p.tp_on = 1; p.tp_flag = 'R'; }
    for (int k = 0; k < 20; ++k) p.tcp_rates[k] = static_cast<float>(20 - k);
    const char* options[] = {"PLT=YES", "TLM=YES", nullptr};
    expect(opj_setup_encoder(codec.get(), &p, image.get()));
    expect(opj_encoder_set_extra_options(codec.get(), options));
    expect(opj_start_compress(codec.get(), image.get(), stream.get()));
    expect(opj_encode(codec.get(), stream.get()));
    expect(opj_end_compress(codec.get(), stream.get()));
    stream.reset();
    buffer.data.resize(buffer.at);
    return buffer.data;
}

template<class T> void verify(const Shape& h, const std::vector<T>& data) {
    for (std::size_t i = 0; i < data.size(); ++i)
        expect(data[i] == sample(i % h.rows, i / h.rows % h.columns,
                                 i / (h.rows * h.columns), h.precision));
}

void test_precision() {
    for (unsigned bits = 9; bits < 16; ++bits) {
        auto stream = encode(37, 1031, 2, bits, bits % 2 == 1);
        Bytes bytes{stream.data(), stream.size()};
        const auto count = 37 * 1031 * 2;
        const auto shape = plan_wavelet(bytes, count);
        expect(shape.precision == bits && shape.bytes() == count * 2);
        std::vector<std::uint16_t> output(shape.samples());
        WaveletJob job{bytes, shape, {output.data(), shape.bytes()}};
        decode_wavelets(&job, 1, count, 2);
        verify(shape, output);
        --job.output.bytes;
        fails(1, [&] { decode_wavelets(&job, 1, count, 2); });
    }
}

void test() {
    test_precision();
    auto a = encode(37, 2051, 3, 8, false);
    auto b = encode(1027, 47, 1, 16, true);
    auto c = encode(32, 32, 1, 8, false);
    for (std::size_t n = 0; n < c.size(); ++n)
        fails(0, [&] { plan_wavelet({c.data(), n}, 1024); });
    std::array<WaveletJob, 3> jobs{};
    jobs[0].input = {a.data(), a.size()};
    jobs[1].input = {b.data(), b.size()};
    jobs[2].input = {c.data(), c.size()};
    const std::size_t total = 37 * 2051 * 3 + 1027 * 47 + 32 * 32;
    for (auto& job : jobs) job.shape = plan_wavelet(job.input, total);
    std::vector<std::uint8_t> first(jobs[0].shape.samples()), third(jobs[2].shape.samples());
    std::vector<std::uint16_t> second(jobs[1].shape.samples());
    jobs[0].output = {first.data(), first.size()};
    jobs[1].output = {second.data(), second.size() * 2};
    jobs[2].output = {third.data(), third.size()};
    for (int n : {1, 2, 4, 8}) {
        std::fill(first.begin(), first.end(), 0);
        std::fill(second.begin(), second.end(), 0);
        std::fill(third.begin(), third.end(), 0);
        decode_wavelets(jobs.data(), jobs.size(), total, n);
        verify(jobs[0].shape, first);
        verify(jobs[1].shape, second);
        verify(jobs[2].shape, third);
    }
    fails(0, [&] { decode_wavelets(jobs.data(), jobs.size(), total, 0); });
    // Eight single-band tiles let four workers share a dynamic queue.
    auto d = encode(35, 3091, 1, 16, false);
    Bytes bytes{d.data(), d.size()};
    const auto shape = plan_wavelet(bytes, total);
    std::vector<std::uint16_t> p(shape.samples()), q(shape.samples());
    WaveletJob pair[] = {{bytes, shape, {p.data(), shape.bytes()}},
                         {bytes, shape, {q.data(), shape.bytes()}}};
    decode_wavelets(pair, 2, total, 4);
    verify(shape, p);
    verify(shape, q);
    for (std::size_t level = 0; level <= 5; ++level) {
        const auto scale = std::size_t{1} << level;
        Region all{0, 0, blocks(shape.rows, scale), blocks(shape.columns, scale), level};
        auto full = all.shape(shape);
        std::vector<std::uint16_t> expected(full.samples());
        WaveletJob reference{bytes, shape, {expected.data(), full.bytes()}, all};
        decode_wavelets(&reference, 1, full.samples(), 1);
        for (std::size_t k = 0; k < 12; ++k) {
            const auto y = (k * 23 + 1) % full.rows, x = (k * 641 + 31) % full.columns;
            Region window{y, x, 1 + k * 17 % (full.rows - y),
                          1 + k * 397 % (full.columns - x), level};
            const auto crop = window.shape(shape);
            std::vector<std::uint16_t> dst(crop.samples() + 2, 179);
            WaveletJob tile{bytes, shape, {dst.data() + 1, crop.bytes()}, window};
            decode_wavelets(&tile, 1, crop.samples(), 1 + k % 4);
            expect(dst.front() == 179 && dst.back() == 179);
            for (std::size_t j = 0; j < crop.samples(); ++j) {
                const auto at = y + j % crop.rows + (x + j / crop.rows) * full.rows;
                expect(dst[j + 1] == expected[at]);
            }
        }
        Region region{1, 1024 / scale - 1, full.rows - 1, full.columns - 1024 / scale + 1, level};
        const auto sub = region.shape(shape);
        std::vector<std::uint16_t> chip(sub.samples());
        WaveletJob job{bytes, shape, {chip.data(), sub.bytes()}, region};
        decode_wavelets(&job, 1, sub.samples(), 2);
        for (std::size_t i = 0; i < chip.size(); ++i)
            expect(chip[i] == expected[1 + i % sub.rows + (region.column + i / sub.rows) * full.rows]);
        fails(1, [&] { decode_wavelets(&job, 1, sub.samples() - 1, 2); });
        ++job.region.columns;
        fails(1, [&] { decode_wavelets(&job, 1, full.samples(), 2); });
    }
    fails(0, [&] { plan_wavelet(bytes, total, {0, 0, 1, 1, 6}); });
    fails(0, [&] { plan_wavelet(bytes, total, {0, 1, 1, 0}); });
    auto broken = d;
    broken[45] = 0;
    pair[1].input = {broken.data(), broken.size()};
    fails(2, [&] { decode_wavelets(pair, 2, total, 4); });
    pair[0].input = pair[1].input;
    fails(1, [&] { decode_wavelets(pair, 2, total, 4); });
    fails(0, [&] { plan_wavelet({a.data(), 41}, total); });
    fails(3, [&] { decode_wavelets(jobs.data(), jobs.size(), total - 1, 4); });
    --jobs[1].output.bytes;
    fails(2, [&] { decode_wavelets(jobs.data(), jobs.size(), total, 4); });
    ++jobs[1].output.bytes;
    ++jobs[1].shape.rows;
    fails(2, [&] { decode_wavelets(jobs.data(), jobs.size(), total, 4); });
    --jobs[1].shape.rows;
    for (auto index : {0, 3, 4, 18, 26, 34, 41, 42, 46}) {
        a[index] ^= 1;
        fails(1, [&] { decode_wavelets(jobs.data(), jobs.size(), total, 4); });
        a[index] ^= 1;
    }
    // Damage a marker after SIZ in two jobs. Return the first failure
    // in request order, even if the smaller decoder fails sooner.
    b[45] = 0;
    fails(2, [&] { decode_wavelets(jobs.data(), jobs.size(), total, 4); });
    a[51] = 0;
    fails(1, [&] { decode_wavelets(jobs.data(), jobs.size(), total, 4); });
}
} // namespace

int main() {
    try { test(); }
    catch (const std::exception& e) {
        std::cerr << e.what() << '\n';
        return EXIT_FAILURE;
    }
    return EXIT_SUCCESS;
}
