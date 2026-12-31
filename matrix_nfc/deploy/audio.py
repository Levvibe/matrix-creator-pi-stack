"""One second of ALSA capture with audio applications stopped. Retain statistics only."""
from array import array
import statistics
import subprocess

cmd = ("arecord", "-q", "-D", "hw:MATRIXIOSOUND,0", "-c8", "-r16000",
       "-f", "S16_LE", "-d1", "-t", "raw")
buf = array("h", subprocess.check_output(cmd, timeout=6))
if len(buf) != 16000*8:
    raise SystemExit("Truncated capture")
channels = [buf[4096*8+n::8] for n in range(8)]
for n, data in enumerate(channels):
    print(n, "min/max", min(data), max(data), "stddev", round(statistics.pstdev(data), 2))
if any(len(set(data)) < 4 for data in channels) or len({x.tobytes() for x in channels}) != 8:
    raise SystemExit("Constant or duplicated channels")
