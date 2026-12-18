import glob
import json
import os
import select
import struct
import subprocess
import time

DESC = bytes(
    [
        0x05,
        0x01,
        0x09,
        0x01,
        0xA1,
        0x01,
        0x09,
        0x01,
        0xA1,
        0x00,
        0x05,
        0x09,
        0x19,
        0x01,
        0x29,
        0x01,
        0x15,
        0x00,
        0x25,
        0x01,
        0x95,
        0x01,
        0x75,
        0x01,
        0x81,
        0x02,
        0x95,
        0x07,
        0x75,
        0x01,
        0x81,
        0x03,
        0xC0,
        0xC0,
        0x05,
        0x06,
        0x09,
        0x20,
        0xA1,
        0x01,
        0x85,
        0x02,
        0x09,
        0x20,
        0x15,
        0x00,
        0x25,
        0x64,
        0x75,
        0x08,
        0x95,
        0x01,
        0x81,
        0x02,
        0x05,
        0x85,
        0x09,
        0x44,
        0x15,
        0x00,
        0x25,
        0x01,
        0x75,
        0x08,
        0x95,
        0x01,
        0x81,
        0x02,
        0xC0,
    ]
)


def read_level():
    try:
        result = subprocess.run(
            ["/run/current-system/sw/bin/wl-mouse", "-j", "info"],
            capture_output=True,
            text=True,
            timeout=5,
            check=False,
        )
        if result.returncode != 0:
            return None
        data = json.loads(result.stdout)
        if not isinstance(data, dict):
            return None
        raw = data.get("battery_percent")
        if raw is None:
            return None
        return max(0, min(100, int(raw))), bool(data.get("charging"))
    except (OSError, subprocess.SubprocessError, TypeError, ValueError):
        return None


def send(fd, value):
    data = bytes([0x02, value[0], value[1]])
    written = os.write(fd, struct.pack("<IH", 12, len(data)) + data)
    if written != 9:
        raise RuntimeError(f"short UHID_INPUT2 write: {written}")


def reply(fd, event, value):
    report, number = struct.unpack_from("<IB", event, 4)
    if value is None:
        os.write(fd, struct.pack("<IIHH", 10, report, 5, 0))
        return
    if number:
        data = bytes([number, value[0], value[1]])
    else:
        data = bytes([value[0], value[1]])
    os.write(fd, struct.pack("<IIHH", 10, report, 0, len(data)) + data)


fd = os.open("/dev/uhid", os.O_RDWR | os.O_CLOEXEC)
hdr = struct.pack(
    "<I128s64s64sHHIIII",
    11,
    b"WLMOUSE Sword X\x00",
    b"",
    b"",
    len(DESC),
    3,
    0x36A7,
    0xA878,
    0,
    0,
)
written = os.write(fd, hdr + DESC + b"\x00" * (4096 - len(DESC)))
if written != len(hdr) + 4096:
    raise RuntimeError(f"short UHID_CREATE2 write: {written}")

level = None
due = 0.0
try:
    while True:
        if glob.glob("/sys/class/power_supply/hid-*") and time.monotonic() >= due:
            value = read_level()
            if value is not None and value != level:
                send(fd, value)
                level = value
            due = time.monotonic() + 1

        if not select.select([fd], [], [], max(0.0, min(0.2, due - time.monotonic())))[
            0
        ]:
            continue

        event = os.read(fd, 4380)
        if len(event) < 4:
            continue

        if struct.unpack_from("<I", event, 0)[0] == 9:
            if level is None:
                level = read_level()
            reply(fd, event, level)
except KeyboardInterrupt:
    pass
finally:
    os.close(fd)
