#!/usr/bin/env python3
"""debugger.py METHOD COMMAND...: attaches jdb to the app on port 8700, waits until
METHOD runs, and then gives the commands there. Exits 1 if METHOD was never reached."""
import subprocess, sys, threading, time
method, commands = sys.argv[1], sys.argv[2:]
p = subprocess.Popen(['jdb', '-connect', 'com.sun.jdi.SocketAttach:hostname=localhost,port=8700'],
                     stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
out = bytearray()
def read():
    while True:
        b = p.stdout.read(1)
        if not b: return
        out.extend(b)
threading.Thread(target=read, daemon=True).start()
def say(s):
    try: p.stdin.write((s + '\n').encode()); p.stdin.flush()
    except OSError: pass
time.sleep(3)
say('stop in ' + method)
lat, hit = 389100, False
for i in range(60):
    lat += 3
    subprocess.run(['adb', 'emu', 'geo', 'fix', '-77.0365', '%.4f' % (lat / 10000), '30', '9', '40'], stdout=subprocess.DEVNULL, timeout=20)
    time.sleep(1)
    if b'Breakpoint hit' in out: hit = True; break
say('clear ' + method); time.sleep(1)
if hit:
    for c in commands: say(c); time.sleep(1.5)
    say('cont'); time.sleep(1.5)
for i in range(2): say('resume'); time.sleep(1)
say('quit'); time.sleep(1.5)
p.kill()
print(out.decode(errors='replace'))
sys.exit(0 if hit else 1)
