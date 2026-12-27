#include "nfx/reader.hpp"
#include "parallel.hpp"

#include <openjpeg.h>

#include <algorithm>
#include <array>
#include <cstdio>
#include <cstring>
#include <limits>
#include <memory>
#include <mutex>
#include <vector>

namespace nfx {
namespace {
constexpr std::size_t tile_width = 1024;
using Codec = std::unique_ptr<opj_codec_t, decltype(&opj_destroy_codec)>;
using Stream = std::unique_ptr<opj_stream_t, decltype(&opj_stream_destroy)>;
using Image = std::unique_ptr<opj_image_t, decltype(&opj_image_destroy)>;

void check(bool ok, const char* message, std::size_t offset = 0) {
    if (!ok) throw Error(ErrorCode::malformed, message, offset);
}

unsigned word(const std::uint8_t* p) {
    return static_cast<unsigned>(p[0]) * 256 + p[1];
}

std::size_t number(const std::uint8_t* p) {
    return (static_cast<std::size_t>(word(p)) << 16) + word(p + 2);
}

struct Input {
    Bytes data;
    std::size_t position = 0;
    std::mutex lock;
    std::array<char, 512> message{};
    explicit Input(Bytes bytes) : data(bytes) {}
    void require(bool success) {
        std::lock_guard<std::mutex> guard(lock);
        if (!success || message[0])
            throw Error(ErrorCode::codec, message[0] ? message.data() :
                        "OpenJPEG could not decode the image.");
    }
};

// Each decoder has its own cursor. Codec threads can share a diagnostic.
// No allocation, exceptions, or MATLAB API calls in the C callbacks.
void problem(const char* text, void* ctx) noexcept {
    auto& in = *static_cast<Input*>(ctx);
    try {
        std::lock_guard<std::mutex> guard(in.lock);
        auto& msg = in.message;
        if (!msg[0])
            std::snprintf(msg.data(), msg.size(), "%s", text && *text ? text : "OpenJPEG error.");
    } catch (...) {}
}

OPJ_SIZE_T read_bytes(void* out, OPJ_SIZE_T length, void* ctx) noexcept {
    auto& in = *static_cast<Input*>(ctx);
    const auto n = std::min<std::size_t>(length, in.data.size - in.position);
    if (!n) return static_cast<OPJ_SIZE_T>(-1);
    std::memcpy(out, in.data.data + in.position, n);
    in.position += n;
    return n;
}

OPJ_BOOL seek(OPJ_OFF_T target, void* ctx) noexcept {
    auto& in = *static_cast<Input*>(ctx);
    if (target < 0 || static_cast<std::uint64_t>(target) > in.data.size) return OPJ_FALSE;
    in.position = static_cast<std::size_t>(target);
    return OPJ_TRUE;
}

OPJ_OFF_T skip(OPJ_OFF_T offset, void* ctx) noexcept {
    auto& in = *static_cast<Input*>(ctx);
    const auto pos = static_cast<OPJ_OFF_T>(in.position);
    if (offset < -pos || offset > std::numeric_limits<OPJ_OFF_T>::max() - pos)
        return -1;
    return seek(pos + offset, ctx) ? offset : -1;
}

template<class T>
void copy_tile(const Shape& h, std::size_t row, std::size_t column, const opj_image_t& image,
               T* target, Region area) {
    const auto height = std::min(tile_width, h.rows - row);
    const auto width = std::min(tile_width, h.columns - column);
    check(image.y0 == row && image.x0 == column && image.y1 == row + height &&
          image.x1 == column + width && image.numcomps == h.bands,
          "JPEG2000 tile coordinates disagree with the grid.");
    const auto scale = std::size_t{1} << area.reduction;
    const Region tile{row / scale, column / scale, blocks(height, scale), blocks(width, scale)};
    const auto chip = area.overlap(tile);
    check(chip.rows > 0, "Unexpected tile outside JPEG2000 region.");
    for (std::size_t b = 0; b < h.bands; ++b) {
        const auto& c = image.comps[b];
        check(c.data && c.w == tile.columns && c.h == tile.rows && c.x0 == column &&
              c.y0 == row && c.prec == h.precision && c.factor == area.reduction &&
              !c.sgnd && c.dx == 1 && c.dy == 1, "Unexpected decoded JPEG2000 tile geometry.");
        // Transpose small rectangles from row-major int32 to MATLAB planes.
        auto* output = target + (b * area.columns + chip.column - area.column) * area.rows +
                       (chip.row - area.row);
        const auto* src = c.data + (chip.row - tile.row) * tile.columns +
                          (chip.column - tile.column);
        for (std::size_t x0 = 0; x0 < chip.columns; x0 += 32) {
            const auto last = std::min(chip.columns, x0 + 32);
            for (std::size_t y = 0; y < chip.rows; ++y) {
                const auto* input = src + y * tile.columns;
                for (std::size_t x = x0; x < last; ++x)
                    output[x * area.rows + y] = static_cast<T>(input[x]);
            }
        }
    }
}

struct Tiles {
    std::size_t first_row, first_column, rows, columns;
    std::size_t count() const { return rows * columns; }
};
Tiles tiles_for(const WaveletJob& job) {
    const auto area = job.region.resolve(job.shape, true);
    const auto span = tile_width >> area.reduction;
    const auto y = area.row / span, x = area.column / span;
    return {y, x, blocks(area.row + area.rows, span) - y,
            blocks(area.column + area.columns, span) - x};
}

std::size_t tile_count(const WaveletJob& job) {
    return tiles_for(job).count();
}

// Worker-local OpenJPEG state. The stream borrows its immutable source for
// the lifetime of this decoder. A worker can visit nonconsecutive tiles.
class TileDecoder {
    Input in;
    Codec codec{opj_create_decompress(OPJ_CODEC_J2K), &opj_destroy_codec};
    Stream stream{opj_stream_create(65536, OPJ_TRUE), &opj_stream_destroy};
    Image image{nullptr, &opj_image_destroy};
    const WaveletJob& job;

public:
    TileDecoder(const WaveletJob& source, std::size_t threads)
        : in(source.input), job(source) {
        if (!codec || !stream) throw std::bad_alloc();
        opj_stream_set_user_data(stream.get(), &in, nullptr);
        opj_stream_set_user_data_length(stream.get(), in.data.size);
        opj_stream_set_read_function(stream.get(), read_bytes);
        opj_stream_set_seek_function(stream.get(), seek);
        opj_stream_set_skip_function(stream.get(), skip);
        opj_set_error_handler(codec.get(), problem, &in);
        opj_set_warning_handler(codec.get(), problem, &in);
        opj_set_info_handler(codec.get(), nullptr, nullptr);
        opj_dparameters_t params;
        opj_set_default_decoder_parameters(&params);
        params.cp_reduce = static_cast<OPJ_UINT32>(job.region.reduction);
        in.require(opj_setup_decoder(codec.get(), &params));
        in.require(opj_decoder_set_strict_mode(codec.get(), OPJ_TRUE));
        if (opj_has_thread_support() &&
            !opj_codec_set_threads(codec.get(), static_cast<int>(threads > 1 ? threads : 0)))
            throw Error(ErrorCode::limit, "Could not allocate OpenJPEG decoder workers.");
        opj_image_t* raw = nullptr;
        const auto ok = opj_read_header(stream.get(), codec.get(), &raw);
        image.reset(raw);
        in.require(ok && image && image->comps);
        const auto& h = job.shape;
        check(!image->x0 && !image->y0 && image->x1 == h.columns &&
              image->y1 == h.rows && image->numcomps == h.bands,
              "JPEG2000 decoder reported unexpected image dimensions.");
    }

