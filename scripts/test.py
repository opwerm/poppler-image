#!/usr/bin/env python3
"""Tests the built image and the release files.

Usage: test.py <image> [<release> [<dist-release-dir>]]
"""

import io
import pathlib
import shutil
import subprocess
import sys
import tarfile
import tempfile

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import make_pdfs  # noqa: E402

ROOT = pathlib.Path(__file__).resolve().parent.parent
PREFIX = "opt/opwerm-pdftotext"
failures = []
notes = []


def check(name, ok, detail=""):
    print(("ok   " if ok else "FAIL ") + name + ("" if ok else f": {detail}"))
    if not ok:
        failures.append(name)


def run(*args, **kw):
    return subprocess.run(args, capture_output=True, timeout=120, **kw)


def docker_run(image, pdfdir, args, extra=()):
    return run(
        "docker", "run", "--rm", "--read-only", "--network", "none",
        "--cap-drop", "ALL", "--security-opt", "no-new-privileges",
        "--user", "65532:65532", "--memory", "256m", "--memory-swap", "256m",
        "--pids-limit", "64", "--cpus", "2",
        "-v", f"{pdfdir}:/pdf:ro", *extra, image, *args,
    )  # fmt: skip


def lines(out):
    return [line for line in out.decode().replace("\f", "\n").split("\n") if line]


def text_tests(image, pdfdir):
    def case(file, want, pages=1, args=(), code=0):
        r = docker_run(image, pdfdir, [*args, f"/pdf/{file}", "-"])
        got = lines(r.stdout)
        ok = r.returncode == code and got == want
        if code == 0:
            ok = ok and r.stdout.count(b"\f") == pages
        check(
            " ".join([file, *args]),
            ok,
            f"exit {r.returncode}, stdout {r.stdout!r}, stderr {r.stderr!r}",
        )
        return r

    case("plain.pdf", make_pdfs.PLAIN)
    case("two-pages.pdf", ["Page one.", "Page two."], pages=2)
    case("dutch.pdf", make_pdfs.DUTCH)
    case("russian.pdf", [make_pdfs.RUSSIAN])
    case("password.pdf", [], code=1)
    case("password.pdf", [], args=("-upw", "wrong"), code=1)
    case("password.pdf", ["Behind a password."], args=("-upw", make_pdfs.PASSWORD))
    case("empty-password.pdf", ["Encrypted, empty password."])
    case("garbage.pdf", [], code=1)
    case("empty.pdf", [], code=1)
    r = docker_run(image, pdfdir, ["/pdf/truncated.pdf", "-"])
    check("truncated.pdf ends without a crash", r.returncode in (0, 1), r.returncode)
    r = docker_run(image, pdfdir, ["/pdf/missing.pdf", "-"])
    check("missing file gives exit 1", r.returncode == 1, r.returncode)
    for name in make_pdfs.IMAGES:
        case(f"image-{name}.pdf", [f"before {name}", "after image"])
    for name in make_pdfs.INLINE:
        case(f"inline-{name}.pdf", [f"before {name}", "after image"])
    case("content-flate.pdf", ["content FlateDecode"])
    case("content-brotli.pdf", ["content BrotliDecode"])
    case("cjk-tounicode.pdf", [make_pdfs.JAPANESE])
    case("cjk-sjis.pdf", ["日本語"])
    case("cjk-gb.pdf", ["中文"])
    case("cjk-korea.pdf", ["한글"])

    # What is lost without poppler-data: the same files with its directory hidden.
    hide = ("--tmpfs", f"/{PREFIX}/share/poppler:ro")
    for file in ("cjk-sjis.pdf", "cjk-gb.pdf", "cjk-korea.pdf"):
        r = docker_run(image, pdfdir, [f"/pdf/{file}", "-"], hide)
        check(f"{file} has no text without poppler-data", lines(r.stdout) == [], r.stdout)
    r = docker_run(image, pdfdir, ["/pdf/cjk-tounicode.pdf", "-"], hide)
    check("ToUnicode needs no poppler-data", lines(r.stdout) == [make_pdfs.JAPANESE], r.stdout)


