#include <nfx/metadata.hpp>
#include <cstdlib>
#include <iostream>

using namespace nfx::metadata;

void require(bool success, const char* label) {
    if (!success) {
        std::cerr << label << '\n';
        std::exit(1);
    }
}

std::string decimal(std::uint64_t n, std::size_t width) {
    const auto word = std::to_string(n);
    return std::string(width - word.size(), '0') + word;
}

void indexExample(const std::string& sensor) {
    const std::string blanks(166, ' ');
    const auto tag = "SENSRB" + decimal(sensor.size(), 5) + sensor;
    const auto header = "IMIMAGE     20260917000000" + std::string(97, ' ')
        + "U" + blanks + "0" + std::string(42, ' ')
        + "0000000100000001INTMONO    VIS     08R 0NC1M       N   0"
          "0B00010001000100010800100000000000001.0 00000"
        + decimal(tag.size() + 3, 5) + "000" + tag;
    constexpr std::uint64_t pixels = 6000000000ULL;
    const auto size = 404 + header.size() + pixels;
    auto source = "NITF02.1003BF01ORIGIN    20260917000000" + std::string(80, ' ')
        + "U" + blanks + "00000000000" + std::string(45, ' ')
        + decimal(size, 12) + "000404001" + decimal(header.size(), 6)
        + decimal(pixels, 10) + std::string(25, '0') + header;
    Index idx(size);
    while (idx.request().length) {
        const auto r = idx.request();
        require(r.offset + r.length <= source.size() - sensor.size() + 1,
                "index entered payload");
        // The view supplied to feed is deliberately temporary.
        idx.feed(source.substr(static_cast<std::size_t>(r.offset), r.length));
    }
    const auto index = idx.finish();
    require(index && index.json.find("\"dataLength\":6000000000") != std::string::npos, "64-bit length");
    require(index.json.find("\"offset\":857") != std::string::npos, "absolute payload offset");
}

int main() {
    const std::string sensor =
        "YTEST SENSOR              --------------------------------"
        "TEST PLATFORM            --------------------------------"
        "Airborne  0WGS84GHAESIDEG20260915000000000432002026091500000000043201"
        "00------------------NNN000000000000----------------+40.0000000"
        "-105.000000000000001000000000000000000000000000NNNN000000000000";
    require(sensor.size() == 309, "fixture");
    const auto value = decodeSensrb({sensor});
    require(value && value.json.find("\"latitude_or_x\":40") != std::string::npos, "latitude");
    require(value.json.find("\"path\":\"/reference_row\"") != std::string::npos, "fill");
    require(!decodeSensrb({}), "no records");
    for (std::size_t i = 0; i < sensor.size(); ++i)
        require(!decodeSensrb({std::string_view(sensor).substr(0, i)}), "short record");
    indexExample(sensor);
    Index shortFile(100);
    require(!shortFile.request().length && !shortFile.finish(), "short header");
    Index file(1234);
    require(file.request().length == 363 && !file.finish(), "initial range");
    file.feed("NITF");
    require(file.finish().error.code == "IOError", "short read");
    std::cout << "Standalone metadata tests passed\n";
}
