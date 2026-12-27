#pragma once
#include <nfx/metadata.hpp>
#include <algorithm>
#include <cstddef>
#include <limits>

namespace nfx::metadata::detail {
using View = std::string_view;
using U64 = std::uint64_t;

inline bool digit(char c) { return c >= '0' && c <= '9'; }
inline bool digits(View s) {
    return !s.empty() && std::all_of(s.begin(), s.end(), digit);
}
inline bool printable(View s) {
    return std::all_of(s.begin(), s.end(), [](unsigned char c) { return c >= 32 && c <= 126; });
}
inline View trimRight(View word) {
    while (!word.empty() && word.back() == ' ') word.remove_suffix(1);
    return word;
}
inline bool fill(View s) { return !s.empty() && s.find_first_not_of('-') == View::npos; }

// The first failure wins. Unavailable bytes never form a view outside
// the range the caller provided.
struct Cursor {
    View bytes;
    Error& error;
    const char* scope;
    U64 base = 0;
    std::size_t record = 0, segment = 0, pos = 0;

    U64 at() const { return base + pos; }
    std::size_t left() const { return bytes.size() - pos; }
    const char* invalid() const { return record ? "InvalidPayload" : "MalformedFile"; }
    void fail(const char* code, View message, View field, U64 offset);
    View take(std::size_t size, View field);
    View text(std::size_t size, View field);
    U64 integer(std::size_t size, View field, U64 low = 0,
                U64 high = std::numeric_limits<U64>::max());
    bool flag(View field);
    void expect(View word, View field);
};

// Append only compiler-defined keys and escaped text. All array and
// object boundaries are explicit, including singleton and empty arrays.
class Json {
public:
    std::string data;
    void object() { comma(); data += '{'; }
    void end() { data += '}'; }
    void array() { comma(); data += '['; }
    void close() { data += ']'; }
    void key(View name) { text(name); data += ':'; }
    void text(View value);
    void number(double value);
    void integer(U64 value);
    void null() { comma(); data += "null"; }
    void put(View name, View value) { key(name); text(value); }
    void put(View name, U64 value) { key(name); integer(value); }
    void optional(View name, U64 value) { key(name); if (value) integer(value); else null(); }
    void append(const Json& value) { comma(); data += value.data; }

private:
    void comma() {
        if (data.empty()) return;
        const auto c = data.back();
        if (c != '{' && c != '[' && c != ':') data += ',';
    }
};

std::string errorJson(const Error& error);
bool realNumber(View word, double& value);
bool decimal(View word, char format, double& value);
} // namespace nfx::metadata::detail
