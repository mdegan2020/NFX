#include "common.hpp"
#include <array>
#include <utility>

namespace nfx::metadata {
using namespace detail;
namespace {
// JBP 5.11.1. Directory counts precede each run of length pairs.
// NUMX between the graphic and text tables is reserved.
struct Table {
    const char* kind;
    const char* count;
    const char* header;
    const char* body;
    unsigned hw, dw, minimum;
    U64 maxBody;
};
constexpr Table tables[] = {
    {"image",   "NUMI",   "LISH",  "LI",  6,10,439,9999999998ULL},
    {"graphic", "NUMS",   "LSSH",  "LS",  4, 6,258,999998},
    {"text",    "NUMT",   "LTSH",  "LT",  4, 5,282,99998},
    {"des",     "NUMDES", "LDSH",  "LD",  4, 9,200,999999998},
    {"res",     "NUMRES", "LRESH", "LRE", 4, 7,200,9999998},
};

struct Segment {
    const char* kind;
    std::size_t index;
    U64 header, data, end, directoryOffset = 0;

    void write(Json& j) const {
        j.put("index", index);
        j.put("kind", kind);
        j.put("headerOffset", header);
        j.put("headerLength", data - header);
        j.put("dataOffset", data);
        j.put("dataLength", end - data);
    }
};

struct Area {
    View name;
    U64 offset = 0, end = 0, des = 0;
};

struct Record {
    std::string tag;
    View area;
    U64 des, offset, length, occurrence = 0;

    void write(Json& j) const {
        j.object();
        j.put("tag", tag);
        j.put("area", area);
        j.optional("des", des);
        j.put("offset", offset);
        j.put("length", length);
        j.end();
    }
};

struct Owner {
    Segment segment;
    Json properties;
    // Physical order in an NFX store is extended, user, overflow.
    std::array<Area, 4> areas{};
    std::vector<Record> records;
    bool image() const { return View(segment.kind) == "image"; }
    void write(Json& out) const {
        out.key("tres"); out.array();
        for (const auto& r : records) r.write(out);
        out.close();
        if (!image()) return;
        out.key("sensrb"); out.array();
        for (std::size_t k = 0; k < records.size();) {
            const auto id = records[k].occurrence;
            if (!id) { ++k; continue; }
            out.object();
            out.put("attachment",id);
            out.key("records"); out.array();
            do records[k++].write(out); while (k < records.size() && records[k].occurrence == id);
            out.close(); out.end();
        }
        out.close();
    }
};

struct Pointer {
    std::size_t owner = 0;
    View area;
};
bool validCode(View s) {
    return !s.empty() && std::all_of(s.begin(), s.end(), [](char c) {
        return digit(c) || (c >= 'A' && c <= 'Z');
    });
}
} // namespace

// A request never spans an uninterpreted payload. Each callback consumes
// one requested range and either schedules another read or finishes.
struct Index::State {
    U64 size, hl = 0, at = 0, read = 0;
    std::size_t selected, table = 0, count = 0, owner = 0, area = 0, des = 0;
    std::size_t bands = 0, lutCount = 0, occurrence = 0;
    Error error;
    Range next{0, 363};
    using Step = void (State::*)(Cursor&);
    Step step = &State::header;
    const char* scope = "file";
    std::size_t image = 0;
    Json info;
    std::vector<Owner> owners;
    std::vector<Segment> descriptors;
    std::vector<Pointer> pointers;

    State(U64 bytes, std::size_t selector) : size(bytes), selected(selector) {
        if (size < 388) error = {"MalformedFile","Short file header","file","FL",size};
    }

    void fail(const char* code, View message, View field, U64 offset) {
        if (!error) error = {code,std::string(message),scope,std::string(field),offset,0,image};
    }

    void ask(U64 start, std::size_t n, U64 end, Step resume, View field) {
        if (error) return;
        if (start > end || n > end - start || end > size) {
            fail("MalformedFile","Field exceeds enclosing area",field,std::min(end,size));
            return;
        }
        next = {start,n};
        step = resume;
    }

    void headerRange(U64 start, std::size_t length, Step resume, View field) {
        ask(start,length,owners[owner].segment.data,resume,field);
    }

