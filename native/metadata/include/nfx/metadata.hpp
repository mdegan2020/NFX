#pragma once
#include <cstdint>
#include <memory>
#include <string>
#include <string_view>
#include <vector>

namespace nfx::metadata {

// JSON in the public schema. Unknown numeric fills are null on this wire,
// with an entry in audit.unknowns. The JS adapter restores NaN.
struct Error {
    std::string code, message, scope, field;
    std::uint64_t offset = 0;
    std::size_t record = 0, segment = 0;
    explicit operator bool() const { return !code.empty(); }
};

struct Result {
    std::string json;
    Error error;
    explicit operator bool() const { return !error; }
};

Result decodeSensrb(const std::vector<std::string_view>& payloads);

struct Range {
    std::uint64_t offset;
    std::size_t length;
};

// An independent range reader per file. Feed exactly the requested byte
// views, which may be recycled after each call. A zero length ends the scan.
class Index {
public:
    explicit Index(std::uint64_t fileLength, std::size_t selectedImage = 0);
    ~Index();
    Index(const Index&) = delete;
    Index& operator=(const Index&) = delete;

    Range request() const;
    void feed(std::string_view bytes);
    Result finish() const;

private:
    struct State;
    std::unique_ptr<State> state;
};

} // namespace nfx::metadata
