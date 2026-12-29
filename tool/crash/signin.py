import sys, time
sys.path.insert(0, 'tool/crash')
from drive import *
exe, x, y = sys.argv[1], int(sys.argv[2]), int(sys.argv[3])
app = App(exe)
time.sleep(14)
app.front(0, 0, int(sys.argv[4]), int(sys.argv[5]))
time.sleep(3)
shot('start')
ok = press_many(app, x, y, [2.5] * 2, 'first two')
shot('after-two')
ok = ok and press_many(app, x, y, [2.0] * 20 + [1.4] * 20 + [0.5] * 20, 'many')
shot('end')
say('RESULT', 'alive' if ok else 'crashed', app.code())
output()
if app.code() is None:
    app.p.kill()