    void encryption(Cursor& c) {
        const auto start = c.at();
        if (c.take(1,"ENCRYP") != "0")
            c.fail("UnsupportedFeature","Encrypted metadata","ENCRYP",start);
    }

    void header(Cursor& c) {
        if (c.take(9,"FHDR") != "NITF02.10")
            c.fail("UnsupportedFeature","Expected NITF 2.1","FHDR",0);
        c.integer(2,"CLEVEL");
        c.expect("BF01","STYPE");
        info.object();
        info.put("version","NITF02.10");
        info.put("ostaid",trimRight(c.text(10,"OSTAID")));
        info.put("fdt",trimRight(c.text(14,"FDT")));
        // FTITLE uses ECS-A. Map its upper repertoire to UTF-8 before
        // writing JSON. Most other displayed header fields use BCS-A.
        std::string title;
        for (const unsigned char ch : trimRight(c.take(80,"FTITLE"))) {
            if (ch < 32 || (ch > 126 && ch < 160)) {
                c.fail("MalformedFile","Invalid title character","FTITLE",39);
                return;
            }
            if (ch < 128) title += static_cast<char>(ch);
            else {
                title += static_cast<char>(0xc0 | (ch >> 6));
                title += static_cast<char>(0x80 | (ch & 63));
            }
        }
        info.put("ftitle",title);
        c.take(177,"security");
        encryption(c);
        c.take(45,"owner");
        if (c.integer(12,"FL",388,999999999998ULL) != size)
            c.fail("MalformedFile","File length differs from source","FL",342);
        hl = c.integer(6,"HL",388,size);
        if (error) return;
        info.put("headerLength",hl);
        info.put("fileLength",size);
        info.key("segments"); info.array();
        owners.push_back({{"file",0,0,hl,hl},{},{},{}});
        at = hl;
        nextTable(c);
    }

    void nextTable(Cursor& c) {
        const auto& spec = tables[table];
        count = static_cast<std::size_t>(c.integer(3,spec.count));
        if (table == 0 && selected > count) {
            fail("MissingSelection","No such image","segment",360);
            error.segment = selected;
            return;
        }
        const unsigned tail = table == 1 ? 6 : (table == 4 ? 5 : 3);
        const auto n = count * (spec.hw + spec.dw) + tail;
        if (c.at() > hl || n > hl - c.at()) {
            fail("MalformedFile","Segment table exceeds HL",spec.count,c.at() - 3);
            return;
        }
        ask(c.at(),n,hl,&State::directory,spec.count);
    }

    void directory(Cursor& c) {
        const auto& spec = tables[table];
        for (std::size_t k = 1; k <= count; ++k) {
            const auto h = c.integer(spec.hw,spec.header,spec.minimum,spec.hw == 6 ? 999998 : 9998);
            const auto d = c.integer(spec.dw,spec.body,1,spec.maxBody);
            if (error) return;
            if (h + d > size - at) {
                const bool shortHeader = h > size - at;
                fail("MalformedFile","Segment exceeds file",shortHeader ? spec.header : spec.body,
                     c.at() - spec.dw - (shortHeader ? spec.hw : 0));
                return;
            }
            const Segment s{spec.kind,k,at,at + h,at + h + d,c.at() - spec.hw - spec.dw};
            info.object(); s.write(info); info.end();
            if (table < 3) owners.push_back({s,{},{},{}});
            if (table == 3) descriptors.push_back(s);
            at = s.end;
        }
        if (table == 1) c.expect("000","NUMX");
        if (++table < std::size(tables)) {
            nextTable(c);
            return;
        }
        if (at != size) fail("MalformedFile","Unaccounted segment bytes","FL",342);
        if (error) return;
        info.close();
        pointers.resize(descriptors.size());
        startArea(c,1,"UDHD");
    }

    void nextOwner() {
        if (error) return;
        if (++owner == owners.size()) {
            scope = "des";
            image = 0;
            nextDescriptor();
            return;
        }
        const auto& s = owners[owner].segment;
        scope = s.kind;
        image = owners[owner].image() ? s.index : 0;
        if (image) headerRange(s.header,372,&State::imageHeader,"IM");
        else if (View(scope) == "graphic") headerRange(s.header,258,&State::graphicHeader,"SY");
        else headerRange(s.header,282,&State::textHeader,"TE");
    }

