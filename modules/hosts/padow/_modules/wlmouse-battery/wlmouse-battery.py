import json
import os
import select
import struct
import subprocess
import sys
import threading
import time

WL_MOUSE = os.environ.get("WL_MOUSE_BIN", "wl-mouse")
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
stop = threading.Event()
level = None
watch_proc = None


def run_json(*args):
    try:
        result = subprocess.run(
            [WL_MOUSE, *args],
            capture_output=True,
            text=True,
            timeout=5,
            check=False,
        )
        return json.loads(result.stdout) if result.returncode == 0 else None
    except (OSError, subprocess.SubprocessError, ValueError):
        return None


def battery(data):
    if not isinstance(data, dict):
        return None
    percent, charging = data.get("battery_percent"), data.get("charging")
    if type(percent) is int and type(charging) is bool:
        return percent, charging


def watch():
    global level, watch_proc
    while not stop.is_set():
        try:
            with subprocess.Popen(
                [WL_MOUSE, "-j", "watch"],
                stdout=subprocess.PIPE,
                stderr=subprocess.DEVNULL,
                text=True,
            ) as watch_proc:
                if watch_proc.stdout is not None:
                    for line in watch_proc.stdout:
                        event = json.loads(line)
                        if event.get("event") == "battery":
                            level = (event["percent"], event["charging"])
        except (OSError, subprocess.SubprocessError, ValueError):
            pass
        watch_proc = None
        stop.wait(5)


def poll(device):
    global level
    while not stop.wait(5):
        data = run_json("-j", "info")
        if isinstance(data, dict) and data.get("connection") != device.get("connection"):
            stop.set()
            return
        if (value := battery(data)) is not None:
            level = value


def write_event(fd, data):
    written = os.write(fd, data)
    if written != len(data):
        raise RuntimeError(f"short UHID write: {written}/{len(data)}")


def create_uhid(device):
    fd = os.open("/dev/uhid", os.O_RDWR | os.O_CLOEXEC)
    try:
        write_event(
            fd,
            struct.pack(
                "<I128s64s64sHHIIII",
                11,
                device["name"].encode()[:127],
                b"",
                b"",
                len(DESC),
                3,
                device["vid"],
                device["pid"],
                0,
                0,
            )
            + DESC
            + b"\x00" * (4096 - len(DESC)),
        )
    except Exception:
        os.close(fd)
        raise
    return fd


def send_level(fd, value):
    write_event(fd, struct.pack("<IH", 12, 3) + bytes([0x02, *value]))


def reply(fd, event, value):
    report, number = struct.unpack_from("<IB", event, 4)
    if value is None:
        write_event(fd, struct.pack("<IIHH", 10, report, 5, 0))
    else:
        data = bytes([number, *value]) if number else bytes(value)
        write_event(fd, struct.pack("<IIHH", 10, report, 0, len(data)) + data)


while True:
    devices = run_json("-j", "list")
    if devices:
        device = next(
            (device for device in devices if device.get("connection") == "wired"),
            devices[0],
        )
        break
    time.sleep(2)
print(
    f"Using {device['name']} (VID:{device['vid']:#06x} PID:{device['pid']:#06x})",
    file=sys.stderr,
)
level = battery(run_json("-j", "info"))
fd = create_uhid(device)
threading.Thread(target=watch, daemon=True).start()
threading.Thread(target=poll, args=(device,), daemon=True).start()

started = False
sent = None
try:
    while not stop.is_set():
        if started and level is not None and level != sent:
            send_level(fd, level)
            sent = level
        readable, _, _ = select.select([fd], [], [], 1)
        if fd not in readable:
            continue
        event = os.read(fd, 4380)
        if len(event) < 4:
            continue
        kind = struct.unpack_from("<I", event, 0)[0]
        if kind == 3:
            started = True
        elif kind == 9 and len(event) >= 8:
            reply(fd, event, level)
finally:
    stop.set()
    if watch_proc is not None and watch_proc.poll() is None:
        watch_proc.terminate()
    os.close(fd)
