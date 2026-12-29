"""Runs the app under a debugger, presses twice, prints what the debugger saw."""
import sys, threading
sys.path.insert(0, 'tool/crash')
from drive import *
exe, x, y = sys.argv[1], int(sys.argv[2]), int(sys.argv[3])
app = App(exe)
time.sleep(12)
app.front(0, 0, int(sys.argv[4]), int(sys.argv[5]))
cdb = r'C:\Program Files (x86)\Windows Kits\10\Debuggers\x64\cdb.exe'
d = subprocess.Popen([cdb, '-p', str(app.p.pid), '-y', r'srv*C:\sym*https://msdl.microsoft.com/download/symbols',
                      '-c', 'sxd av; sxe c000001d; .echo ready; g; .echo ===STOPPED; .lastevent; r; kn 60; u @rip-60 L30; lm m flutter_windows; lm m lgscobra; lm m app; ~*kn 12; q'],
                     stdout=open('cdb.txt', 'w'), stderr=subprocess.STDOUT, stdin=subprocess.DEVNULL)
time.sleep(12)
press_many(app, x, y, [3] * 4, 'under the debugger')
try:
    d.wait(60)
except Exception as e:
    say(e)
t = open('cdb.txt', errors='replace').read()
i = t.find('===STOPPED', t.find('ready\n') + 10)
print(t[:1500]); print('.....'); print(t[i - 3000 if i > 3000 else 0:][:60000])
if app.code() is None:
    app.p.kill()
