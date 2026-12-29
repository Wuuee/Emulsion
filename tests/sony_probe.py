"""Opt-in private decoder check on a disposable simulator runner.

Photography Blog and dkamera.de offer ARWs for evaluation in their reviews.
The originals stay on those sites. Never check in, display or archive
the files, crops, thumbnails, metadata or exported images.
Alternative public-domain fixtures are indexed at rawsnap.org/cameras/sony-a7c-ii.
"""
from pathlib import Path
from hashlib import sha256
import os
import subprocess
import sys

# These are internal IDs. Both have a 7008 x 4672 default crop. Pin the
# original bytes so a replaced download cannot silently change the mode.
REVIEW_FILES = {
    9001: (70_238_208, "32059163a294a43b37e4c6a487d922205e48af1631920c544b3e2b3994bfbe40"),  # compression 1
    9002: (40_361_984, "6aa750bb86197d94b8242e93e6ee543dd7c18dfad4f55c8eecceca63efbdb0ea"),  # 32767
}
SAMPLES = {
    9001: "https://img.photographyblog.com/reviews/sony_a7c_ii/sample_images/sony_a7c_ii_01.arw",
    9002: "https://www.dkamera.de/media/testberichte/sony/alpha-7c-ii/6_beispielaufnahmen/bilder/4_real_raw/01.ARW?download",
    6868: "https://raw.pixls.us/getfile.php/6868/nice/Sony%20-%20ILCE-7CM2%20-%2014bit%20%283%3A2%29.ARW",
    6865: "https://raw.pixls.us/getfile.php/6865/nice/Sony%20-%20ILCE-7CM2%20-%2014bit%2014bit%20uncompressed%20%283%3A2%29.ARW",
    6867: "https://raw.pixls.us/getfile.php/6867/nice/Sony%20-%20ILCE-7CM2%20-%2014bit%20%284%3A3%29.ARW",
}

def fetch(target):
    if os.environ.get("GITHUB_ACTIONS") != "true" or os.environ.get("EMULSION_SONY_CHECK") != "1":
        print("No external camera test requested.")
        return
    available = set()
    for number, url in SAMPLES.items():
        if number not in REVIEW_FILES and available.intersection(REVIEW_FILES):
            break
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
            if number in REVIEW_FILES and (tmp.stat().st_size, digest) != REVIEW_FILES[number]:
                raise ValueError("unrecognized review file")
            print("Public sample", number, tmp.stat().st_size, digest)
            tmp.replace(path)
            available.add(number)
        except (OSError, subprocess.CalledProcessError, ValueError) as exc:
            print("Public sample unavailable", number, type(exc).__name__)
            tmp.unlink(missing_ok=True)
    for missing in sorted(REVIEW_FILES.keys() - available):
        print(f"::warning::Sony fixture {missing} unavailable. That mode was not verified.")

if __name__ == "__main__":
    fetch(Path(sys.argv[1]))
