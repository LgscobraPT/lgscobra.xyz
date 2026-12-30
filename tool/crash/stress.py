"""stress.py exe x y seconds presses gap how wait load: opens the app again and again and presses; counts crashes."""
import os, random, sys
sys.path.insert(0, 'tool/crash')
from drive import *
exe, x, y, seconds, presses, gap = sys.argv[1], int(sys.argv[2]), int(sys.argv[3]), int(sys.argv[4]), int(sys.argv[5]), float(sys.argv[6])
how, wait, load = sys.argv[7], float(sys.argv[8]), int(sys.argv[9])
burn = [subprocess.Popen([sys.executable, '-c', 'while True: pass']) for _ in range(load)]
end = time.time() + seconds
runs = crashes = total = 0
while time.time() < end:
    runs += 1
    app = App(exe, how)
    for _ in range(80):
        time.sleep(0.1)
        if app.window():
            break
    pause = random.uniform(wait, wait + 5)
    opened = time.time()
    time.sleep(pause)
    win = app.window()
    if win:
        u.SetForegroundWindow(win[0])
    if runs == 1:
        shot('start', 500)
    for n in range(1, presses + 1):
        win = app.window()
        if app.code() is None and win:
            click(win[1] + x, win[2] + y)
            total += 1
            until = time.time() + gap
            while time.time() < until and app.code() is None:
                time.sleep(0.05)
            if runs == 1:
                shot(f'press-{n}', 500)
        if app.code() is not None or app.hung():
            crashes += 1
            say(f'run {runs}: CRASH at press {n}, {time.time() - opened:.1f} s after opening, exit code', app.code())
            break
    if app.code() is None:
        app.p.kill()
    time.sleep(0.3)
for b in burn:
    b.kill()
say(f'RESULT runs {runs}, presses {total}, crashes {crashes}')
output()
