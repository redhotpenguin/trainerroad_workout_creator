"""Read-only DIRCON probe: discover services/characteristics, listen to
notifications. Never writes to a control point."""
import socket, struct, sys, time, uuid

HOST, PORT = sys.argv[1], int(sys.argv[2])
LISTEN = float(sys.argv[3]) if len(sys.argv) > 3 else 6
BASE = "-0000-1000-8000-00805f9b34fb"
NAMES = {"1818": "Cycling Power", "1826": "Fitness Machine (FTMS)", "180a": "Device Info",
         "2a63": "CP Measurement", "2a65": "CP Feature", "2a5d": "Sensor Location",
         "2a66": "CP Control Point", "2acc": "FTMS Feature", "2ad2": "Indoor Bike Data",
         "2ad3": "Training Status", "2ad6": "Supported Resistance Range",
         "2ad8": "Supported Power Range", "2ad9": "FTMS Control Point",
         "2ada": "Fitness Machine Status", "2a29": "Manufacturer", "2a24": "Model",
         "2a26": "Firmware", "2a27": "Hardware", "2a25": "Serial"}

def short(u):
    s = str(u)
    return s[4:8] if s.endswith(BASE) and s.startswith("0000") else s

def name(u):
    return NAMES.get(short(u), "")

sock = socket.create_connection((HOST, PORT), timeout=5)
seq = 0
pending = b""

def recv_msg(timeout=3):
    global pending
    sock.settimeout(timeout)
    while len(pending) < 6:
        chunk = sock.recv(4096)
        if not chunk: raise EOFError
        pending += chunk
    ver, ident, sq, code, length = struct.unpack(">BBBBH", pending[:6])
    while len(pending) < 6 + length:
        pending += sock.recv(4096)
    body = pending[6:6 + length]
    pending = pending[6 + length:]
    return ident, sq, code, body

def request(ident, body=b""):
    global seq
    seq = (seq + 1) & 0xFF
    sock.sendall(struct.pack(">BBBBH", 1, ident, seq, 0, len(body)) + body)
    while True:
        i, sq, code, b = recv_msg()
        if i == 0x06:
            continue  # notification during a request
        return code, b

code, body = request(0x01)
services = [uuid.UUID(bytes=body[i:i + 16]) for i in range(0, len(body), 16)]
print(f"discover services: code={code}, {len(services)} services")
chars = {}
for s in services:
    code, b = request(0x02, s.bytes)
    print(f"\nservice {short(s)} {name(s)}  (code {code})")
    for i in range(16, len(b), 17):
        c = uuid.UUID(bytes=b[i:i + 16]); props = b[i + 16]
        flags = [n for bit, n in ((1, "read"), (2, "write"), (4, "notify")) if props & bit]
        chars[c] = props
        print(f"  char {short(c):36} {name(c):26} {','.join(flags)}")

print("\nreads:")
for c, p in chars.items():
    if p & 1:
        code, b = request(0x03, c.bytes)
        v = b[16:]
        txt = v.decode("utf-8", "replace") if all(32 <= x < 127 for x in v) and v else v.hex()
        print(f"  {short(c):36} {name(c):26} {txt}")

notify = [c for c, p in chars.items() if p & 4 and short(c) in ("2a63", "2ad2", "2ada", "2ad3")]
for c in notify:
    code, _ = request(0x05, c.bytes + b"\x01")
    print(f"enable notify {name(c)}: code {code}")
print(f"\nlistening {LISTEN}s ...")
end = time.time() + LISTEN
counts = {}
while time.time() < end:
    try:
        i, sq, code, b = recv_msg(timeout=max(0.1, end - time.time()))
    except (socket.timeout, TimeoutError):
        break
    if i == 0x06:
        c = uuid.UUID(bytes=b[:16]); counts[name(c)] = counts.get(name(c), 0) + 1
        if counts[name(c)] <= 3:
            print(f"  notify {name(c):24} {b[16:].hex()}")
print("notification counts:", counts)
for c in notify:
    request(0x05, c.bytes + b"\x00")
sock.close()
