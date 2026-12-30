"""stress.py exe x y seconds presses gap how wait: opens the app again and again and presses; counts crashes."""
import os, sys
sys.path.insert(0, 'tool/crash')
from drive import *
exe, x, y, seconds, presses, gap = sys.argv[1], int(sys.argv[2]), int(sys.argv[3]), int(sys.argv[4]), int(sys.argv[5]), float(sys.argv[6])
how, wait = sys.argv[7], float(sys.argv[8])
end = time.time() + seconds
runs = crashes = total = 0
while time.time() < end:
    runs += 1
    app = App(exe, how)
    for _ in range(40):
        time.sleep(0.25)
        if app.window():
            break
    time.sleep(wait)
    app.front(0, 0, 1024, 740 if how == 'logged' else 768)
    time.sleep(1)
    for n in range(1, presses + 1):
        win = app.window()
        if app.code() is None and win:
            click(win[1] + x, win[2] + y)
            total += 1
            time.sleep(gap)
        if app.code() is not None:
            crashes += 1
            say(f'run {runs}: CRASH at press {n}, exit code', app.code())
            break
    else:
        say(f'run {runs}: fine')
        app.p.kill()
    time.sleep(1)
shot('end', 500)
say(f'RESULT runs {runs}, presses {total}, crashes {crashes}')
output()
