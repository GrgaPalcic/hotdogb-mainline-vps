#!/usr/bin/env python3
"""
Build a stock-derived filtered HD1901 (oplus,dtsi_no = 18865 / 0x49b1) DTBO image
using the exact hotdog-linux-bringup D7 method (filter-dtbo-overlay.py).

Filters entries 2, 3, and 4 (the three 18865 PCB ranges) against our mainline
sm8150-oneplus-hotdogb.dtb while dropping fragment@46 (mutates /soc@0 cells),
fragment@59 (vendor UFS PHY), and fragment@60 (vendor UFS HC).
"""
import hashlib
import pathlib
import struct
import subprocess
import tempfile

import os
import shutil

SCRIPT_DIR = pathlib.Path(__file__).resolve().parent
REPO_DIR = SCRIPT_DIR.parent
def _default_stock_dtbo() -> pathlib.Path:
    for cand in (
        REPO_DIR / "backups/dtbo_b.img",
        REPO_DIR.parent / "backups/HD1901/dtbo_b.img",
    ):
        if cand.exists():
            return cand
    return REPO_DIR / "backups/dtbo_b.img"


STOCK_DTBO = pathlib.Path(os.environ.get("STOCK_DTBO", _default_stock_dtbo()))
MAINLINE_DTB = pathlib.Path(os.environ.get("MAINLINE_DTB", pathlib.Path.home() / "hotdogb-mainline/build-7.0/arch/arm64/boot/dts/qcom/sm8150-oneplus-hotdogb.dtb"))
FILTER_SCRIPT = pathlib.Path(os.environ.get("FILTER_SCRIPT", SCRIPT_DIR / "filter-dtbo-overlay.py"))
AVBTOOL = os.environ.get("AVBTOOL") or shutil.which("avbtool") or str(pathlib.Path.home() / "hotdogb-mainline/tools/avbtool")
WIN_OUT = pathlib.Path(os.environ.get("OUT_DTBO", REPO_DIR / "out/dtbo_b-hotdogb-filtered.img"))
PARTITION_SIZE = 25165824  # 24 MiB
TARGET_ENTRIES = (2, 3, 4)
# Drop stock Android fragments that conflict with mainline DTS:
#   fragment@0/2/4/112: duplicate SPMI PMICs (0-00..0-05 -EEXIST warnings + qpnp-smb5)
#   fragment@46: mutates /soc@0 address/size cells
#   fragment@59/60: vendor UFS PHY & HC
#   fragment@62: phantom sdhc_2 (8804000.mmc, blocks gcc-sm8150 sync_state)
#   fragment@98: unused pcie0
DROP_FRAGMENTS = (
    "fragment@0",
    "fragment@2",
    "fragment@4",
    "fragment@46",
    "fragment@59",
    "fragment@60",
    "fragment@62",
    "fragment@98",
    "fragment@112",
)


def main():
    raw = STOCK_DTBO.read_bytes()
    assert len(raw) == PARTITION_SIZE, f"Unexpected stock dtbo_b size: {len(raw)}"
    magic, total_size, hdr_size, entry_size, entry_count, entries_off, page_size, version = struct.unpack(">8I", raw[:32])
    assert magic == 0xd7b7ab1e and hdr_size == 32 and entry_size == 32 and entry_count == 10

    with tempfile.TemporaryDirectory() as td:
        tmpdir = pathlib.Path(td)
        entries_meta = []
        entries_blobs = []
        for i in range(entry_count):
            eoff = entries_off + i * entry_size
            dt_size, dt_off, dt_id, dt_rev, c0, c1, c2, c3 = struct.unpack(">8I", raw[eoff:eoff+32])
            blob = raw[dt_off:dt_off+dt_size]
            if i in TARGET_ENTRIES:
                ov = tmpdir / f"entry.{i}.dtbo"
                ov.write_bytes(blob)
                cmd = ["python3", str(FILTER_SCRIPT), "--overlay", str(ov), "--base", str(MAINLINE_DTB)]
                for frag in DROP_FRAGMENTS:
                    cmd += ["--drop-fragment", frag]
                res = subprocess.run(cmd, check=True, capture_output=True, text=True)
                # Offline verify fdtoverlay merges cleanly AND preserves /soc@0 2/2 cells
                merged = tmpdir / f"merged.{i}.dtb"
                subprocess.run(["fdtoverlay", "-i", str(MAINLINE_DTB), "-o", str(merged), str(ov)], check=True)
                ac = subprocess.run(["fdtget", "-tx", str(merged), "/soc@0", "#address-cells"], check=True, capture_output=True, text=True).stdout.strip()
                sc = subprocess.run(["fdtget", "-tx", str(merged), "/soc@0", "#size-cells"], check=True, capture_output=True, text=True).stdout.strip()
                assert ac == "2" and sc == "2", f"Entry {i} corrupted /soc@0 cells: {ac}/{sc}"
                blob = ov.read_bytes()
                print(f"Filtered entry {i}: {dt_size} -> {len(blob)} bytes (fdtoverlay OK, /soc@0={ac}/{sc})")
                for line in res.stdout.strip().splitlines():
                    print(f"    {line}")
            entries_meta.append((dt_id, dt_rev, c0, c1, c2, c3))
            entries_blobs.append(blob)

        cur_off = hdr_size + entry_count * entry_size
        table_entries = bytearray()
        payload = bytearray()
        for (dt_id, dt_rev, c0, c1, c2, c3), blob in zip(entries_meta, entries_blobs):
            table_entries += struct.pack(">8I", len(blob), cur_off, dt_id, dt_rev, c0, c1, c2, c3)
            payload += blob
            cur_off += len(blob)

        header = struct.pack(">8I", magic, cur_off, hdr_size, entry_size, entry_count, hdr_size, page_size, version)
        table_bytes = bytes(header) + bytes(table_entries) + bytes(payload)
        rem = len(table_bytes) % page_size
        if rem:
            table_bytes += b"\x00" * (page_size - rem)

        dtbo_avb = tmpdir / "dtbo.img"
        dtbo_avb.write_bytes(table_bytes)
        salt = hashlib.sha256(table_bytes).hexdigest()
        subprocess.run([
            AVBTOOL, "add_hash_footer",
            "--image", str(dtbo_avb),
            "--partition_name", "dtbo",
            "--partition_size", str(PARTITION_SIZE),
            "--hash_algorithm", "sha256",
            "--salt", salt,
            "--algorithm", "NONE",
            "--rollback_index", "0",
            "--rollback_index_location", "0",
            "--flags", "0",
            "--prop", "com.android.build.dtbo.fingerprint:OnePlus/lineage_hotdogb/hotdogb:16/BP4A.251205.006/492a74a39e:userdebug/release-keys",
        ], check=True)
        subprocess.run([AVBTOOL, "verify_image", "--image", str(dtbo_avb)], check=True)
        assert dtbo_avb.stat().st_size == PARTITION_SIZE

        WIN_OUT.parent.mkdir(parents=True, exist_ok=True)
        WIN_OUT.write_bytes(dtbo_avb.read_bytes())
        print(f"SUCCESS: Wrote verified 24 MiB filtered DTBO to {WIN_OUT}")
        print(f"SHA256: {hashlib.sha256(WIN_OUT.read_bytes()).hexdigest()}")


if __name__ == "__main__":
    main()
