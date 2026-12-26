"""Generate a separate build tree from the unmodified full MATRIX release."""
import hashlib
from pathlib import Path
import shutil
import subprocess
import sys
from timing import retime

REV = "5f8c757abbca260e2f389df79df9c52facc11541"


def prepare(repo, dest):
    repo, dest = Path(repo).resolve(), Path(dest).resolve()
    if dest.exists():
        raise SystemExit("Choose a new output path")
    def git(*args):
        return subprocess.check_output(["git", "-C", str(repo), *args])
    if git("rev-parse", "HEAD").decode().strip() != REV:
        raise SystemExit("Expected MATRIX full-core release " + REV)
    # Use tracked blobs, never copy the working tree or Git metadata.
    for name in git("ls-tree", "-r", "--name-only", REV).decode().splitlines():
        if name.startswith(("creator_core/", "thrid_party/unisims/")) or name == "LICENSE":
            path = dest / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(git("show", REV + ":" + name))
    core = dest / "creator_core"
    path = core / "system.v"
    text = path.read_bytes().decode("latin1").replace("\r\n", "\n")
    start, stop = text.index("//Set up NFC PN512"), text.index("// DCM Logic")
    text = text[:start] + """// PN512 uses its own clock and select. P123 is diagnostic input only.
  wire system_miso;
  assign miso = ss ? 1'b1 : system_miso;
  assign nfc_irq_pi = nfc_irq;
  wire [14:0] nfc_addr;
  wire [15:0] nfc_wdata, nfc_rdata;
  wire nfc_wr, nfc_strobe, nfc_ack;

""" + text[stop:]
    text = text.replace(".s6_addr   (3'b111    )", ".s7_addr   (3'b110    ),\n    .s6_addr   (3'b111    )")
    start, stop = text.index("    .s7_ack_i(gnd"), text.index("// RASPBERRY's SPI INTERFACE")
    text = text[:start] + """    .s7_ack_i(nfc_ack), .s7_stb_o(nfc_strobe),
    .s7_adr_o(nfc_addr), .s7_we_o(nfc_wr),
    .s7_dat_o(nfc_wdata), .s7_dat_i(nfc_rdata)
  );

  wb_pn512 reader (
    .clk(clk), .reset(resetn), .stb(nfc_strobe), .we(nfc_wr),
    .addr(nfc_addr), .din(nfc_wdata), .dout(nfc_rdata), .ack(nfc_ack),
    .ce1_sense(ss1), .irq(nfc_irq), .miso(nfc_miso),
    .nss(nfc_cs), .sck(nfc_sck), .mosi(nfc_mosi), .nrstpd(nfc_rst)
  );

""" + text[stop:]
    assert text.count(".s7_addr") == 1
    path.write_bytes(text.encode("latin1"))
    shutil.copyfile(Path(__file__).with_name("wb_pn512.v"), core / "wb_pn512.v")
    mk = core / "Makefile"
    text = mk.read_bytes().decode("latin1").replace("\r\n", "\n")
    text = text.replace("SRC             = $(DESIGN).v", "SRC             = wb_pn512.v $(DESIGN).v")
    assert "wb_pn512.v" in text
    text = text.replace("map -pr b -p", "map -ol high -p")
    mk.write_bytes(text.encode("latin1"))
    retime(core)
    for path in (core/"creator.ucf", core/"system.v", core/"wb_pn512.v"):
        print(hashlib.sha256(path.read_bytes()).hexdigest(), path.name)


if __name__ == "__main__":
    prepare(*sys.argv[1:])
