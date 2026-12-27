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
    Index shortFile(100);
    require(!shortFile.request().length && !shortFile.finish(), "short header");
    Index file(1234);
    require(file.request().length == 360 && !file.finish(), "initial range");
    file.feed("NITF");
    require(file.finish().error.code == "IOError", "short read");
    std::cout << "Standalone metadata tests passed\n";
}