    void graphicHeader(Cursor& c) {
        c.expect("SY","SY");
        c.take(197,"graphic identity");
        encryption(c);
        c.take(53,"graphic display");
        startArea(c,0,"SXSHD");
    }

    void textHeader(Cursor& c) {
        c.expect("TE","TE");
        c.take(271,"text identity");
        encryption(c);
        c.take(3,"TXTFMT");
        startArea(c,0,"TXSHD");
    }

    void imageHeader(Cursor& c) {
        auto& entry = owners[owner].properties;
        entry.object();
        owners[owner].segment.write(entry);
        c.expect("IM","IM");
        entry.put("iid1",trimRight(c.text(10,"IID1")));
        c.take(278,"image identity");
        encryption(c);
        c.take(42,"ISORCE");
        entry.put("nrows",c.integer(8,"NROWS",1));
        entry.put("ncols",c.integer(8,"NCOLS",1));
        const auto pv = trimRight(c.text(3,"PVTYPE"));
        if (pv != "INT" && pv != "B" && pv != "SI" && pv != "R" && pv != "C")
            c.fail("UnsupportedFeature","Unknown pixel type","PVTYPE",c.base + 349);
        entry.put("pvtype",pv);
        entry.put("irep",trimRight(c.text(8,"IREP")));
        c.take(8,"ICAT");
        entry.put("abpp",c.integer(2,"ABPP",1,64));
        const auto just = c.text(1,"PJUST");
        if (just != "L" && just != "R")
            c.fail("MalformedFile","Invalid pixel justification","PJUST",c.base + 370);
        const auto coord = c.text(1,"ICORDS");
        if (View(" UNSPGD").find(coord) == View::npos)
            c.fail("UnsupportedFeature","Unknown geographic layout","ICORDS",c.base + 371);
        headerRange(c.at() + (coord == " " ? 0 : 60),1,&State::comments,"NICOM");
    }

    void comments(Cursor& c) {
        const auto n = c.integer(1,"NICOM");
        headerRange(c.at() + n * 80,2,&State::compression,"IC");
    }

    void compression(Cursor& c) {
        const auto ic = c.text(2,"IC");
        const bool raw = ic == "NC" || ic == "NM";
        if (!validCode(ic) || (!raw && ic.front() != 'C' && ic.front() != 'M' && ic != "I1"))
            c.fail("UnsupportedFeature","Unknown compression layout","IC",c.base);
        owners[owner].properties.put("ic",ic);
        headerRange(c.at() + (raw ? 0 : 4),1,&State::bandCount,"NBANDS");
    }

    void bandCount(Cursor& c) {
        const bool extended = c.bytes.size() == 5;
        bands = static_cast<std::size_t>(c.integer(extended ? 5 : 1,extended ? "XBANDS" : "NBANDS",
                                                   extended ? 10 : 0));
        if (error) return;
        if (bands == 0) {
            headerRange(c.at(),5,&State::bandCount,"XBANDS");
            return;
        }
        const auto remaining = owners[owner].segment.data - c.at();
        if (remaining < 50 + 13 * bands) {
            c.fail("MalformedFile","Bands exceed subheader",extended ? "XBANDS" : "NBANDS",c.base);
            return;
        }
        owners[owner].properties.put("bands",bands);
        headerRange(c.at(),13,&State::band,"band");
    }

    void band(Cursor& c) {
        c.take(12,"band");
        lutCount = static_cast<std::size_t>(c.integer(1,"NLUTS",0,3));
        if (lutCount) headerRange(c.at(),5,&State::lut,"NELUT");
        else nextBand(c.at());
    }

    void lut(Cursor& c) {
        const auto entries = c.integer(5,"NELUT",1,65536);
        nextBand(c.at() + entries * lutCount);
    }

    void nextBand(U64 start) {
        if (--bands) headerRange(start,13,&State::band,"band");
        else headerRange(start,45,&State::layout,"ISYNC");
    }

