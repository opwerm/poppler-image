#!/usr/bin/env python3
"""Writes the test PDFs. Standard library only; no third-party files.

Usage: make_pdfs.py <out-dir>
"""

import hashlib
import pathlib
import sys
import zlib

PASSWORD = "secret"

_PAD = bytes.fromhex(
    "28bf4e5e4e758a4164004e56fffa01082e2e00b6d0683e802f0ca9fe6453697a"
)


def _rc4(key, data):
    s = list(range(256))
    j = 0
    for i in range(256):
        j = (j + s[i] + key[i % len(key)]) % 256
        s[i], s[j] = s[j], s[i]
    i = j = 0
    out = bytearray()
    for byte in data:
        i = (i + 1) % 256
        j = (j + s[i]) % 256
        s[i], s[j] = s[j], s[i]
        out.append(byte ^ s[(s[i] + s[j]) % 256])
    return bytes(out)


class Pdf:
    def __init__(self):
        # Object 1 is the catalog, object 2 the page tree.
        self.objects = [None, None]
        self.pages = []

    def add(self, body, stream=None):
        self.objects.append((body, stream))
        return len(self.objects)

    def page(self, content, fonts, xobjects="", filters=""):
        body = f"<< {filters} >>" if filters else "<< >>"
        cont = self.add(body, content)
        res = "/Font << " + " ".join(f"/{n} {o} 0 R" for n, o in fonts.items()) + " >>"
        if xobjects:
            res += f" /XObject << {xobjects} >>"
        self.pages.append(
            self.add(
                f"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] "
                f"/Resources << {res} >> /Contents {cont} 0 R >>"
            )
        )

    def helvetica(self):
        return self.add(
            "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica "
            "/Encoding /WinAnsiEncoding >>"
        )

    def write(self, path, password=None):
        kids = " ".join(f"{p} 0 R" for p in self.pages)
        self.objects[0] = ("<< /Type /Catalog /Pages 2 0 R >>", None)
        self.objects[1] = (
            f"<< /Type /Pages /Kids [{kids}] /Count {len(self.pages)} >>",
            None,
        )
        objects = list(self.objects)
        trailer = "/Root 1 0 R"
        key = None
        if password is not None:
            # Standard security handler, revision 2 (40-bit RC4).
            doc_id = hashlib.md5(path.name.encode()).digest()
            user = (password.encode() + _PAD)[:32]
            owner = (b"owner-" + password.encode() + _PAD)[:32]
            o = _rc4(hashlib.md5(owner).digest()[:5], user)
            perms = -4
            key = hashlib.md5(
                user + o + perms.to_bytes(4, "little", signed=True) + doc_id
            ).digest()[:5]
            u = _rc4(key, _PAD)
            objects.append(
                (
                    f"<< /Filter /Standard /V 1 /R 2 /P {perms} "
                    f"/O <{o.hex()}> /U <{u.hex()}> >>",
                    None,
                )
            )
            trailer += (
                f" /Encrypt {len(objects)} 0 R /ID [<{doc_id.hex()}><{doc_id.hex()}>]"
            )
        out = bytearray(b"%PDF-1.7\n%\xe2\xe3\xcf\xd3\n")
        offsets = []
        for number, (body, stream) in enumerate(objects, 1):
            offsets.append(len(out))
            out += f"{number} 0 obj\n".encode()
            if stream is None:
                out += body.encode()
            else:
                data = stream
                if key is not None:
                    k = hashlib.md5(
                        key + number.to_bytes(3, "little") + b"\x00\x00"
                    ).digest()[:10]
                    data = _rc4(k, data)
                head = body.rstrip()[:-2] + f"/Length {len(data)} >>"
                out += head.encode() + b"\nstream\n" + data + b"\nendstream"
            out += b"\nendobj\n"
        xref = len(out)
        out += f"xref\n0 {len(objects) + 1}\n0000000000 65535 f \n".encode()
        for offset in offsets:
            out += f"{offset:010d} 00000 n \n".encode()
        out += (
            f"trailer\n<< /Size {len(objects) + 1} {trailer} >>\n"
            f"startxref\n{xref}\n%%EOF\n"
        ).encode()
        path.write_bytes(bytes(out))


def text(lines, font="F1"):
    out = [f"BT /{font} 12 Tf 72 770 Td".encode()]
    for i, line in enumerate(lines):
        if i:
            out.append(b"0 -20 Td")
        raw = line.encode("cp1252")
        out.append(b"<" + raw.hex().encode() + b"> Tj")
    out.append(b"ET\n")
    return b"\n".join(out)


