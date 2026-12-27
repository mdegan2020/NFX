#include "common.hpp"
#include <cstdlib>

// The JS adapter advances each asynchronous index independently. Output
// scratch space is consumed synchronously before another WASM call.
using namespace nfx::metadata;
namespace {
std::string output;
std::vector<std::string_view> views;

unsigned result(Result value) {
    output = value ? std::move(value.json) : detail::errorJson(value.error);
    return value.error ? 0 : 1;
}
}

#define API(name) extern "C" __attribute__((export_name(#name)))
API(schema) unsigned schema() { return 1; }
API(packageVersion) const char* packageVersion() { return NFX_WEB_VERSION; }
API(reserve) void* reserve(unsigned bytes) { return std::malloc(bytes); }
API(release) void release(void* p) { std::free(p); }
API(outPtr) const char* outPtr() { return output.data(); }
API(outSize) unsigned outSize() { return static_cast<unsigned>(output.size()); }

API(start) Index* start(double length, unsigned image) {
    return new Index(static_cast<std::uint64_t>(length), image);
}
API(offset) double offset(Index* state) { return static_cast<double>(state->request().offset); }
API(length) unsigned length(Index* state) { return state->request().length; }
API(feed) void feed(Index* state, const char* buffer, unsigned size) {
    state->feed({buffer, size});
}
API(finish) unsigned finish(Index* state) { return result(state->finish()); }
API(dispose) void dispose(Index* state) { delete state; }

// Input is one contiguous caller-owned block. Its little-endian length
// directory precedes the payloads and lives only for this call.
API(decode) unsigned decode(const std::uint32_t* sizes, unsigned count) {
    auto payload = reinterpret_cast<const char*>(sizes + count);
    views.clear();
    for (unsigned i = 0; i < count; ++i) {
        views.emplace_back(payload, sizes[i]);
        payload += sizes[i];
    }
    auto value = decodeSensrb(views);
    views.clear();
    return result(std::move(value));
}
