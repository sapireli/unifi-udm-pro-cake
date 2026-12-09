#!/usr/bin/env python3
"""Measure aggregate HTTP download goodput for 20 seconds."""

import concurrent.futures
import subprocess
import time

SECONDS = 20
FLOWS = 6
URL = "https://mensura.cdn-apple.com/api/v1/gm/large"

def download(flow):
    result = subprocess.run(
        ["curl", "--http1.1", "--fail", "--silent", "--max-time", str(SECONDS),
         "--output", "/dev/null", "--write-out", "%{size_download}",
         f"{URL}?flow={flow}"],
        capture_output=True,
        text=True,
    )
    downloaded = int(result.stdout or 0)
    # curl exits with 28 when the benchmark reaches its time limit.
    if result.returncode not in (0, 28) or downloaded <= 0:
        raise RuntimeError(f"Download flow {flow} failed with curl exit {result.returncode}")
    return downloaded

started = time.monotonic()
with concurrent.futures.ThreadPoolExecutor(FLOWS) as workers:
    downloaded = sum(workers.map(download, range(FLOWS)))
elapsed = time.monotonic() - started
print(f"{downloaded * 8 / 1e6 / elapsed:.1f} Mbps over {elapsed:.1f} s ({downloaded:,} bytes)")