    void layout(Cursor& c) {
        c.expect("0","ISYNC");
        if (View("BPRSTDEFXZ").find(c.text(1,"IMODE")) == View::npos)
            c.fail("UnsupportedFeature","Unknown image layout","IMODE",c.base + 1);
        c.integer(4,"NBPR",1);
        c.integer(4,"NBPC",1);
        c.integer(4,"NPPBH",0,8192);
        c.integer(4,"NPPBV",0,8192);
        owners[owner].properties.put("nbpp",c.integer(2,"NBPP",1,64));
        c.integer(3,"IDLVL",1);
        c.integer(3,"IALVL",0,998);
        c.take(14,"ILOC");
        startArea(c,1,"UDID");
    }

    View areaLengthField(unsigned slot) const {
        if (!owner) return slot ? "UDHDL" : "XHDL";
        if (image) return slot ? "UDIDL" : "IXSHDL";
        return View(scope) == "graphic" ? "SXSHDL" : "TXSHDL";
    }

    void startArea(Cursor& c, unsigned slot, View name) {
        auto& a = owners[owner].areas[slot];
        const auto field = areaLengthField(slot);
        const auto start = c.at();
        const auto n = c.integer(5,field);
        if (error) return;
        const auto end = owners[owner].segment.data;
        if ((n && n < 3) || c.at() + n > end || (!slot && c.at() + n != end) ||
            (slot && c.at() + n + 5 > end)) {
            c.fail("MalformedFile","Invalid metadata area length",field,start);
            return;
        }
        a = {name,c.at() + (n ? 3 : 0),c.at() + n,0};
        area = slot;
        if (n) headerRange(c.at(),3,&State::pointer,"overflow");
        else nextArea();
    }

    void pointer(Cursor& c) {
        auto& o = owners[owner];
        auto& a = o.areas[area];
        const auto p = c.integer(3,"overflow",0,pointers.size());
        if (error) return;
        if (p) {
            auto& dest = pointers[static_cast<std::size_t>(p) - 1];
            if (!dest.area.empty()) {
                c.fail("MalformedFile","Overflow DES already referenced","overflow",c.base);
                return;
            }
            dest = {owner,a.name};
            const auto& s = descriptors[static_cast<std::size_t>(p) - 1];
            o.areas[2 + area] = {a.name,s.data,s.end,p};
        }
        nextArea();
    }

    void nextArea() {
        if (!area) nextOwner();
        else headerRange(owners[owner].areas[1].end,5,&State::extendedLength,areaLengthField(0));
    }

    void extendedLength(Cursor& c) { startArea(c,0,owner ? "IXSHD" : "XHD"); }

    void nextDescriptor() {
        if (error) return;
        if (des == descriptors.size()) {
            owner = area = 0;
            beginRecords();
            return;
        }
        const auto& s = descriptors[des];
        ask(s.header,200,s.data,&State::descriptor,"DE");
    }

    void descriptor(Cursor& c) {
        const auto& s = descriptors[des];
        const auto& ptr = pointers[des];
        c.expect("DE","DE");
        const auto name = trimRight(c.text(25,"DESID"));
        const bool overflow = name == "TRE_OVERFLOW";
        if (overflow != !ptr.area.empty()) {
            c.fail("MalformedFile",overflow ? "Unreferenced overflow" : "Expected overflow DES",
                   "DESID",s.header + 2);
            return;
        }
        if (overflow) c.expect("01","DESVER");
        else c.take(2,"DESVER");
        c.take(167,"security");
        if (error) return;
        if (overflow) {
            if (s.data - s.header != 209) {
                c.fail("MalformedFile","Invalid overflow header length","LDSH",s.directoryOffset);
                return;
            }
            ask(c.at(),13,s.data,&State::overflowHeader,"DESOFLW");
        } else {
            const auto n = c.integer(4,"DESSHL");
            if (s.data != c.at() + n)
                c.fail("MalformedFile","Invalid DES subheader length","DESSHL",c.base + 196);
            ++des;
            nextDescriptor();
        }
    }

    void overflowHeader(Cursor& c) {
        const auto& ptr = pointers[des];
        const auto& s = owners[ptr.owner].segment;
        if (trimRight(c.text(6,"DESOFLW")) != ptr.area)
            c.fail("MalformedFile","Overflow area mismatch","DESOFLW",c.base);
        if (c.integer(3,"DESITEM") != s.index)
            c.fail("MalformedFile","Overflow owner mismatch","DESITEM",c.base + 6);
        c.expect("0000","DESSHL");
        ++des;
        nextDescriptor();
    }

