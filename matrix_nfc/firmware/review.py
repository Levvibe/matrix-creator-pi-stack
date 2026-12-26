"""Compare release artifacts to the simulated sources and check ISE reports."""
from pathlib import Path
import hashlib
import re
import sys


def review(core, reference):
    report = core / "build"
    twr = (report/"project_r.twr").read_text()
    par = (report/"project_r.par").read_text()
    pads = (report/"project_r_pad.csv").read_text()
    for p in reference.rglob("*"):
        if p.suffix in (".ucf", ".v", ".ram") and p.is_file():
            if p.read_bytes() != (core / p.relative_to(reference)).read_bytes():
                raise ValueError(f"Source mismatch {p}")
    ucf = (core/"creator.ucf").read_bytes()
    if hashlib.sha256(ucf).hexdigest() != "4586d611b510176c3088cf0d4c945322131a8a9c0968c173eb2cdead8e76ffcf":
        raise ValueError("Constraints differ from MATRIX release")
    for part in ("xc6slx4", "tqg144", "-2"):
        if not re.search(r"^#(PACKAGE|PART TYPE|SPEED GRADE):\s+"+part+r"\s*$", pads, re.M):
            raise ValueError("Wrong target")
    def norm(s):
        return s.strip().lower().replace("[","<").replace("]",">")
    expected = {pin: norm(net) for net,pin in re.findall(
        r'^\s*NET\s+"([^"]+)"\s+LOC\s*=\s*"(P\d+)"', ucf.decode("latin1"), re.M)}
    actual = {r[0]:norm(r[1]) for line in pads.splitlines() if line.startswith("P")
              and ",LOCATED," in line for r in [line.split(",")]}
    diff = {p:(expected.get(p),actual.get(p)) for p in expected.keys()|actual.keys()
            if expected.get(p)!=actual.get(p)}
    print("Pins constrained",len(expected),"located",len(actual),"differences",diff)
    if diff or len(actual)<80:
        raise ValueError("Review mapping")
    if not re.search(r"^Timing Score:\s+0\b", par, re.M) or not re.search(
            r"^Timing errors:\s+0\s+Score:\s+0\b", twr, re.M):
        raise ValueError("Timing failed")
    for group in ("TS_PER_CLK50", "TS_PER_SCK", "TS_dcm_clkfx", "TS_dcm_nclkfx"):
        section = twr.split("Timing constraint: "+group+" =")[1].split("Timing constraint:")[0]
        if not re.search(r"^\s*0 timing errors detected", section, re.M):
            raise ValueError(group)
        print(group, re.findall(r"Slack:\s+([-0-9.]+)ns", section)[:1])
    bit = (core/"system.bit").read_bytes()
    if b"6slx4tqg144" not in bit[:200] or len(bit)<300000:
        raise ValueError("Unexpected image")
    print("Verified SHA256", hashlib.sha256(bit).hexdigest())


if __name__ == "__main__":
    review(*map(Path,sys.argv[1:]))
