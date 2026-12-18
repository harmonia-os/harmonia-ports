import hashlib
import hmac
import struct
import sys

UNINIT = bytes([
    0xae, 0x2c, 0xea, 0x2a, 0xbd, 0xa6, 0xf3, 0xec, 0x97, 0x7f, 0x9b, 0xf6, 0x94, 0x9a, 0xfc, 0x83,
    0x68, 0x27, 0xcb, 0xa0, 0xa0, 0x9f, 0x6b, 0x6f, 0xde, 0x52, 0xcd, 0xe2, 0xcd, 0xff, 0x31, 0x80])
MARKERS = ("BORINGSSL_bcm_text_start", "BORINGSSL_bcm_text_end",
           "BORINGSSL_bcm_rodata_start", "BORINGSSL_bcm_rodata_end")


def sections(data):
    if data[:4] != b"\x7fELF" or data[4] != 2 or data[5] != 1:
        sys.exit("expected a little-endian ELF64 file")
    shoff, = struct.unpack_from("<Q", data, 0x28)
    shentsize, shnum, shstrndx = struct.unpack_from("<HHH", data, 0x3a)
    out = []
    for i in range(shnum):
        name, typ, flags, addr, off, size, link, info, align, entsize = struct.unpack_from(
            "<IIQQQQIIQQ", data, shoff + i * shentsize)
        out.append(dict(name=name, type=typ, addr=addr, offset=off, size=size, link=link,
                        entsize=entsize))
    strtab = out[shstrndx]
    for s in out:
        end = data.index(b"\0", strtab["offset"] + s["name"])
        s["name"] = data[strtab["offset"] + s["name"]:end].decode()
    return out


def symbols(data, secs):
    tab = next((s for s in secs if s["type"] == 2), None) or next(s for s in secs if s["type"] == 11)
    strtab = secs[tab["link"]]
    for i in range(tab["size"] // tab["entsize"]):
        name, info, other, shndx, value, size = struct.unpack_from(
            "<IBBHQQ", data, tab["offset"] + i * tab["entsize"])
        end = data.index(b"\0", strtab["offset"] + name)
        yield data[strtab["offset"] + name:end].decode(), shndx, value


def main():
    src, dst = sys.argv[1], sys.argv[2]
    with open(src, "rb") as f:
        data = bytearray(f.read())
    secs = sections(data)
    idx = {s["name"]: i for i, s in enumerate(secs)}
    text, rodata = secs[idx[".text"]], secs[idx[".rodata"]] if ".rodata" in idx else None
    found = {}
    for name, shndx, value in symbols(data, secs):
        if name not in MARKERS:
            continue
        if shndx == idx[".text"]:
            base = text["addr"]
        elif rodata is not None and shndx == idx[".rodata"]:
            base = rodata["addr"]
        else:
            continue
        if name in found:
            sys.exit("duplicate marker " + name)
        found[name] = value - base
    ts, te = found[MARKERS[0]], found[MARKERS[1]]
    module_text = bytes(data[text["offset"] + ts:text["offset"] + te])
    mac = hmac.new(bytes(64), digestmod=hashlib.sha256)
    if MARKERS[2] in found:
        rs, re_ = found[MARKERS[2]], found[MARKERS[3]]
        module_ro = bytes(data[rodata["offset"] + rs:rodata["offset"] + re_])
        mac.update(struct.pack("<Q", len(module_text)) + module_text)
        mac.update(struct.pack("<Q", len(module_ro)) + module_ro)
    else:
        mac.update(module_text)
    off = data.find(UNINIT)
    if off < 0 or data.find(UNINIT, off + 1) >= 0:
        sys.exit("expected exactly one uninitialised hash value")
    data[off:off + 32] = mac.digest()
    with open(dst, "wb") as f:
        f.write(data)


if __name__ == "__main__":
    main()