    // Traverse areas after confirming ownership. Only the sensor
    // discriminator is needed for grouping, never the rest of its body.
    void beginRecords() {
        if (error) return;
        while (owner < owners.size()) {
            auto& o = owners[owner];
            scope = o.segment.kind;
            image = o.image() ? o.segment.index : 0;
            if (area == 0) occurrence = 0;
            if (!selected || image == selected) {
                while (area < o.areas.size()) {
                    const auto& a = o.areas[area];
                    if (a.offset < a.end) {
                        ask(a.offset,11,a.end,&State::envelope,"TRE");
                        return;
                    }
                    ++area;
                }
            }
            area = 0;
            ++owner;
        }
        complete();
    }

    void envelope(Cursor& c) {
        auto& o = owners[owner];
        const auto& a = o.areas[area];
        const auto tag = c.text(6,"CETAG");
        if (trimRight(tag).empty()) c.fail("MalformedFile","Missing TRE tag","CETAG",c.base);
        const auto length = c.integer(5,"CEL",1,tag == "SENSRB" ? 99985 : 99999);
        if (error) return;
        if (length > a.end - c.at()) {
            c.fail("MalformedFile","Payload exceeds metadata area","CEL",c.base + 6);
            return;
        }
        o.records.push_back({std::string(tag),a.name,a.des,c.at(),length});
        if (tag == "SENSRB" && image)
            ask(c.at(),1,a.end,&State::discriminator,"general_data");
        else nextRecord();
    }

    void discriminator(Cursor& c) {
        auto& records = owners[owner].records;
        const auto word = c.take(1,"general_data");
        if (word == "Y") ++occurrence;
        else if (word != "N") {
            c.fail("InvalidPayload","Expected SENSRB discriminator","general_data",c.base);
            return;
        } else if (records.size() < 2 || !records[records.size() - 2].occurrence) {
            c.fail("InvalidContinuation","Missing leading record","general_data",c.base);
            return;
        }
        records.back().occurrence = occurrence;
        nextRecord();
    }

    void nextRecord() {
        const auto& o = owners[owner];
        const auto& r = o.records.back();
        const auto end = o.areas[area].end;
        if (r.offset + r.length < end)
            ask(r.offset + r.length,11,end,&State::envelope,"TRE");
        else {
            ++area;
            beginRecords();
        }
    }

    void complete() {
        if (!selected) owners[0].write(info);
        else { info.key("tres"); info.array(); info.close(); }
        for (const auto kind : {"image","graphic","text"}) {
            info.key(std::string(kind) + "s"); info.array();
            for (auto& o : owners) {
                if (View(o.segment.kind) != kind) continue;
                if (selected && (!o.image() || o.segment.index != selected)) continue;
                auto& j = o.properties;
                if (!o.image()) { j.object(); j.put("index",o.segment.index); }
                o.write(j);
                j.end();
                info.append(j);
            }
            info.close();
        }
        info.put("bytesRead",read);
        info.end();
    }
};

Index::Index(U64 bytes, std::size_t selectedImage)
    : state(std::make_unique<State>(bytes, selectedImage)) {}
Index::~Index() = default;
Range Index::request() const {
    return state->error ? Range{} : state->next;
}
void Index::feed(View bytes) {
    auto& s = *state;
    if (s.error) return;
    if (!s.next.length || bytes.size() != s.next.length) {
        s.error = {"IOError","Incorrect range size",s.scope,"range",
                   s.next.offset + std::min(s.next.length, bytes.size()),0,s.image};
        return;
    }
    Cursor c{bytes,s.error,s.scope,s.next.offset,0,s.image};
    s.read += bytes.size();
    s.next = {};
    (s.*s.step)(c);
}
Result Index::finish() const {
    if (state->error) return {{},state->error};
    if (state->next.length)
        return {{},{"IOError","Incomplete scan",state->scope,"range",state->next.offset,0,state->image}};
    return {state->info.data,{}};
}
} // namespace nfx::metadata
