// Standalone replay driver for web/tests/differential.js. Each synthetic
// case is a count followed by length-prefixed bytes. A zero count denotes
// a single file. A positive count denotes an ordered SENSRB attachment.
#include "common.hpp"
#include <fstream>
#include <iostream>
#include <stdexcept>

using namespace nfx::metadata;

namespace {
std::uint32_t integer(std::istream& input) {
    std::uint32_t value = 0;
    for (int shift = 0; shift < 32; shift += 8) {
        const int c = input.get();
        if (c < 0) throw std::runtime_error("Truncated vector header");
        value |= static_cast<std::uint32_t>(c) << shift;
    }
    return value;
}

std::string bytes(std::istream& input) {
    const auto length = integer(input);
    // This driver consumes only small, generated test vectors.
    if (length > 16 * 1024 * 1024) throw std::runtime_error("Invalid test vector length");
    std::string data(length, '\0');
    if (!input.read(data.data(), length)) throw std::runtime_error("Truncated test vector");
    return data;
}

Result inspect(const std::string& input) {
    Index index(input.size());
    while (index.request().length) {
        const auto range = index.request();
        if (range.offset > input.size() || range.length > input.size() - range.offset)
            throw std::runtime_error("Out-of-bounds metadata request");
        index.feed(std::string_view(input).substr(static_cast<std::size_t>(range.offset), range.length));
    }
    return index.finish();
}

Result replay(std::istream& input) {
    const auto count = integer(input);
    if (!count) return inspect(bytes(input));
    if (count > 1024) throw std::runtime_error("Invalid test vector count");
    std::vector<std::string> data;
    for (std::uint32_t i = 0; i < count; ++i) data.push_back(bytes(input));
    std::vector<std::string_view> records(data.begin(), data.end());
    return decodeSensrb(records);
}
} // namespace

int main(int argc, char** argv) try {
    if (argc != 3) throw std::runtime_error("Supply the test vector and result filenames");
    std::ifstream input(argv[1], std::ios::binary);
    std::ofstream output(argv[2], std::ios::binary);
    if (!input || !output) throw std::runtime_error("Cannot open the test files");
    std::size_t count = 0;
    while (input.peek() != std::char_traits<char>::eof()) {
        const auto result = replay(input);
        output << (result ? result.json : detail::errorJson(result.error)) << '\n';
        ++count;
    }
    output.close();
    if (!count || input.bad() || !output) throw std::runtime_error("Incomplete replay");
    std::cout << count << " vectors read and decoded\n";
    return 0;
} catch (const std::exception& error) {
    std::cerr << error.what() << '\n';
    return 1;
}
