"""Build a worker package with the release runner's Sparkle signing tool."""
import argparse
import base64
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("product")
    parser.add_argument("version")
    parser.add_argument("archive", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--platform", default="macos-arm64")
    parser.add_argument("--tool", default="apps/macos/.build/artifacts/sparkle/Sparkle/bin/sign_update")
    args = parser.parse_args()
    if not re.fullmatch(r"(0|[1-9][0-9]{0,4})(\.(0|[1-9][0-9]{0,4})){2}", args.version):
        parser.error("expected a three-part worker version")
    major, minor, patch = map(int, args.version.split("."))
    build = major * 10**10 + minor * 10**5 + patch
    if not build or not 0 < args.archive.stat().st_size <= 512 * 1024 * 1024 - 4164:
        parser.error("invalid build or archive size")
    with args.archive.open("rb") as source, tempfile.TemporaryDirectory() as folder:
        hasher = hashlib.sha256()
        for block in iter(lambda: source.read(1024 * 1024), b""):
            hasher.update(block)
        digest = hasher.hexdigest()
        header = json.dumps(dict(product=args.product, platform=args.platform, version=args.version,
                                 build=build, protocolVersion=1, sha256=digest), sort_keys=True).encode()
        if len(header) > 4096:
            parser.error("manifest too large")
        path = Path(folder) / "manifest.json"
        path.write_bytes(header)
        key = os.environ["WORKER_SIGNING_KEY_FILE"]
        signature = base64.b64decode(subprocess.check_output(
            [args.tool, "--ed-key-file", key, "-p", str(path)]).strip(), validate=True)
        if len(signature) != 64:
            parser.error("invalid signature length")
        source.seek(0)
        with args.output.open("xb") as output:
            output.write(len(header).to_bytes(4, "big") + signature + header)
            shutil.copyfileobj(source, output)


if __name__ == "__main__":
    main()
