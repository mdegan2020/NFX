// MATLAB calls and array ownership are confined to this gateway.
#include "mex.h"
#include "nfx/reader.hpp"

#include <cmath>
#include <cstdio>
#include <cstring>
#include <exception>
#include <limits>
#include <new>
#include <vector>

namespace {
using nfx::Error;
using nfx::ErrorCode;
constexpr double max_exact = 9007199254740992.0;
static_assert(sizeof(std::size_t) >= 8, "NFX requires a 64-bit MATLAB host.");

void require(bool valid, const char* message) {
    if (!valid) throw Error(ErrorCode::invalid, message);
}

std::size_t integer(double value, double maximum = max_exact) {
    require(value >= 1 && value <= maximum && std::floor(value) == value,
            "Expected a positive, exactly representable integer.");
    return static_cast<std::size_t>(value);
}

const double* numbers(const mxArray* value, std::size_t count) {
    require(mxIsDouble(value) && !mxIsComplex(value) && !mxIsSparse(value) &&
            mxGetNumberOfDimensions(value) == 2 && mxGetM(value) == 1 &&
            mxGetN(value) == count, "Expected a real full double row of the specified length.");
    return mxGetDoubles(value);
}

nfx::Bytes bytes(const mxArray* value) {
    require(mxIsUint8(value) && !mxIsComplex(value) && !mxIsSparse(value) &&
            mxGetNumberOfDimensions(value) == 2 && mxGetM(value) == 1 && mxGetN(value),
            "Expected a nonempty uint8 byte row.");
    return {mxGetUint8s(value), mxGetN(value)};
}

nfx::Region region(const mxArray* value) {
    const auto* p = numbers(value, 5);
    const auto top = integer(p[0]), bottom = integer(p[1]);
    const auto left = integer(p[2]), right = integer(p[3]);
    require(top <= bottom && left <= right, "Reversed image region.");
    return {top - 1, left - 1, bottom - top + 1, right - left + 1,
            p[4] == 0 ? 0 : integer(p[4], 5)};
}

nfx::Layout layout(const mxArray* value) {
    const auto* h = numbers(value, 8);
    return {integer(h[0], 99999999), integer(h[1], 99999999), integer(h[2], 99999),
            integer(h[3], 4294967295.0), integer(h[4], 65535), integer(h[5], 65535),
            integer(h[6], 16), static_cast<char>(integer(h[7], 127))};
}

std::vector<nfx::JPEGBlock> jpeg_index(const mxArray* value) {
    require(mxIsDouble(value) && !mxIsComplex(value) && !mxIsSparse(value) &&
            mxGetNumberOfDimensions(value) == 2 && mxGetM(value) == 4 && mxGetN(value),
            "Expected a nonempty 4-by-N lossless JPEG block index.");
    std::vector<nfx::JPEGBlock> blocks(mxGetN(value));
    const auto* p = mxGetDoubles(value);
    for (auto& block : blocks) {
        if (p[0] == 0 && p[1] == 0 && p[2] == 0 && p[3] == 0)
            block = {};
        else
            block = {p[0] == 0 ? 0 : integer(p[0]), integer(p[1]),
                     integer(p[2], 65535), integer(p[3], 65535)};
        p += 4;
    }
    return blocks;
}

// Do not hold native resources across MATLAB allocations. A failed allocation
// may jump out of the gateway. The caller discards any partially filled array.
mxArray* allocate(const nfx::Shape& shape) {
    mwSize dims[] = {shape.rows, shape.columns, shape.bands, shape.frames};
    const auto type = shape.precision <= 8 ? mxUINT8_CLASS : mxUINT16_CLASS;
    return mxCreateUninitNumericArray(4, dims, type, mxREAL);
}

nfx::Output output(mxArray* value) {
    return {mxGetData(value), nfx::product(mxGetNumberOfElements(value), mxGetElementSize(value))};
}

void wavelet(const mxArray* input, std::size_t limit, std::size_t threads, mxArray*& result,
             nfx::Region area) {
    const bool batch = mxIsCell(input);
    require(!batch || !area.rows, "A region requires a single codestream.");
    const std::size_t count = batch ? mxGetNumberOfElements(input) : 1;
    require(!batch || (mxGetNumberOfDimensions(input) == 2 && mxGetM(input) == 1 &&
            count && count <= 999), "Expected a row of 1 to 999 JPEG2000 codestreams.");
    const auto source = [&](std::size_t k) {
        const auto* item = batch ? mxGetCell(input, k) : input;
        require(item != nullptr, "Empty JPEG2000 batch member.");
        return bytes(item);
    };
    auto remaining = limit;
    for (std::size_t k = 0; k < count; ++k) {
        try {
            if (!remaining)
                throw Error(ErrorCode::limit, "JPEG2000 batch exceeds MaxPixels.");
            const auto h = nfx::plan_wavelet(source(k), remaining, area);
            remaining -= area.resolve(h, true).shape(h).samples();
        } catch (Error& error) {
            error.job = k + 1;
            throw;
        }
    }
    // MATLAB owns every output before any codec or worker is created.
    if (batch) result = mxCreateCellMatrix(1, count);
    for (std::size_t k = 0; k < count; ++k) {
        const auto h = nfx::plan_wavelet(source(k), limit, area);
        auto* item = allocate(area.resolve(h, true).shape(h));
        if (batch) mxSetCell(result, k, item);
        else result = item;
    }
    std::vector<nfx::WaveletJob> jobs(count);
    for (std::size_t k = 0; k < count; ++k) {
        const auto src = source(k);
        jobs[k] = {src, nfx::plan_wavelet(src, limit, area),
                   output(batch ? mxGetCell(result, k) : result), area};
    }
    nfx::decode_wavelets(jobs.data(), count, limit, threads);
}

void dispatch(int count, const mxArray* args[], mxArray*& result) {
    require(count > 0 && mxIsChar(args[0]) && mxGetNumberOfDimensions(args[0]) == 2 &&
            mxGetM(args[0]) == 1 && mxGetN(args[0]) < 32, "Expected an operation name.");
    char op[32] = {};
    for (std::size_t i = 0; i < mxGetN(args[0]); ++i) {
        const auto c = mxGetChars(args[0])[i];
        require(c > 0 && c < 128, "Expected an ASCII operation.");
        op[i] = static_cast<char>(c);
    }
    if (std::strcmp(op, "version") == 0) {
        require(count == 1, "version takes no arguments.");
        result = mxCreateString(nfx::version());
        return;
    }
    if (std::strcmp(op, "info") == 0) {
        require(count == 1, "info takes no arguments.");
        result = mxCreateString("nfx-reader/5");
        return;
    }
    if (std::strcmp(op, "extendedPrecision") == 0) {
        require(count == 1, "extendedPrecision takes no arguments.");
        result = mxCreateLogicalScalar(true);
        return;
    }
    if (std::strcmp(op, "j2k") == 0) {
        require(count == 4 || count == 5, "j2k requires bytes, MaxPixels, Threads and optional region.");
        wavelet(args[1], integer(numbers(args[2], 1)[0]),
                integer(numbers(args[3], 1)[0], 2147483647), result,
                count == 5 ? region(args[4]) : nfx::Region{});
        return;
    }
    if (std::strcmp(op, "nc") == 0) {
        require(count == 4, "nc requires bytes, layout and MaxPixels.");
        const auto src = bytes(args[1]);
        const auto h = layout(args[2]);
        require(h.block_rows <= 8192 && h.block_columns <= 8192, "Invalid NC block size.");
        const auto limit = integer(numbers(args[3], 1)[0]);
        result = allocate(nfx::plan_nc(src, h, limit));
        nfx::decode_nc(src, h, limit, output(result));
        return;
    }
    if (std::strcmp(op, "jpeg") == 0) {
        require(count == 6 || count == 8, "Expected JPEG parameters and optional region and pad flags.");
        const auto src = bytes(args[1]);
        const auto h = layout(args[2]);
        const auto limit = integer(numbers(args[3], 1)[0]);
        const auto* opts = numbers(args[5], 3);
        const auto first = opts[0] == 0 ? 0 : integer(opts[0], 4294967295.0);
        const auto fill = opts[1] == 0 ? 0 : integer(opts[1], 65535);
        const auto threads = integer(opts[2], 2147483647);
        nfx::Region area{};
        const bool* pads = nullptr;
        if (count == 8) {
            area = region(args[6]);
            const auto* flags = args[7];
            require(mxIsLogical(flags) && !mxIsSparse(flags) && !mxIsComplex(flags) &&
                    mxGetNumberOfDimensions(flags) == 2 && mxGetM(flags) == 1 &&
                    (mxGetN(flags) == 0 || (first && mxGetN(flags) == mxGetN(args[4]))),
                    "Expected a logical row of pad flags or an empty logical row.");
            if (mxGetN(flags)) pads = mxGetLogicals(flags);
        }
        nfx::Shape shape{};
        {
            const auto blocks = jpeg_index(args[4]);
            shape = nfx::plan_jpeg(src, h, {blocks.data(), blocks.size(), first, fill, pads},
                                   limit, area);
        }
        result = allocate(shape);
        const auto blocks = jpeg_index(args[4]);
        nfx::decode_jpeg(src, h, {blocks.data(), blocks.size(), first, fill, pads},
                         limit, output(result), threads, area);
        return;
    }
    throw Error(ErrorCode::invalid, "Unknown native reader operation.");
}

const char* status_name(ErrorCode code) {
    switch (code) {
        case ErrorCode::invalid: return "InvalidInput";
        case ErrorCode::unsupported: return "UnsupportedFeature";
        case ErrorCode::limit: return "ResourceLimit";
        default: return "MalformedFile";
    }
}
} // namespace