    void read(std::size_t k) {
        const auto& h = job.shape;
        const auto across = blocks(h.columns, tile_width);
        const auto tiles = tiles_for(job);
        const auto area = job.region.resolve(h, true);
        k = (tiles.first_row + k / tiles.columns) * across + tiles.first_column + k % tiles.columns;
        in.require(opj_get_decoded_tile(codec.get(), stream.get(), image.get(),
                                        static_cast<OPJ_UINT32>(k)));
        const auto y = k / across * tile_width;
        const auto x = k % across * tile_width;
        if (h.precision == 8)
            copy_tile(h, y, x, *image, static_cast<std::uint8_t*>(job.output.data), area);
        else
            copy_tile(h, y, x, *image, static_cast<std::uint16_t*>(job.output.data), area);
        for (std::size_t b = 0; b < h.bands; ++b) {
            opj_image_data_free(image->comps[b].data);
            image->comps[b].data = nullptr;
        }
    }

    void finish() { in.require(opj_end_decompress(codec.get(), stream.get())); }
};

template<class F>
void for_member(std::size_t k, F run) {
    try { run(); }
    catch (Error& e) { e.job = k + 1; throw; }
    catch (const std::bad_alloc&) {
        Error e(ErrorCode::limit, "Could not allocate JPEG2000 decoder buffers.");
        e.job = k + 1;
        throw e;
    }
}

// Use one synchronous decoder per worker for long runs of single-band
// tiles. A shared queue handles slow tiles and rolls into the next segment
// while earlier tiles finish. Bound per-worker OpenJPEG tile-directory
// replication. Larger directories and multiband jobs use codec threads.
bool distribute_tiles(const WaveletJob* jobs, std::size_t count, std::size_t budget) {
    if (budget == 1) return false;
    std::vector<std::size_t> ends(count);
    std::size_t total = 0;
    for (std::size_t k = 0; k < count; ++k) {
        const auto tiles = tile_count(jobs[k]);
        const auto& h = jobs[k].shape;
        if (h.bands > 1 || blocks(h.rows, tile_width) * blocks(h.columns, tile_width) > 1024)
            return false;
        ends[k] = total = sum(total, tiles);
    }
    if (total / budget < 2) return false;
    struct Worker {
        std::unique_ptr<TileDecoder> decoder;
        std::size_t member = 0;
        void finish() {
            if (!decoder) return;
            for_member(member, [&] { decoder->finish(); });
            decoder.reset();
        }
    };
    std::vector<Worker> workers(budget);
    detail::parallel_for_indexed(total, budget, [&](std::size_t tile, std::size_t lane) {
        auto& worker = workers[lane];
        const auto k = static_cast<std::size_t>(
            std::upper_bound(ends.begin(), ends.end(), tile) - ends.begin());
        if (worker.member != k) worker.finish();
        for_member(k, [&] {
            if (!worker.decoder) {
                worker.decoder = std::make_unique<TileDecoder>(jobs[k], 1);
                worker.member = k;
            }
            worker.decoder->read(tile - (k ? ends[k - 1] : 0));
        });
    });
    for (auto& worker : workers) worker.finish();
    return true;
}
} // namespace

Shape plan_wavelet(Bytes input, std::size_t limit, Region region) {
    // Validate all SIZ bounds and component descriptions before OpenJPEG
    // allocates its per-tile and per-component state.
    if (!limit || !input.data) throw Error(ErrorCode::invalid, "Missing image or sample limit.");
    const auto* p = input.subspan(0, 42).data;
    check(word(p) == 0xff4f && word(p + 2) == 0xff51 && word(input.data + input.size - 2) == 0xffd9,
          "Expected a raw JPEG2000 codestream.");
    const auto bands = word(p + 40);
    check(bands && bands <= 16384 && word(p + 4) == 38 + bands * 3, "Invalid JPEG2000 SIZ length.");
    const auto components = input.subspan(42, 3 * bands);
    Shape h{number(p + 12), number(p + 8), bands, 1, components.data[0] + 1u};
    // A temporary region stream may consist solely of a narrow edge tile.
    const unsigned minimum = region.rows ? 1 : 32;
    check(h.columns >= minimum && h.rows >= minimum && h.columns <= 99999999 && h.rows <= 99999999 &&
          !number(p + 16) && !number(p + 20) && number(p + 24) == tile_width &&
          number(p + 28) == tile_width && !number(p + 32) && !number(p + 36) &&
          product(blocks(h.columns, tile_width), blocks(h.rows, tile_width)) <= 65535,
          "Unsupported JPEG2000 image or tile layout.");
    check(h.precision >= 8 && h.precision <= 16, "Expected unsigned 8- through 16-bit samples.");
    for (unsigned b = 0; b < bands; ++b) {
        const auto* c = components.data + 3 * b;
        check(c[0] == h.precision - 1 && c[1] == 1 && c[2] == 1,
              "JPEG2000 components differ in precision or sampling.");
    }
    const auto output = region.resolve(h, true).shape(h);
    if (output.samples() > limit) throw Error(ErrorCode::limit, "Decoded samples exceed MaxPixels.");
    output.bytes();
    // Even an empty packet needs a header bit. Every tile has 20 layers
    // and six resolutions, with PLT lengths present for all components.
    const auto tiles = product(blocks(h.rows, tile_width), blocks(h.columns, tile_width));
    check(input.size >= product(product(tiles, bands), 120), "Truncated JPEG2000 tile data.");
    return h;
}

void decode_wavelets(const WaveletJob* jobs, std::size_t count, std::size_t limit,
                     std::size_t threads) {
    if (!jobs || !count) throw Error(ErrorCode::invalid, "Missing JPEG2000 jobs.");
    const auto budget = detail::thread_budget(threads);
    for (std::size_t k = 0; k < count; ++k) {
        try {
            const auto& j = jobs[k];
            if (!limit) throw Error(ErrorCode::limit, "JPEG2000 batch exceeds MaxPixels.");
            const auto expected = plan_wavelet(j.input, limit, j.region);
            check(expected.rows == j.shape.rows && expected.columns == j.shape.columns &&
                  expected.bands == j.shape.bands && expected.frames == j.shape.frames &&
                  expected.precision == j.shape.precision, "Wrong JPEG2000 destination shape.");
            const auto shape = j.region.resolve(expected, true).shape(expected);
            shape.validate(j.output);
            limit -= shape.samples();
        } catch (Error& e) {
            e.job = k + 1;
            throw;
        }
    }
    if (distribute_tiles(jobs, count, budget)) return;
    // Give each active decoder a share of a single codec thread budget.
    // Balance waves so a short tail can use all remaining threads.
    const auto slots = std::min(budget, std::max<std::size_t>(2, budget / 3));
    for (std::size_t first = 0; first < count;) {
        const auto remaining = count - first;
        const auto active = blocks(remaining, blocks(remaining, slots));
        detail::parallel_for(active, active, [&](std::size_t i) {
            const auto k = first + i;
            for_member(k, [&] {
                TileDecoder decoder(jobs[k], budget / active + (i < budget % active));
                const auto tiles = tile_count(jobs[k]);
                for (std::size_t t = 0; t < tiles; ++t) decoder.read(t);
                decoder.finish();
            });
        });
        first += active;
    }
}

} // namespace nfx
