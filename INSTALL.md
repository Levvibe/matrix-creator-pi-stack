# Install MATRIX Creator NFC

## 1. Check the stock setup

Use a MATRIX Creator with a working stock initializer and MATRIX core and microphone modules. The tested host was a Pi 3 Model B running armhf Bookworm with kernel 6.12.62+rpt-rpi-v7. Prepare recovery access or keep a spare working SD card. Stop or close apps using the MATRIX hardware before the trial and activation. Audio checks need exclusive access to the microphone PCM.

See the [compatibility table](COMPATIBILITY.md) for other Raspberry Pi models and operating systems.

Install Python 3.10 or later, Bash, systemd, make, GCC, kmod, ALSA utilities, and kernel headers matching the booted kernel. Package names for the headers vary by OS image. Run this on the Pi:

~~~bash
uname -r
test -d "/lib/modules/$(uname -r)/build"
systemctl status matrixio-initialize.service --no-pager
modinfo -n matrixio_mic
test -c /dev/matrixio_everloop
arecord -l
sudo sha256sum /usr/local/sbin/matrixio-initialize /usr/local/lib/matrixio/system_creator.bit
~~~

The stock fingerprint guard requires the following values. The public stock installer uses a comment-scrubbed initializer by default, which fails this check. See the stock guide for the optional original initializer input. It stops before changing firmware if the layout or hashes differ.

| File | SHA-256 |
| --- | --- |
| /usr/local/sbin/matrixio-initialize | 99c6534df83bc842e090aed22b83aaf4f9103830a721f81da3e9dcdd8e6dc89a |
| /usr/local/lib/matrixio/system_creator.bit | bd9fe1928454aad9e25fdc54ad28fb174ab6c8c54594162d6050c426ecfee1ce |

The published upstream MATRIX initializer may use a different path, unit and firmware image. If these checks differ, the NFC install below requires a port of the stock integration and a supervised hardware test. See [MATRIX's stock setup](https://matrix-io.github.io/matrix-documentation/matrix-creator/device-setup/) and the [stock module sources](https://github.com/matrix-io/matrixio-kernel-modules). Do not remove the hash or ABI checks to get past a mismatch.

## 2. Build and stage

From the extracted repository on the Pi, verify the shipped firmware and run the offline tests:

~~~bash
(cd matrix_nfc/firmware/release && sha256sum -c candidate.sha256)
python3 -B -m unittest discover -s matrix_nfc/tests -v
~~~

Build against the **source matching your installed MATRIX kernel core**. Use the matrixio-kernel-modules source directory containing matrixio-core.c and matrixio-core.h. The build prints the verified module path and compares its imported symbol versions to the installed microphone driver.

~~~bash
bash matrix_nfc/driver/build.sh "$HOME/matrixio-kernel-modules/src"
~~~

Use only the verified matrix_nfc.ko printed by the build. The scratch build also produces a matrixio-core.ko for symbol version generation. Keep your installed core.

~~~bash
sudo bash matrix_nfc/deploy/stage.sh \
  matrix_nfc/firmware/release/creator-nfc-v1.bit \
  565035103cf62ecadbe4fb7c73144a2e15d43963a89cfd09242bfafa7e161509 \
  /absolute/path/printed/by/build/matrix_nfc.ko
~~~

Staging creates /opt/matrix-nfc-v1 and records the original firmware and initializer checksums. It does not load the module or change boot selection. An existing installation at that path is deliberately left alone.

## 3. Trial, activate, and check

Run the supervised trial with all MATRIX audio and sensor apps stopped:

~~~bash
sudo systemd-run --unit=matrix-nfc-trial --collect /bin/bash /opt/matrix-nfc-v1/deploy/trial.sh
sudo journalctl -u matrix-nfc-trial -f
~~~

Wait for **Trial passed and stock firmware restored**. The trial uses volatile FPGA loading and a separate five-minute rescue timer. It checks stock and candidate audio and starts the scanner without writing a tag. If it fails, keep the stock firmware and inspect the logs.

After a successful trial, enable the release and verify it. Keep recovery access while doing this.

~~~bash
sudo bash /opt/matrix-nfc-v1/deploy/activate.sh
sudo bash /opt/matrix-nfc-v1/deploy/control.sh check
sudo env PYTHONPATH=/opt/matrix-nfc-v1 python3 -B examples/watch.py
~~~

Place an ordinary NFC-A tag flat near the board antenna, lift it, and present it again. The example shows existing and new presentations without printing identifiers, reading tag contents, or writing to the tag. For a post-reboot check, repeat the last two commands and inspect both units:

~~~bash
systemctl is-active matrixio-initialize matrix-nfc-load matrix-nfc
sudo journalctl -b -u matrix-nfc-load -u matrix-nfc --no-pager
~~~

The local socket is root-only. Keep it private. Any local automation should treat tag data and identifiers as untrusted. The Python client can read and write supported NDEF text. Use a designated writable test tag for writes and check text by reading it back. Never use a card you depend on.

### Read and write a test tag

Leave your test tag in place and open a Python shell with the installed client:

~~~bash
sudo env PYTHONPATH=/opt/matrix-nfc-v1 python3 -B
~~~

~~~python
from matrix_nfc import Client

reader = Client()
card = reader.status()["current"]
if card is None:
    raise RuntimeError("Present your test tag, then get a new status snapshot.")
print(reader.info(card)["model"])
print(repr(reader.read_text(card)))
~~~

On an empty writable tag you own, run these two lines to write and verify a text record. A write replaces the NDEF text on the tag.

~~~python
reader.write_text(card, "MATRIX Creator test")
assert reader.read_text(card) == "MATRIX Creator test"
~~~

If you lift the tag, get a fresh snapshot before calling the client again. The scanner rejects stale presentations and the write API does not replay uncertain writes.

## Roll back

~~~bash
sudo bash /opt/matrix-nfc-v1/deploy/control.sh rollback
sudo systemctl disable matrix-nfc-load.service matrix-nfc.service
~~~

Rollback disables the candidate marker, stops the scanner, removes the NFC module and runs the original initializer. If immediate reinitialization fails, reboot with the candidate disabled, then verify the original audio and Everloop devices. After a kernel upgrade, rebuild the module and validate the stock fingerprint and audio again before trying NFC.

## Optional 48 dB receiver gain

If a tag reads reliably near the antenna but has too little range through an enclosure, test the optional [receiver launcher](examples/receiver_48db.py). It requests and verifies 48 dB during PN512 initialization. The default service uses its normal gain. Range depends on the tag, alignment, enclosure materials and distance.

~~~bash
sudo install -m 0644 examples/receiver_48db.py /opt/matrix-nfc-v1/receiver_48db.py
sudo systemctl edit matrix-nfc.service
~~~

Add this drop-in, restart the scanner and check its journal for the gain readback:

~~~ini
[Service]
ExecStart=
ExecStart=/usr/bin/python3 -B /opt/matrix-nfc-v1/receiver_48db.py
~~~

To undo this setting, remove those two override lines, reload systemd and restart matrix-nfc. The optional launcher was verified on the original installation with a tag through its enclosure. The standalone installer was checked offline and still needs its own hardware trial.