void mexFunction(int nlhs, mxArray* lhs[], int nrhs, const mxArray* rhs[]) {
    if (nlhs != 1 && nlhs != 4 && nlhs != 5)
        mexErrMsgIdAndTxt("nfx:NativeOutputs", "Request pixels or pixels, code, message, offset[, member].");
    mxArray* result = nullptr;
    const char* code = "OK";
    char message[1024] = {};
    double offset = std::numeric_limits<double>::quiet_NaN();
    double member = 0;
    try {
        dispatch(nrhs, rhs, result);
    } catch (const Error& error) {
        code = status_name(error.code);
        offset = static_cast<double>(error.offset);
        member = static_cast<double>(error.job);
        std::snprintf(message, sizeof(message), "%s", error.what());
    } catch (const std::bad_alloc&) {
        code = "ResourceLimit";
        std::snprintf(message, sizeof(message), "Native reader allocation failed.");
    } catch (const std::exception& error) {
        code = "MalformedFile";
        std::snprintf(message, sizeof(message), "%s", error.what());
    } catch (...) {
        code = "MalformedFile";
        std::snprintf(message, sizeof(message), "Unexpected native decoder failure.");
    }
    if (std::strcmp(code, "OK") != 0) {
        if (result) mxDestroyArray(result);
        if (nlhs == 1) mexErrMsgIdAndTxt("nfx:NativeRead", "%s: %s", code, message);
        result = mxCreateNumericMatrix(0, 0, mxUINT8_CLASS, mxREAL);
    }
    lhs[0] = result;
    if (nlhs >= 4) {
        lhs[1] = mxCreateString(code);
        lhs[2] = mxCreateString(message);
        lhs[3] = mxCreateDoubleScalar(offset);
        if (nlhs == 5) lhs[4] = mxCreateDoubleScalar(member);
    }
}