def compare_with_system(image, pdfdir):
    system = shutil.which("pdftotext")
    if not system:
        print("no system pdftotext: nothing to compare with")
        return
    version = run(system, "-v").stderr.decode().splitlines()[0]
    print(f"\ncompared with {system} ({version}), information only:")
    for path in sorted(pathlib.Path(pdfdir).glob("*.pdf")):
        args = ["-upw", make_pdfs.PASSWORD] if path.name == "password.pdf" else []
        theirs = run(system, *args, str(path), "-")
        ours = docker_run(image, pdfdir, [*args, f"/pdf/{path.name}", "-"])
        same = (theirs.stdout, theirs.returncode) == (ours.stdout, ours.returncode)
        if not same:
            print(
                f"  DIFFERS {path.name}: system exit {theirs.returncode} {theirs.stdout!r}, "
                f"ours exit {ours.returncode} {ours.stdout!r}"
            )
        else:
            print(f"  same    {path.name}")


def elf_facts(data):
    """The few things we want to know about a 64-bit little-endian ELF file."""

    def num(offset, size):
        return int.from_bytes(data[offset : offset + size], "little")

    assert data[:4] == b"\x7fELF" and data[4] == 2 and data[5] == 1
    facts = {"type": num(16, 2), "segments": {}, "needed": 0, "flags": 0, "flags1": 0}
    phoff, phentsize, phnum = num(32, 8), num(54, 2), num(56, 2)
    for i in range(phnum):
        at = phoff + i * phentsize
        kind, flags = num(at, 4), num(at + 4, 4)
        facts["segments"][kind] = flags
        if kind == 2:  # PT_DYNAMIC
            off, size = num(at + 8, 8), num(at + 32, 8)
            for entry in range(off, off + size, 16):
                tag, value = num(entry, 8), num(entry + 8, 8)
                if tag == 0:
                    break
                if tag == 1:
                    facts["needed"] += 1
                if tag == 30:
                    facts["flags"] = value
                if tag == 0x6FFFFFFB:
                    facts["flags1"] = value
    return facts


def binary_tests(name, data, tmp):
    facts = elf_facts(data)
    seg = facts["segments"]
    check(f"{name}: position independent", facts["type"] == 3, facts["type"])
    check(f"{name}: no interpreter", 3 not in seg)
    check(f"{name}: no shared libraries", facts["needed"] == 0, facts["needed"])
    check(f"{name}: RELRO", 0x6474E552 in seg)
    check(f"{name}: bind now", bool(facts["flags"] & 8 or facts["flags1"] & 1))
    check(f"{name}: stack not executable", seg.get(0x6474E551, 1) & 1 == 0)
    check(
        f"{name}: no writable and executable segment",
        not any(flags & 3 == 3 for flags in seg.values()),
    )
    path = pathlib.Path(tmp) / name
    path.write_bytes(data)
    path.chmod(0o755)
    r = run("ldd", str(path))
    said = (r.stdout + r.stderr).decode()
    check(
        f"{name}: ldd says static",
        "statically linked" in said or "not a dynamic executable" in said,
        said,
    )