def simple(path, pages, password=None):
    pdf = Pdf()
    font = pdf.helvetica()
    for lines in pages:
        pdf.page(text(lines), {"F1": font})
    pdf.write(path, password)


def cid(path, string, encoding, ordering, supplement, codes=None):
    """A Type0 font that is not embedded. With codes, it gets a ToUnicode CMap."""
    pdf = Pdf()
    descriptor = pdf.add(
        "<< /Type /FontDescriptor /FontName /Test /Flags 4 "
        "/FontBBox [0 -200 1000 900] /ItalicAngle 0 /Ascent 880 /Descent -120 "
        "/CapHeight 880 /StemV 80 >>"
    )
    child = pdf.add(
        "<< /Type /Font /Subtype /CIDFontType0 /BaseFont /Test "
        f"/CIDSystemInfo << /Registry (Adobe) /Ordering ({ordering}) "
        f"/Supplement {supplement} >> /FontDescriptor {descriptor} 0 R /DW 600 >>"
    )
    to_unicode = ""
    if codes is not None:
        entries = "\n".join(f"<{c:04x}> <{u:04x}>" for c, u in codes)
        cmap = (
            "/CIDInit /ProcSet findresource begin 12 dict begin begincmap\n"
            "1 begincodespacerange <0000> <ffff> endcodespacerange\n"
            f"{len(codes)} beginbfchar\n{entries}\nendbfchar\n"
            "endcmap CMapName currentdict /CMap defineresource pop end end\n"
        ).encode()
        to_unicode = f" /ToUnicode {pdf.add('<< >>', cmap)} 0 R"
    font = pdf.add(
        f"<< /Type /Font /Subtype /Type0 /BaseFont /Test /Encoding /{encoding} "
        f"/DescendantFonts [{child} 0 R]{to_unicode} >>"
    )
    content = b"BT /F1 12 Tf 72 770 Td <" + string.hex().encode() + b"> Tj ET\n"
    pdf.page(content, {"F1": font})
    pdf.write(path)


def unicode_font(path, line):
    """Identity-H: the code in the page is a glyph number, ToUnicode gives the text."""
    chars = sorted(set(line))
    code = {ch: i + 1 for i, ch in enumerate(chars)}
    string = b"".join(code[ch].to_bytes(2, "big") for ch in line)
    cid(path, string, "Identity-H", "Identity", 0, [(code[c], ord(c)) for c in chars])


def jpeg_8x8():
    """A valid grey 8x8 baseline JPEG."""
    huff = bytes([1] + [0] * 15) + b"\x00"
    return (
        b"\xff\xd8"
        + b"\xff\xdb\x00\x43\x00" + bytes([1] * 64)
        + b"\xff\xc0\x00\x0b\x08\x00\x08\x00\x08\x01\x01\x11\x00"
        + b"\xff\xc4\x00\x14\x00" + huff
        + b"\xff\xc4\x00\x14\x10" + huff
        + b"\xff\xda\x00\x08\x01\x01\x00\x00\x3f\x00"
        + b"\x3f"
        + b"\xff\xd9"
    )


