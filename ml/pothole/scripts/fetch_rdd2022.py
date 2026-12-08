"""Download only the needed parts of RDD2022 from Figshare.

The full archive is 13.3 GB (Norway alone is ~10 GB). This script reads the zip
central directory with HTTP range requests and extracts only the *train*
folders (images + VOC xml annotations) of the selected countries — the RDD2022
test folders have no public annotations, so they are useless for evaluation.

Usage:
    python fetch_rdd2022.py --out C:/ml-data/rdd2022 --countries India Japan Czech United_States China_MotorBike
"""
import argparse
import os
import struct
import subprocess
import sys
import zipfile

URL = "https://ndownloader.figshare.com/files/38030910"  # RDD2022_released_through_CRDDC2022.zip


def get_range(start: int, end: int) -> bytes:
    """Bytes [start, end] inclusive (curl follows Figshare's short-lived signed redirect)."""
    for attempt in range(6):
        r = subprocess.run(
            ["curl", "-sSL", "--retry", "5", "-r", f"{start}-{end}", URL],
            capture_output=True,
        )
        if r.returncode == 0 and len(r.stdout) == end - start + 1:
            return r.stdout
        print(f"  range retry {attempt + 1}: got {len(r.stdout)} bytes", file=sys.stderr)
    raise RuntimeError(f"range {start}-{end} failed")


def download_span(start: int, end: int, path: str) -> None:
    """Resumable download of a large byte span to a local file."""
    have = os.path.getsize(path) if os.path.exists(path) else 0
    total = end - start + 1
    while have < total:
        print(f"  downloading {have / 1e6:.0f}/{total / 1e6:.0f} MB")
        subprocess.run(
            ["curl", "-sSL", "--retry", "10", "-r", f"{start + have}-{end}", URL],
            stdout=open(path, "ab"),
        )
        new = os.path.getsize(path)
        if new == have:
            raise RuntimeError("download stalled")
        have = new


def central_directory(size: int):
    tail = get_range(size - 65_557, size - 1)
    eocd = tail.rfind(b"PK\x05\x06")
    cd_size, cd_off = struct.unpack("<II", tail[eocd + 12 : eocd + 20])
    if cd_off == 0xFFFFFFFF or cd_size == 0xFFFFFFFF:  # ZIP64
        loc = tail.rfind(b"PK\x06\x07")
        (z64_off,) = struct.unpack("<Q", tail[loc + 8 : loc + 16])
        rec = get_range(z64_off, z64_off + 55)
        cd_size, cd_off = struct.unpack("<QQ", rec[40:56])
    cd = get_range(cd_off, cd_off + cd_size - 1)

    entries, p = [], 0
    while p < len(cd) and cd[p : p + 4] == b"PK\x01\x02":
        method = struct.unpack("<H", cd[p + 10 : p + 12])[0]
        csize, usize = struct.unpack("<II", cd[p + 20 : p + 28])
        nlen, xlen, clen = struct.unpack("<HHH", cd[p + 28 : p + 34])
        (off,) = struct.unpack("<I", cd[p + 42 : p + 46])
        name = cd[p + 46 : p + 46 + nlen].decode("utf-8", "replace")
        extra = cd[p + 46 + nlen : p + 46 + nlen + xlen]
        # ZIP64 extra field overrides 0xFFFFFFFF values in order usize, csize, offset.
        q = 0
        while q + 4 <= len(extra):
            hid, hlen = struct.unpack("<HH", extra[q : q + 4])
            if hid == 1:
                vals = list(struct.unpack("<" + "Q" * (hlen // 8), extra[q + 4 : q + 4 + hlen]))
                if usize == 0xFFFFFFFF:
                    usize = vals.pop(0)
                if csize == 0xFFFFFFFF:
                    csize = vals.pop(0)
                if off == 0xFFFFFFFF:
                    off = vals.pop(0)
            q += 4 + hlen
        entries.append((name, method, csize, usize, off))
        p += 46 + nlen + xlen + clen
    return entries


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", required=True)
    ap.add_argument("--countries", nargs="+",
                    default=["India", "Japan", "Czech", "United_States", "China_MotorBike"])
    args = ap.parse_args()

    size = int(subprocess.run(
        ["curl", "-sSL", "-r", "0-0", "-D", "-", "-o", os.devnull, URL],
        capture_output=True, text=True).stdout.lower().split("content-range: bytes 0-0/")[-1].split()[0])
    print(f"archive size {size / 1e9:.2f} GB")
    entries = central_directory(size)
    print(f"{len(entries)} entries in archive")

    os.makedirs(args.out, exist_ok=True)
    by_name = {e[0]: e for e in entries}

    # The archive holds one *stored* (uncompressed) zip per country, e.g.
    # RDD2022/India.zip — download just those byte ranges, then extract the
    # train folder (the test folders have no public annotations).
    for country in args.countries:
        done_flag = os.path.join(args.out, f".{country}.done")
        if os.path.exists(done_flag):
            print(f"{country}: already extracted")
            continue
        entry = by_name.get(f"RDD2022/{country}.zip")
        if entry is None:
            print(f"!! {country}.zip not in archive")
            continue
        _, method, csize, _, off = entry
        if method != 0:
            raise RuntimeError("expected stored inner zip")
        hdr = get_range(off, off + 29)
        nlen, xlen = struct.unpack("<HH", hdr[26:30])
        data_start = off + 30 + nlen + xlen
        inner = os.path.join(args.out, f"{country}.zip")
        print(f"{country}: {csize / 1e6:.0f} MB")
        download_span(data_start, data_start + csize - 1, inner)

        with zipfile.ZipFile(inner) as z:
            members = [n for n in z.namelist() if "/train/" in n.replace("\\", "/")]
            z.extractall(args.out, members)
        os.remove(inner)
        open(done_flag, "w").close()
        print(f"{country}: extracted {len(members)} files")


if __name__ == "__main__":
    main()
