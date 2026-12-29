"""Fetch only public-domain ILCE-7CM2 test files on an isolated simulator runner.

See https://rawsnap.org/cameras/sony-a7c-ii for the five public-domain
raw.pixls.us originals and sample descriptions. Only numeric reports leave
the simulator. No photos, thumbnails, EXIF, or derivatives are archived.
"""
from pathlib import Path
from hashlib import sha256
import os
import subprocess
import sys

SAMPLES = {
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
            print("Public sample", number, tmp.stat().st_size, sha256(tmp.read_bytes()).hexdigest())
            tmp.replace(path)
        except (OSError, subprocess.CalledProcessError, ValueError) as exc:
            print("Public sample unavailable", number, type(exc).__name__)
            tmp.unlink(missing_ok=True)

if __name__ == "__main__":
    fetch(Path(sys.argv[1]))