def image_tests(image, tmp):
    cid = run("docker", "create", image).stdout.decode().strip()
    try:
        export = run("docker", "export", cid).stdout
    finally:
        run("docker", "rm", cid)
    # Docker adds these to every container it creates.
    docker_own = {".dockerenv", "etc/hostname", "etc/hosts", "etc/resolv.conf", "etc/mtab", "dev/console"}
    with tarfile.open(fileobj=io.BytesIO(export)) as tar:
        members = [m for m in tar.getmembers() if not m.isdir() and m.name not in docker_own]
        allowed = ("usr/local/bin/pdftotext", f"{PREFIX}/share/poppler/", f"{PREFIX}/share/licenses/")
        extra = [m.name for m in members if not m.name.startswith(allowed)]
        check("image holds only pdftotext, poppler-data and licences", not extra, extra[:20])
        check("image has only regular files", all(m.isfile() for m in members))
        setid = [m.name for m in tar.getmembers() if m.mode & 0o6000]
        check("no setuid or setgid files", not setid, setid)
        for component in ("poppler", "poppler-data", "zlib", "brotli", "freetype", "musl", "gcc", "fortify-headers"):
            found = any(m.name.startswith(f"{PREFIX}/share/licenses/{component}/") for m in members)
            check(f"licence of {component} in the image", found)
        binary_tests("pdftotext", tar.extractfile("usr/local/bin/pdftotext").read(), tmp)
    config = run("docker", "image", "inspect", "-f", "{{.Config.User}} {{json .Config.Entrypoint}}", image)
    check(
        "image user and entrypoint",
        config.stdout.decode().strip() == '65532:65532 ["/usr/local/bin/pdftotext"]',
        config.stdout,
    )


def version_test(image, pdfdir):
    want = None
    for line in (ROOT / "versions.env").read_text().splitlines():
        if line.startswith("POPPLER_VERSION="):
            want = line.split("=", 1)[1]
    r = docker_run(image, pdfdir, ["-v"])
    said = r.stderr.decode()
    # Docker may print its own warning first (an emulated platform).
    check("version output", f"pdftotext version {want}" in said.split("\n"), said)


def release_tests(release, dist, pdfdir, tmp):
    dist = pathlib.Path(dist)
    archives = list(dist.glob("*.tar.zst"))
    check("one tar.zst, one deb, one rpm, one SBOM", len(archives) == 1
          and len(list(dist.glob("*.deb"))) == 1 and len(list(dist.glob("*.rpm"))) == 1
          and len(list(dist.glob("*.cdx.json"))) == 1, list(dist.iterdir()))  # fmt: skip
    unpacked = pathlib.Path(tmp) / "tar"
    unpacked.mkdir()
    r = run("tar", "--zstd", "-xf", str(archives[0]), "-C", str(unpacked))
    check("tar.zst unpacks", r.returncode == 0, r.stderr)
    top = unpacked / "opwerm-pdftotext"
    r = run(str(top / "bin/pdfinfo"), f"{pdfdir}/two-pages.pdf")
    check("pdfinfo from the archive counts 2 pages", r.returncode == 0 and b"Pages:           2" in r.stdout, r)
    binary_tests("pdfinfo", (top / "bin/pdfinfo").read_bytes(), tmp)
    check("archive has the notice", release in (top / "share/licenses/NOTICE").read_text())
    if shutil.which("dpkg-deb"):
        deb = next(dist.glob("*.deb"))
        r = run("dpkg-deb", "-c", str(deb))
        paths = [line.split()[5] for line in r.stdout.decode().splitlines() if not line.startswith("d")]
        check("deb installs only under /opt/opwerm-pdftotext",
              bool(paths) and all(p.startswith(f"./{PREFIX}/") for p in paths), paths[:10])  # fmt: skip
        r = run("dpkg-deb", "-f", str(deb), "Package")
        check("deb package name", r.stdout.strip() == b"opwerm-pdftotext", r.stdout)


def main():
    image = sys.argv[1]
    with tempfile.TemporaryDirectory() as tmp:
        tmp = pathlib.Path(tmp)
        tmp.chmod(0o755)
        pdfdir = tmp / "pdf"
        make_pdfs.main(pdfdir)
        pdfdir.chmod(0o755)
        image_tests(image, tmp)
        version_test(image, pdfdir)
        text_tests(image, pdfdir)
        compare_with_system(image, pdfdir)
        if len(sys.argv) > 3:
            release_tests(sys.argv[2], sys.argv[3], pdfdir, tmp)
    print(f"\n{len(failures)} failures")
    sys.exit(1 if failures else 0)


if __name__ == "__main__":
    main()
