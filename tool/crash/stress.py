"""stress.py exe page seconds: opens the app again and again and changes the language; counts crashes."""
import random, sys
sys.path.insert(0, 'tool/crash')
from drive import *
exe, page, seconds = sys.argv[1], sys.argv[2], int(sys.argv[3])
english, portuguese = {'signin': ((180, 643), (390, 643)), 'home': ((560, 440), (750, 440))}[page]
picture = (826, 34)
end = time.time() + seconds
runs = crashes = total = 0


def rest(app, gap):
    until = time.time() + gap
    while time.time() < until and app.code() is None:
        time.sleep(0.05)


while time.time() < end:
    runs += 1
    app = App(exe, 'dumps')
    for _ in range(80):
        time.sleep(0.1)
        if app.window():
            break
    app.front(0, 0, 1000, 728)
    opened = time.time()
    rest(app, random.uniform(7, 12))
    if runs == 1:
        shot('start', 640)
    steps = []
    for n in range(4):
        if page == 'home':
            # The card opens, two or three changes, and it closes again.
            steps += [(picture, 1.0)]
        steps += [(portuguese, random.choice([0.3, 1.2, 2.4])), (english, random.choice([1.2, 2.4])), (portuguese, 2.4), (english, 2.4)]
        if page == 'home':
            steps += [((300, 650), 0.8)]
    for n, (at, gap) in enumerate(steps, 1):
        if app.code() is None and app.window():
            click(*at)
            total += at in (english, portuguese)
            if runs == 1 and n < 8:
                rest(app, 0.75)
                shot(f'press-{n}', 640)
            rest(app, gap)
        if app.code() is not None or app.hung():
            crashes += 1
            say(f'run {runs}: CRASH at step {n}, {time.time() - opened:.1f} s after opening, exit code', app.code())
            break
    if app.code() is None:
        if runs % 5 == 0:
            shot(f'end-{runs}', 500)
        app.p.kill()
    time.sleep(0.3)
say(f'RESULT runs {runs}, presses {total}, crashes {crashes}')
