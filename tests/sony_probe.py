"""Opt-in private decoder check on a disposable simulator runner.

Photography Blog offers ARWs for download in the Sony A7C II review.
The original stays on that site. Never check it in, display it, or archive
the file, a crop, a thumbnail, its metadata or an exported image.
Alternative public-domain fixtures are indexed at rawsnap.org/cameras/sony-a7c-ii.
"""
from pathlib import Path
from hashlib import sha256
import os
import subprocess
import sys

# Internal ID 9001 is not a raw.pixls.us identifier. The pinned review sample
# has a 14-bit CFA plane, compression 1, and a 7008 x 4672 default crop.
REVIEW_SHA256 = "32059163a294a43b37e4c6a487d922205e48af1631920c544b3e2b3994bfbe40"
SAMPLES = {
    9001: "https://img.photographyblog.com/reviews/sony_a7c_ii/sample_images/sony_a7c_ii_01.arw",
    6868: "https://raw.pixls.us/getfile.php/6868/nice/Sony%20-%20ILCE-7CM2%20-%2014bit%20%283%3A2%29.ARW",
    6865: "https://raw.pixls.us/getfile.php/6865/nice/Sony%20-%20ILCE-7CM2%20-%2014bit%2014bit%20uncompressed%20%283%3A2%29.ARW",
    6867: "https://raw.pixls.us/getfile.php/6867/nice/Sony%20-%20ILCE-7CM2%20-%2014bit%20%284%3A3%29.ARW",
}

def fetch(target):
    if os.environ.get("GITHUB_ACTIONS") != "true" or os.environ.get("EMULSION_SONY_CHECK") != "1":
        print("No external camera test requested.")
        return
    for number, url in SAMPLES.items():
        path = target / f"sony-{number}.ARW"
        tmp = target / f"sony-{number}.part"
        try:
            subprocess.run(["curl", "--proto", "=https", "--silent", "--show-error", "--fail",
                            "--max-filesize", "80000000", "--connect-timeout", "10",
                            "--max-time", "55", "-o", str(tmp), url], check=True)
            if not 17_000_000 <= tmp.stat().st_size <= 80_000_000:
                raise ValueError("invalid size")
            with tmp.open("rb") as stream:
                header = stream.read(1 << 20)
            if header[:4] != b"II*\0" or b"ILCE-7CM2" not in header:
                raise ValueError("not a matching Sony TIFF/ARW")
            digest = sha256(tmp.read_bytes()).hexdigest()
            if number == 9001 and (tmp.stat().st_size != 70_238_208 or digest != REVIEW_SHA256):
                raise ValueError("unrecognized review file")
            print("Public sample", number, tmp.stat().st_size, digest)
            tmp.replace(path)
            # A single known original covers this check. Do not request the
            # alternative hosts if the pinned camera file is available.
            if number == 9001:
                return
        except (OSError, subprocess.CalledProcessError, ValueError) as exc:
            print("Public sample unavailable", number, type(exc).__name__)
            tmp.unlink(missing_ok=True)

if __name__ == "__main__":
    fetch(Path(sys.argv[1]))
