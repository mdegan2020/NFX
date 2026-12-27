#include "common.hpp"

namespace nfx::metadata {
using namespace detail;

struct Index::State {
    U64 size;
    std::size_t selected;
    Error error;
    Range next{0, 360};
    U64 read = 0;
    using Step = void (State::*)(Cursor&);
    Step step = &State::header;
    std::string scope = "file";
    std::size_t image = 0;
    U64 hl = 0, subheader = 0, data = 0;
    Json info, entry, records;

    State(U64 bytes, std::size_t selector) : size(bytes), selected(selector) {
        if (size < 388)
            error = {"MalformedFile","Short file header","file","FL",size};
    }

    void ask(U64 at, std::size_t n, Step resume) {
        if (error) return;
        if (at > size || n > size - at) {
            error = {"MalformedFile","Range outside file",scope,"length",size,0,image};
            return;
        }
        next = {at, n};
        step = resume;
    }

    void header(Cursor& c) {
        if (c.take(9,"FHDR") != "NITF02.10")
            c.fail("UnsupportedFeature","Expected NITF 2.1","FHDR",0);
        c.take(6,"CLEVEL");
        info.object();
        info.put("version","NITF02.10");
        info.put("ostaid",trimRight(c.text(10,"OSTAID")));
        info.put("fdt",trimRight(c.text(14,"FDT")));
        info.put("ftitle",trimRight(c.text(80,"FTITLE")));
        c.take(177,"security");
        if (c.take(1,"ENCRYP") != "0")
            c.fail("UnsupportedFeature","Encrypted file","ENCRYP",296);
        c.take(45,"owner");
        if (c.integer(12,"FL") != size)
            c.fail("MalformedFile","File length differs from source","FL",342);
        hl = c.integer(6,"HL",388,size);
        info.put("headerLength",hl);
        info.put("fileLength",size);
        if (hl != 404) c.fail("UnsupportedFeature","Basic single-image directory required","HL",354);
        ask(360,44,&State::directory);
    }

    void segment(Json& j) const {
        j.put("index",1);
        j.put("kind","image");
        j.put("headerOffset",hl);
        j.put("headerLength",subheader);
        j.put("dataOffset",hl + subheader);
        j.put("dataLength",data);
    }

    void directory(Cursor& c) {
        c.expect("001","NUMI");
        subheader = c.integer(6,"LISH",439,999998);
        data = c.integer(10,"LI",1,9999999998ULL);
        for (auto key : {"NUMS","NUMX","NUMT","NUMDES","NUMRES"})
            c.expect("000",key);
        c.expect("00000","UDHDL");
        c.expect("00000","XHDL");
        if (hl + subheader + data != size)
            c.fail("MalformedFile","Segment length mismatch","LISH",363);
        if (selected > 1) c.fail("MissingSelection","No such image","segment",360);
        if (error) return;
        info.key("segments"); info.array();
        info.object(); segment(info); info.end(); info.close();
        scope = "image"; image = 1;
        ask(hl,439,&State::basicImage);
    }

    void basicImage(Cursor& c) {
        entry.object(); segment(entry);
        c.expect("IM","IM");
        entry.put("iid1",trimRight(c.text(10,"IID1")));
        c.take(278,"image identity");
        if (c.take(1,"ENCRYP") != "0")
            c.fail("UnsupportedFeature","Encrypted image","ENCRYP",hl + 290);
        c.take(42,"ISORCE");
        entry.put("nrows",c.integer(8,"NROWS",1));
        entry.put("ncols",c.integer(8,"NCOLS",1));
        entry.put("pvtype",trimRight(c.text(3,"PVTYPE")));
        entry.put("irep",trimRight(c.text(8,"IREP")));
        c.take(8,"ICAT");
        entry.put("abpp",c.integer(2,"ABPP",1,64));
        c.take(1,"PJUST");
        auto simple = [&](View value, View key) {
            const auto start = c.at();
            if (c.text(value.size(), key) != value)
                c.fail("UnsupportedFeature","Expected simple NC image",key,start);
        };
        simple(" ","ICORDS");
        simple("0","NICOM");
        simple("NC","IC");
        simple("1","NBANDS");
        entry.put("ic","NC");
        entry.put("bands",1);
        c.take(12,"band");
        c.expect("0","NLUTS");
        c.take(18,"blocks");
        entry.put("nbpp",c.integer(2,"NBPP",1,64));
        c.take(20,"location");
        c.expect("00000","UDIDL");
        const auto length = c.integer(5,"IXSHDL",15);
        if (length + 439 != subheader)
            c.fail("MalformedFile","Invalid image extension","IXSHDL",hl + 434);
        ask(c.at(),15,&State::record);
    }

    void record(Cursor& c) {
        c.expect("000","IXSOFL");
        c.expect("SENSRB","CETAG");
        const auto length = c.integer(5,"CEL",1,99985);
        if (c.at() + length > hl + subheader)
            c.fail("MalformedFile","Payload exceeds IXSHD","CEL",c.at() - 5);
        if (c.at() + length < hl + subheader)
            c.fail("UnsupportedFeature","Expected one direct SENSRB","CEL",c.at() - 5);
        if (!c.flag("general_data"))
            c.fail("InvalidContinuation","Missing leading record","general_data",c.at() - 1);
        records.array(); records.object();
        records.put("tag","SENSRB");
        records.put("offset",c.at() - 1);
        records.put("length",length);
        records.put("area","IXSHD");
        records.key("des"); records.null();
        records.end(); records.close();
        entry.key("tres"); entry.append(records);
        entry.key("sensrb"); entry.array(); entry.object();
        entry.put("attachment",1);
        entry.key("records"); entry.append(records);
        entry.end(); entry.close(); entry.end();
        info.key("images"); info.array(); info.append(entry); info.close();
        info.key("texts"); info.array(); info.close();
        info.key("tres"); info.array(); info.close();
        info.put("bytesRead",read); info.end();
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
    const std::string scope = s.scope;
    Cursor c{bytes,s.error,scope.c_str(),s.next.offset,0,s.image};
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
