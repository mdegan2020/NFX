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
    for (std::size_t selected = 0; selected <= 2; ++selected) {
        Index idx(size, selected);
        while (idx.request().length) {
            const auto r = idx.request();
            require(r.offset + r.length <= source.size() - sensor.size() + 1,
                    "index entered payload");
            // The view supplied to feed is deliberately temporary.
            idx.feed(source.substr(static_cast<std::size_t>(r.offset), r.length));
        }
        const auto index = idx.finish();
        if (selected == 2) {
            require(!index && index.error.code == "MissingSelection", "absent image");
            continue;
        }
        require(index && index.json.find("\"dataLength\":6000000000") != std::string::npos, "64-bit length");
        require(index.json.find("\"offset\":857") != std::string::npos, "absolute payload offset");
    }
}

void seriesExample(const std::string& sensor) {
    const auto first = sensor.substr(0, 297)
        + "000210a000100000000000100000000110a0001000000000001000000002"
          "0000112d2.1     -----------0.00000E00000";
    const auto second = "NNNN" + sensor.substr(207, 86)
        + "NNNN000110a000100000000000000000000300000000";
    const auto result = decodeSensrb({first, second});
    require(result && result.json.find("\"numeric\":[1,2,3]") != std::string::npos, "ordered series");
    require(result.json.find("\"time_stamp_time\":[1,1,0]") != std::string::npos, "duplicate times");
    require(result.json.find("\"originalReference\":\"12d2.1\"") != std::string::npos, "raw target");
    require(result.json.find("\"resolvedReference\":\"12d1.2\"") != std::string::npos, "mapped target");
    auto wrong = first;
    wrong.replace(wrong.find("12d2.1"), 6, "12d2.2");
    require(decodeSensrb({wrong, second}).error.code == "InvalidReference", "cross-record target");
    auto mismatch = second;
    mismatch[34] = '1';
    const auto error = decodeSensrb({first, mismatch}).error;
    require(error.code == "InvalidContinuation" && error.offset == 32 && error.record == 2, "context");
    require(decodeSensrb({first, first}).error.code == "AmbiguousSelection", "two leaders");
    for (std::size_t i = 0; i < second.size(); ++i) {
        const auto bad = decodeSensrb({first, std::string_view(second).substr(0, i)});
        require(!bad && bad.error.offset == i && bad.error.record == 2, "short continuation");
    }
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
    seriesExample(sensor);
    indexExample(sensor);
    Index shortFile(100);
    require(!shortFile.request().length && !shortFile.finish(), "short header");
    Index file(1234);
    require(file.request().length == 363 && !file.finish(), "initial range");
    file.feed("NITF");
    require(file.finish().error.code == "IOError", "short read");
    std::cout << "Standalone metadata tests passed\n";
}
