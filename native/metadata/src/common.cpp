#include "common.hpp"
#include <charconv>
#include <cmath>
#include <cstdlib>

namespace nfx::metadata::detail {

void Cursor::fail(const char* code, View message, View field, U64 offset) {
    if (!error) error = {code, std::string(message), scope, std::string(field), offset, record, segment};
}

View Cursor::take(std::size_t size, View field) {
    if (error) return {};
    if (size > left()) {
        fail(invalid(), "Truncated field", field, base + bytes.size());
        return {};
    }
    const auto word = bytes.substr(pos, size);
    pos += size;
    return word;
}

View Cursor::text(std::size_t size, View field) {
    const auto start = at();
    const auto word = take(size, field);
    if (!printable(word)) fail(invalid(), "Expected printable ASCII", field, start);
    return word;
}

U64 Cursor::integer(std::size_t size, View field, U64 low, U64 high) {
    const auto start = at();
    const auto word = take(size, field);
    U64 value = 0;
    if (!digits(word) || size > 18) {
        fail(invalid(), "Expected unsigned decimal digits", field, start);
        return 0;
    }
    for (const char c : word) value = 10 * value + (c - '0');
    if (value < low || value > high) {
        fail(invalid(), "Integer outside field range", field, start);
        return 0;
    }
    return value;
}

bool Cursor::flag(View field) {
    const auto start = at();
    const auto word = take(1, field);
    if (word != "Y" && word != "N") fail(invalid(), "Expected Y or N", field, start);
    return word == "Y";
}

void Cursor::expect(View word, View field) {
    const auto start = at();
    if (take(word.size(), field) != word) fail(invalid(), "Unexpected marker", field, start);
}

void Json::text(View value) {
    comma();
    data += '"';
    for (const auto c : value) {
        if (c == '"' || c == '\\') data += '\\';
        data += c;
    }
    data += '"';
}

void Json::integer(U64 value) {
    comma();
    char buffer[24];
    const auto result = std::to_chars(buffer, buffer + sizeof(buffer), value);
    data.append(buffer, result.ptr);
}

void Json::number(double value) {
    if (!std::isfinite(value)) { null(); return; }
    comma();
    char buffer[32];
    const auto result = std::to_chars(buffer, buffer + sizeof(buffer), value,
                                      std::chars_format::general);
    data.append(buffer, result.ptr);
}

std::string errorJson(const Error& e) {
    Json j;
    j.object();
    j.put("code", e.code);
    j.put("message", e.message);
    j.put("scope", e.scope);
    j.put("field", e.field);
    j.put("offset", e.offset);
    j.optional("record", e.record);
    j.optional("segment", e.segment);
    j.end();
    return j.data;
}

// Also used to identify numeric additional-parameter targets. These
// rows are arbitrary fixed-width ASCII, outside the BCS-N grammar.
bool realNumber(View word, double& value) {
    if (word.empty() || word.size() > 999) return false;
    if (word.front() == '+') {
        word.remove_prefix(1);
        if (word.empty() || word.front() == '-' || word.front() == '+') return false;
    }
#if defined(__wasm__)
    // WASI libc has only the C numeric locale. SDK 25 lacks floating from_chars.
    if (word.find_first_not_of("0123456789.eE+-") != View::npos) return false;
    char buffer[1000] = {};
    std::copy(word.begin(), word.end(), buffer);
    char* last = nullptr;
    value = std::strtod(buffer, &last);
    if (last != buffer + word.size()) return false;
    if (value == 0 && word.substr(0, word.find_first_of("Ee")).find_first_of("123456789") != View::npos)
        return false;
#else
    const auto last = word.data() + word.size();
    const auto parsed = std::from_chars(word.data(), last, value);
    if (parsed.ec != std::errc{} || parsed.ptr != last) return false;
#endif
    return std::isfinite(value);
}

// Parse the wire grammar before conversion. Latitude and longitude require
// an explicit sign. Only exponential fields permit leading spaces or E.
bool decimal(View word, char format, double& value) {
    const auto width = word.size();
    if (format == 'E') {
        while (!word.empty() && word.front() == ' ') word.remove_prefix(1);
    }
    if (word.empty() || word.size() > 24) return false;
    const bool sign = word.front() == '-' || word.front() == '+';
    if (!sign && (format == 'L' || format == 'O')) return false;
    const auto body = word.substr(sign ? 1 : 0);
    const auto e = body.find_first_of("Ee");
    const auto mantissa = body.substr(0, e);
    const auto dot = mantissa.find('.');
    if (mantissa.empty() || mantissa == ".") return false;
    for (std::size_t k = 0; k < mantissa.size(); ++k)
        if (k != dot && !digit(mantissa[k])) return false;
    if ((format == 'L' || format == 'O') && dot != View::npos) {
        // The signed DDD.dd... / DD.dd... representation must retain
        // every significant digit when written at the defined precision.
        const std::size_t precision = word.size() - (format == 'L' ? 4 : 5);
        if (mantissa.size() > dot + 1 + precision &&
            mantissa.substr(dot + 1 + precision).find_first_not_of('0') != View::npos)
            return false;
    }
    if (e != View::npos) {
        auto power = body.substr(e + 1);
        if (!power.empty() && (power.front() == '+' || power.front() == '-')) power.remove_prefix(1);
        if (format != 'E' || !digits(power) || power.size() > 2 || dot == View::npos ||
            dot == 0 || mantissa.substr(0, dot - 1).find_first_not_of('0') != View::npos)
            return false;
    }
    if (!realNumber(word, value)) return false;
    if (format != 'E' || value == 0) return true;
    if (e != View::npos && mantissa[dot - 1] == '0') return false;
    // A normalized mantissa must still fit on replay. Reserve one byte
    // for a point, three for Edd and one more for each negative sign.
    const auto magnitude = std::abs(value);
    if (magnitude < 1e-99 || magnitude >= 1e100) return false;
    auto significant = mantissa;
    while (!significant.empty() && (significant.front() == '0' || significant.front() == '.'))
        significant.remove_prefix(1);
    while (!significant.empty() && (significant.back() == '0' || significant.back() == '.'))
        significant.remove_suffix(1);
    const auto used = static_cast<std::size_t>(std::count_if(significant.begin(), significant.end(), digit));
    return used + 4 + (value < 0) + (magnitude < 1) <= width;
}

} // namespace nfx::metadata::detail
