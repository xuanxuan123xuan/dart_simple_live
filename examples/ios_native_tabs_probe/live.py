"""One live HTTP response per open, no seek or pre-rendered local file."""
import json
import subprocess
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from imageio_ffmpeg import get_ffmpeg_exe


def event(kind, port, size=0):
    print(json.dumps(dict(at=round(time.time()*1000), kind=kind, port=port, size=size)), flush=True)


def encoder():
    # Encoded frame number, MSB first between cyan and magenta guard strips.
    filters = ['drawbox=0:0:640:48:black:t=fill',
               'drawbox=0:0:40:48:cyan:t=fill', 'drawbox=600:0:40:48:magenta:t=fill']
    for bit in range(14):
        filters.append(f"drawbox={40+bit*40}:0:40:48:white:t=fill:enable='mod(floor(n/{2**(13-bit)}),2)'")
    return [get_ffmpeg_exe(), '-nostdin', '-loglevel', 'error',
            '-f', 'lavfi', '-i', 'testsrc2=size=640x360:rate=24',
            '-f', 'lavfi', '-i', 'sine=frequency=440:sample_rate=48000',
            '-vf', ','.join(filters), '-c:v', 'libx264', '-preset', 'ultrafast',
            '-tune', 'zerolatency', '-g', '24', '-b:v', '1000k', '-maxrate', '1100k',
            '-bufsize','550k','-c:a', 'aac', '-b:a', '64k',
            '-t', '150', '-muxrate','1504000', '-f', 'mpegts', 'pipe:1']


class Live(BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path != '/live.ts':
            self.send_error(404)
            return
        port = self.client_address[1]
        event('connect', port)
        self.send_response(200)
        self.send_header('Content-Type', 'video/mp2t')
        self.end_headers()
        size = 0
        tick = start = time.monotonic()
        try:
            # 1,000 TS packets/s, delivered in 40 ms groups. The client cannot seek.
            for offset in range(0,len(source),7520):
                time.sleep(max(0,start+offset/188000-time.monotonic()))
                data = source[offset:offset+7520]
                self.wfile.write(data)
                size += len(data)
                if time.monotonic() - tick >= 0.5:
                    event('bytes', port, size)
                    tick = time.monotonic()
        except (BrokenPipeError, ConnectionResetError):
            pass
        finally:
            event('end', port, size)


if __name__ == '__main__':
    source = subprocess.check_output(encoder())
    event('encoded',0,len(source))
    ThreadingHTTPServer(('127.0.0.1', 18674), Live).serve_forever()