def lzw(data):
    """LZW with literal codes only, 9 bits each; enough for a short input."""
    assert len(data) < 200
    codes = [256, *data, 257]
    bits = "".join(f"{c:09b}" for c in codes)
    bits += "0" * (-len(bits) % 8)
    return int(bits, 2).to_bytes(len(bits) // 8, "big")


def brotli_stored(data):
    """A Brotli stream with one uncompressed block (RFC 7932, section 9)."""
    assert 0 < len(data) <= 65536
    # WBITS=16 (1 bit), ISLAST=0, MNIBBLES=4 (2 bits), MLEN-1 (16), ISUNCOMPRESSED=1.
    value = (len(data) - 1) << 4 | 1 << 20
    return value.to_bytes(3, "little") + data + b"\x03"


GREY = bytes(range(0, 256, 4))  # 64 samples, 8x8

# name -> (filter, image data, extra image dictionary entries, bits, colour space)
IMAGES = {
    "flate": ("FlateDecode", zlib.compress(GREY), "", 8, "DeviceGray"),
    "lzw": ("LZWDecode", lzw(GREY), "", 8, "DeviceGray"),
    "runlength": ("RunLengthDecode", bytes([63]) + GREY + b"\x80", "", 8, "DeviceGray"),
    "ccitt": (
        "CCITTFaxDecode",
        # Eight white lines, then the end-of-block code.
        b"\xff\x00\x10\x01",
        "/DecodeParms << /K -1 /Columns 8 /Rows 8 >>",
        1,
        "DeviceGray",
    ),
    "dct": ("DCTDecode", jpeg_8x8(), "", 8, "DeviceGray"),
    # No decoder is built for DCT and JPX, and pdftotext never decodes images:
    # for JPX and JBIG2 the bytes need not be valid.
    "jpx": ("JPXDecode", b"\x00\x00\x00\x0cjP  \r\n\x87\n", "", 8, "DeviceGray"),
    "jbig2": ("JBIG2Decode", b"\x00\x01\x02\x03", "", 1, "DeviceGray"),
}

# PDF does not allow JBIG2 and JPX data in an inline image.
INLINE = ("flate", "lzw", "runlength", "ccitt", "dct")


def image_xobject(path, name):
    filt, data, extra, bits, space = IMAGES[name]
    pdf = Pdf()
    font = pdf.helvetica()
    image = pdf.add(
        "<< /Type /XObject /Subtype /Image /Width 8 /Height 8 "
        f"/BitsPerComponent {bits} /ColorSpace /{space} /Filter /{filt} {extra} >>",
        data,
    )
    content = (
        text([f"before {name}"])
        + b"q 100 0 0 100 72 500 cm /Im1 Do Q\n"
        + b"BT /F1 12 Tf 72 400 Td (after image) Tj ET\n"
    )
    pdf.page(content, {"F1": font}, xobjects=f"/Im1 {image} 0 R")
    pdf.write(path)


def image_inline(path, name):
    filt, data, extra, bits, _ = IMAGES[name]
    extra = extra.replace("/DecodeParms", "/DP")
    pdf = Pdf()
    font = pdf.helvetica()
    content = (
        text([f"before {name}"])
        + b"q 100 0 0 100 72 500 cm\n"
        + f"BI /W 8 /H 8 /BPC {bits} /CS /G /F /{filt} {extra} ID ".encode()
        + data
        + b"\nEI Q\n"
        + b"BT /F1 12 Tf 72 400 Td (after image) Tj ET\n"
    )
    pdf.page(content, {"F1": font})
    pdf.write(path)


def filtered_content(path, name, encode):
    pdf = Pdf()
    font = pdf.helvetica()
    pdf.page(encode(text([f"content {name}"])), {"F1": font}, filters=f"/Filter /{name}")
    pdf.write(path)


PLAIN = ["The quick brown fox jumps over the lazy dog.", "Second line: 0123456789."]
DUTCH = [
    "Één geïnteresseerde coördinator reünie",
    "Zoë en Chloë kopen crème brûlée voor € 5,-",
]
RUSSIAN = "Съешь ещё этих мягких французских булок"
JAPANESE = "日本語のテキスト"


def main(out):
    out = pathlib.Path(out)
    out.mkdir(parents=True, exist_ok=True)
    simple(out / "plain.pdf", [PLAIN])
    simple(out / "two-pages.pdf", [["Page one."], ["Page two."]])
    simple(out / "dutch.pdf", [DUTCH])
    unicode_font(out / "russian.pdf", RUSSIAN)
    simple(out / "password.pdf", [["Behind a password."]], PASSWORD)
    simple(out / "empty-password.pdf", [["Encrypted, empty password."]], "")
    (out / "garbage.pdf").write_bytes(hashlib.sha256(b"x").digest() * 64)
    (out / "empty.pdf").write_bytes(b"")
    whole = (out / "plain.pdf").read_bytes()
    (out / "truncated.pdf").write_bytes(whole[: len(whole) // 2])
    for name in IMAGES:
        image_xobject(out / f"image-{name}.pdf", name)
        if name in INLINE:
            image_inline(out / f"inline-{name}.pdf", name)
    filtered_content(out / "content-flate.pdf", "FlateDecode", zlib.compress)
    filtered_content(out / "content-brotli.pdf", "BrotliDecode", brotli_stored)
    unicode_font(out / "cjk-tounicode.pdf", JAPANESE)
    # No ToUnicode: the text comes from CMaps in poppler-data.
    cid(out / "cjk-sjis.pdf", "日本語".encode("cp932"), "90ms-RKSJ-H", "Japan1", 2)
    cid(out / "cjk-gb.pdf", "中文".encode("utf-16-be"), "UniGB-UCS2-H", "GB1", 4)
    cid(out / "cjk-korea.pdf", "한글".encode("utf-16-be"), "UniKS-UCS2-H", "Korea1", 1)
    for path in out.iterdir():
        path.chmod(0o644)


if __name__ == "__main__":
    main(sys.argv[1])
