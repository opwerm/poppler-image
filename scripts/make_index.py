#!/usr/bin/env python3
"""Joins single-platform OCI archives into one OCI layout with a multi-arch index.

Usage: make_index.py <layout-dir> <image-amd64.oci.tar> <image-arm64.oci.tar> ...

The result is the same bytes for the same inputs. Prints one line per digest:
"index <digest>", then "<arch> <digest>". The layout's reference name is "multi".
"""

import hashlib
import json
import pathlib
import sys
import tarfile

INDEX = "application/vnd.oci.image.index.v1+json"


def main(layout, archives):
    layout = pathlib.Path(layout)
    blobs = layout / "blobs" / "sha256"
    blobs.mkdir(parents=True, exist_ok=True)

    def blob(digest):
        return json.loads((blobs / digest.removeprefix("sha256:")).read_bytes())

    manifests = []
    for archive in archives:
        with tarfile.open(archive) as tar:
            for member in tar.getmembers():
                name = member.name.removeprefix("./")
                if not (member.isfile() and name.startswith("blobs/sha256/")):
                    continue
                digest = name.rsplit("/", 1)[1]
                data = tar.extractfile(member).read()
                if hashlib.sha256(data).hexdigest() != digest:
                    sys.exit(f"{archive}: blob {digest} is damaged")
                (blobs / digest).write_bytes(data)
            top = json.load(tar.extractfile("index.json"))
        if len(top["manifests"]) != 1:
            sys.exit(f"{archive}: expected one manifest")
        entry = top["manifests"][0]
        config = blob(blob(entry["digest"])["config"]["digest"])
        manifests.append(
            {
                "mediaType": entry["mediaType"],
                "digest": entry["digest"],
                "size": entry["size"],
                "platform": {"architecture": config["architecture"], "os": config["os"]},
            }
        )
    manifests.sort(key=lambda m: m["platform"]["architecture"])

    index = json.dumps(
        {"schemaVersion": 2, "mediaType": INDEX, "manifests": manifests},
        separators=(",", ":"),
    ).encode()
    digest = hashlib.sha256(index).hexdigest()
    (blobs / digest).write_bytes(index)
    (layout / "oci-layout").write_text('{"imageLayoutVersion":"1.0.0"}')
    (layout / "index.json").write_text(
        json.dumps(
            {
                "schemaVersion": 2,
                "manifests": [
                    {
                        "mediaType": INDEX,
                        "digest": f"sha256:{digest}",
                        "size": len(index),
                        "annotations": {"org.opencontainers.image.ref.name": "multi"},
                    }
                ],
            }
        )
    )
    print(f"index sha256:{digest}")
    for m in manifests:
        print(f"{m['platform']['architecture']} {m['digest']}")


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2:])
