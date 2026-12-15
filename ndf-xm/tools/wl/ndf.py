"""Line-command client for an esp-ndf test app on the DEVKIT (opening the port resets the board: wait for the banner first)."""
import os, json, time, serial

def _board(name, default):                        # boards.json is the one place that maps boards to USB ids
    try:
        with open(os.path.join(os.path.dirname(__file__), '..', '..', 'boards.json')) as f:
            b = json.load(f)
        return b.get(name.lower()) or b.get(name.upper()) or default
    except (OSError, ValueError):
        return default

DEVKIT = _board('DEVKIT', '')                     # NDF_PORT still overrides it, per run


class Ndf:
    def __init__(self, port=None, ready='ready', timeout=15.0):
        self.port = port or os.environ.get('NDF_PORT', DEVKIT)
        self.s = serial.Serial(); self.s.port, self.s.baudrate, self.s.timeout = self.port, 115200, 0.1
        self.s.dtr = self.s.rts = False
        self.s.open(); self.buf = b''
        self.read_until(ready, timeout)

    def flush(self): self.s.reset_input_buffer(); self.buf = b''

    def read_until(self, marker, timeout):
        out, t0 = [], time.time()
        while time.time() - t0 < timeout:
            self.buf += self.s.read(4096)
            while b'\n' in self.buf:
                l, self.buf = self.buf.split(b'\n', 1); l = l.decode(errors='replace').rstrip()
                out.append(l)
                if l == marker or (marker != 'ok' and marker in l): return out
        raise TimeoutError(f'ndf: no {marker!r} in {timeout} s; got {out[-3:]}')

    def cmd(self, line, timeout=10.0):
        """send a command, return the output lines before its 'ok'"""
        self.s.write((line + '\n').encode())
        return self.read_until('ok', timeout)[:-1]

    def close(self): self.s.close()
