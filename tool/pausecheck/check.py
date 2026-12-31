"""check.py exe look|stress-n|slow|slow-n: plays the film on Windows, pauses it, and looks at what happens."""
import io, json, os, random, subprocess, sys, time, urllib.request
sys.path.insert(0, 'tool/pausecheck')
from drive import *
from PIL import Image, ImageDraw, ImageGrab

exe, what = sys.argv[1], sys.argv[2]
slow = what.startswith('slow')
PORT = 8097 if slow else 8096
ids = json.load(open('ids.json'))
LEFT, UP, RIGHT, DOWN, TAB, ENTER, ESC, SPACE, F = 37, 38, 39, 40, 9, 13, 27, 32, 0x46
WIDE = (1920, 1032)


def resolution(width, height):
    class Mode(ctypes.Structure):
        _fields_ = [('name', w.WCHAR * 32), ('spec', w.WORD), ('driver', w.WORD), ('size', w.WORD), ('extra', w.WORD),
                    ('fields', w.DWORD), ('union', ctypes.c_byte * 16), ('color', ctypes.c_short), ('duplex', ctypes.c_short),
                    ('yres', ctypes.c_short), ('tt', ctypes.c_short), ('collate', ctypes.c_short), ('form', w.WCHAR * 32),
                    ('log', w.WORD), ('bits', w.DWORD), ('width', w.DWORD), ('height', w.DWORD), ('flags', w.DWORD), ('hz', w.DWORD),
                    ('rest', w.DWORD * 8)]
    mode = Mode()
    mode.size = ctypes.sizeof(Mode)
    u.EnumDisplaySettingsW(None, -1, ctypes.byref(mode))
    say('screen', mode.width, mode.height, mode.hz)
    mode.width, mode.height, mode.fields = width, height, 0x80000 | 0x100000
    say('resolution', u.ChangeDisplaySettingsW(ctypes.byref(mode), 0), u.GetSystemMetrics(0), u.GetSystemMetrics(1))


def press(vk, times=1, gap=0.12):
    for _ in range(times):
        flag = 1 if vk in (LEFT, UP, RIGHT, DOWN) else 0
        scan = u.MapVirtualKeyW(vk, 0)
        u.keybd_event(vk, scan, flag, 0)
        time.sleep(0.03)
        u.keybd_event(vk, scan, flag | 2, 0)
        time.sleep(gap)


def send(image, name, quality=70):
    out = io.BytesIO()
    image.convert('RGB').save(out, 'JPEG', quality=quality)
    text = base64.b64encode(out.getvalue()).decode()
    print(f'SHOT {name} {image.size}')
    for i in range(0, len(text), 4000):
        print('B64', name, text[i:i + 4000])
    print(f'END {name}', flush=True)


def look(name, width=1600):
    image = ImageGrab.grab()
    image.thumbnail((width, width))
    send(image, name)


def sheet(name, seconds, act, columns=4, width=480):
    """What the screen shows during [seconds] after [act]."""
    start = time.time()
    act()
    grabs = []
    while time.time() - start < seconds:
        at = time.time() - start
        grabs.append((at, ImageGrab.grab()))
    say(name, len(grabs), 'pictures in', f'{seconds} s')
    step = max(1, len(grabs) // 12)
    grabs = grabs[:4] + grabs[4::step][:12]
    cells = []
    for at, image in grabs:
        image.thumbnail((width, width))
        ImageDraw.Draw(image).text((6, image.height - 16), f'{at * 1000:.0f} ms', fill='yellow')
        cells.append(image)
    rows = -(-len(cells) // columns)
    all_ = Image.new('RGB', (columns * width, rows * cells[0].height))
    for n, cell in enumerate(cells):
        all_.paste(cell, (n % columns * width, n // columns * cell.height))
    send(all_, name)


def request(method, path, body=None):
    headers = {'Content-Type': 'application/json', 'Authorization': f'MediaBrowser Client="t", Device="t", DeviceId="t", Version="1", Token="{ids["token"]}"'}
    data = json.dumps(body).encode() if body is not None else None
    urllib.request.urlopen(urllib.request.Request(f'http://127.0.0.1:{PORT}' + path, method=method, headers=headers, data=data), timeout=30).read()


def play(title, seconds):
    item = ids['ids'][title]
    request('POST', f'/UserItems/{item}/UserData?userId={ids["user"]}', {'PlaybackPositionTicks': int(seconds * 1e7), 'Played': False})
    link = f'lgscobra://play?server={ids["server"]}&id={item}'
    subprocess.run([exe, link], timeout=30)
    say('asked to play', title, 'from', seconds)


def start(first=False):
    app = App(exe, 'dumps')
    for _ in range(100):
        time.sleep(0.2)
        if app.window():
            break
    time.sleep(8 if first else 7)
    app.front(0, 0, 1000, 728)
    return app


def sign_in(app):
    time.sleep(2)
    click(300, 378)
    look('form', 700)
    keys('cobra')
    press(TAB)
    keys('test1234')
    time.sleep(0.5)
    press(ENTER)
    time.sleep(9)
    look('who', 700)
    press(ENTER)
    time.sleep(9)
    press(ENTER)
    time.sleep(3)
    look('home', 800)


def watched(title, days_ago):
    when = time.strftime('%Y-%m-%dT%H:%M:%SZ', time.gmtime(time.time() - days_ago * 86400))
    request('POST', f'/UserPlayedItems/{ids["ids"][title]}?userId={ids["user"]}&datePlayed={when}')


def series_page():
    """From Home to the page of the series, which says when it is finished."""
    press(ENTER)  # Not now, to the question about Discord.
    time.sleep(1.5)
    look('home-free', 900)
    watched('Snow', 1.02)
    watched('The Bazaar', 0.02)
    click(288, 480)
    time.sleep(6)
    look('series', 1000)
    click(880, 545)
    time.sleep(1.5)
    look('series-pace', 1000)
    click(880, 545)
    time.sleep(1)
    look('series-pace-closed', 1000)
    win = app.window()
    u.MoveWindow(win[0], 0, 0, *WIDE, True)
    time.sleep(2)
    look('series-wide')
    u.MoveWindow(win[0], 0, 0, 1000, 728, True)
    time.sleep(1.5)
    for n in (1, 2):
        press(DOWN)
        time.sleep(1)
        look(f'series-down-{n}', 1000)
    press(ENTER)
    time.sleep(1.5)
    look('series-enter', 1000)
    u.MoveWindow(app.window()[0], 0, 0, *WIDE, True)
    time.sleep(2)


def hover(share):
    """The mouse on the timeline, this far along it."""
    x = 100 + (size[0] - 220) * share
    for step in range(6, -1, -1):
        u.SetCursorPos(int(x + step * 7), int(bar()))
        time.sleep(0.03)


def along_the_bar(name):
    for part, share in (('left', 0.0), ('middle', 0.5), ('right', 1.0)):
        hover(share)
        time.sleep(1.2)
        look(f'{name}-{part}', 1200)


def pictures_on_the_bar():
    along_the_bar('bar')
    # A pause while the mouse is there: the time must not show through the picture.
    press(SPACE)
    time.sleep(1.5)
    look('bar-paused-there', 1200)
    along_the_bar('bar-paused')
    u.SetCursorPos(int(size[0] * 0.4), int(size[1] * 0.35))
    time.sleep(0.8)
    look('bar-left-again', 1200)
    press(SPACE)
    time.sleep(1)
    sheet('bar-sweep', 1.6, lambda: [(u.SetCursorPos(int(size[0] * (0.15 + 0.7 * i / 60)), int(bar())), time.sleep(0.008)) for i in range(61)])
    # An intro to skip, with its button above the time.
    play('Scales', 706)
    time.sleep(12)
    u.SetCursorPos(int(size[0] * 0.4), int(size[1] * 0.35))
    time.sleep(0.6)
    look('intro', 1200)
    hover(1.0)
    time.sleep(1.2)
    look('intro-bar-right', 1200)
    press(SPACE)
    time.sleep(1.5)
    look('intro-bar-right-paused', 1200)
    u.SetCursorPos(int(size[0] * 0.4), int(size[1] * 0.35))
    time.sleep(1)
    look('intro-paused', 1200)
    # The cast, and the mouse on the bar below it.
    press(TAB, 2, 0.4)
    press(ENTER)
    time.sleep(1.5)
    hover(0.12)
    time.sleep(1.2)
    look('cast-bar', 1200)
    press(ESC)
    time.sleep(0.6)
    for small in ((1280, 720), (1000, 700), (700, 560)):
        u.MoveWindow(app.window()[0], 0, 0, *small, True)
        time.sleep(1)
        globals()['size'] = small
        hover(1.0)
        time.sleep(1.2)
        look(f'bar-window-{small[0]}', 1000)
    globals()['size'] = (min(WIDE[0], u.GetSystemMetrics(0)), min(WIDE[1], u.GetSystemMetrics(1)))
    u.MoveWindow(app.window()[0], 0, 0, size[0], size[1], True)
    time.sleep(1)


def line(speed):
    """How many KB a second the server gives from now on, -1 for all it can. The film needs 160."""
    with open(r'C:\rate.txt', 'w') as out:
        out.write(str(speed))
    say('line', speed)


def away():
    u.SetCursorPos(int(size[0] * 0.4), int(size[1] * 0.35))


def slow_line():
    """Jumps on a line that just keeps up with the film, and on one that does not."""
    # Slow from its first second on, or all of the film is there already.
    line(350)
    play('Scales', 300)
    time.sleep(12)
    look('slow-playing', 1200)
    sheet('slow-jump', 5, lambda: click(size[0] * 0.7, bar()))
    look('slow-after-jump', 1200)
    for share in (0.2, 0.45, 0.9):
        hover(share)
        time.sleep(0.25)
        look(f'slow-bar-{int(share * 100)}-soon', 1000)
        time.sleep(2)
        look(f'slow-bar-{int(share * 100)}', 1000)
    away()
    time.sleep(4)
    press(SPACE)
    time.sleep(1.5)
    sheet('slow-jump-paused', 4, lambda: click(size[0] * 0.3, bar()))
    look('slow-paused', 1200)
    away()
    press(SPACE)
    time.sleep(5)
    look('slow-going-on', 1200)
    line(45)
    sheet('too-slow-jump', 6, lambda: click(size[0] * 0.55, bar()))
    look('too-slow', 1200)
    away()
    press(SPACE)
    time.sleep(1.5)
    look('too-slow-paused', 1200)
    press(SPACE)
    time.sleep(0.5)
    line(-1)
    time.sleep(6)
    look('fast-again', 1200)
    # Out of the film in the middle of a jump, and into another one.
    line(45)
    click(size[0] * 0.2, bar())
    time.sleep(0.8)
    press(ESC, 2, 0.5)
    time.sleep(3)
    look('slow-left', 1000)
    line(-1)
    time.sleep(4)
    look('fast-left', 1000)
    play('Embers', 200)
    time.sleep(8)
    look('another', 1000)


def picture():
    """A free spot of the film."""
    click(size[0] * 0.40, size[1] * 0.35)


def bar():
    """How far down the timeline is."""
    return size[1] - (95 if size[0] < 780 else 103)


def evening():
    """How far down the hour to stop is."""
    return size[1] - 233


def hold_and_move(x, y, by):
    u.SetCursorPos(int(x), int(y))
    time.sleep(0.05)
    u.mouse_event(2, 0, 0, 0, 0)
    for step in range(1, 9):
        u.SetCursorPos(int(x + by * step / 8), int(y))
        time.sleep(0.02)
    u.mouse_event(4, 0, 0, 0, 0)


def notes(name):
    print('--- notes', name)
    if not os.path.exists(r'C:\pause-log.txt'):
        print('none')
        return
    lines = open(r'C:\pause-log.txt', encoding='utf-8').read().splitlines()
    for line in lines:
        if ' frame ' not in line and (what == 'look' or 'TOO' in line):
            print(line)
    parts = [line.split(' frame ')[1].split() for line in lines if ' frame ' in line]
    frames = [(int(part[2]), int(part[4])) for part in parts if len(part) == 5]
    if frames:
        build = sorted(b for b, _ in frames)
        raster = sorted(r for _, r in frames)
        at = lambda values, share: values[min(len(values) - 1, int(len(values) * share))] / 1000
        print(f'frames {len(frames)}: build middle {at(build, .5):.2f}, 95% {at(build, .95):.2f}, 99% {at(build, .99):.2f} ms; '
              f'raster middle {at(raster, .5):.2f}, 95% {at(raster, .95):.2f}, 99% {at(raster, .99):.2f} ms')
    sys.stdout.flush()


SCENES = os.path.expandvars(r'%LOCALAPPDATA%\lgscobra\lgscobra\scenes')


def old_pictures():
    """What 2.46.0 left behind."""
    os.makedirs(os.path.join(SCENES, 'a film'), exist_ok=True)
    for name in ('300000.png', 'scenes.txt'):
        with open(os.path.join(SCENES, 'a film', name), 'w') as out:
            out.write('old')
    say('old pictures there', os.path.exists(SCENES))


def rest_of_the_film():
    """The same frame every time: paused, then a jump to the middle of the bar."""
    press(SPACE)
    time.sleep(1)
    click(size[0] * 0.5, bar())
    time.sleep(4)
    u.SetCursorPos(int(size[0] * 0.4), 2)
    time.sleep(2.5)
    return ImageGrab.grab().convert('RGB')


def rows(image, x):
    return [image.getpixel((x, y)) for y in range(0, image.height, 12)]


def bar_light(image):
    """How bright the bars are, above and below, away from the texts."""
    top = image.crop((int(image.width * .35), 40, int(image.width * .65), 100)).resize((1, 1), Image.BOX).getpixel((0, 0))
    return top


def psnr(a, b, box):
    import math
    from PIL import ImageChops, ImageStat
    stat = ImageStat.Stat(ImageChops.difference(a.crop(box), b.crop(box)))
    mean = sum(value for value in stat.sum2) / sum(stat.count)
    return 99 if mean == 0 else 10 * math.log10(255 * 255 / mean)


def prefs(change):
    import glob
    found = [path for root in ('APPDATA', 'LOCALAPPDATA') for path in glob.glob(os.path.join(os.environ[root], '**', 'shared_preferences.json'), recursive=True)
             if 'cobra' in path.lower()]
    say('prefs', found)
    for path in found:
        data = json.load(open(path, encoding='utf-8'))
        data.update(change)
        json.dump(data, open(path, 'w', encoding='utf-8'))


def glow():
    global app, size
    play('The Long Road', 600)
    time.sleep(14)
    u.SetCursorPos(int(size[0] * 0.4), 2)
    look('glow-playing')
    press(F)
    time.sleep(4)
    look('glow-full')
    press(F)
    time.sleep(2)
    lit = rest_of_the_film()
    send(lit.resize((1600, 900)), 'glow-paused')
    u.MoveWindow(app.window()[0], 0, 0, 760, 1032, True)
    time.sleep(3)
    look('glow-upright')
    u.MoveWindow(app.window()[0], 0, 0, 1920, 620, True)
    time.sleep(3)
    look('glow-sides')
    u.MoveWindow(app.window()[0], 0, 0, size[0], size[1], True)
    time.sleep(2)
    click(size[0] - 101, size[1] - 52)
    time.sleep(1.5)
    look('menu')
    click(size[0] - 354, size[1] - 556)
    time.sleep(1.5)
    look('menu-picture')
    press(ESC)
    time.sleep(0.5)
    say('alive', app.code(), app.hung())
    app.p.terminate()
    time.sleep(2)
    prefs({'ambient_lighting': False})
    app = start()
    press(ENTER)
    time.sleep(6)
    u.MoveWindow(app.window()[0], 0, 0, size[0], size[1], True)
    play('The Long Road', 600)
    time.sleep(14)
    plain = rest_of_the_film()
    send(plain.resize((1600, 900)), 'plain-paused')
    middle = (0, int(size[1] * .3), size[0], int(size[1] * .6))
    say('RESULT light in the bar: with', bar_light(lit), 'without', bar_light(plain))
    say('RESULT picture with and without the glow, PSNR', round(psnr(lit, plain, middle), 1))
    send(lit.crop((700, 380, 1240, 680)), 'close-lit', 95)
    send(plain.crop((700, 380, 1240, 680)), 'close-plain', 95)


resolution(1920, 1080)
old_pictures()
app = start(first=True)
sign_in(app)
size = (min(WIDE[0], u.GetSystemMetrics(0)), min(WIDE[1], u.GetSystemMetrics(1)))
if what == 'look':
    series_page()
win = app.window()
u.MoveWindow(win[0], 0, 0, size[0], size[1], True)
say('old pictures there after the start', os.path.exists(SCENES))
if what != 'glow':
    play('The Bazaar', 300)
    time.sleep(12)
if what == 'glow':
    glow()
elif what == 'slow':
    slow_line()
    say('alive', app.code(), app.hung())
    app.p.terminate() if app.code() is None else None
    notes('slow')
elif what == 'look':
    look('playing', 800)
    pictures_on_the_bar()
    play('The Bazaar', 300)
    time.sleep(12)
    u.SetCursorPos(int(size[0] * 0.4), int(size[1] * 0.35))
    time.sleep(1)
    sheet('pausing', 1.6, picture)
    time.sleep(1)
    look('paused')
    sheet('going-on', 1.2, picture)
    time.sleep(3)
    sheet('pausing-again', 1.2, lambda: press(SPACE, gap=0))
    # The keyboard: to the cast, up to the hour to stop, and there half an hour earlier.
    press(TAB, 2, 0.4)
    look('keyboard-cast', 1000)
    press(UP)
    press(ENTER)
    time.sleep(1)
    look('keyboard-hour')
    press(LEFT, 6, 0.1)
    time.sleep(1)
    look('keyboard-hour-moved', 1000)
    press(ENTER)
    time.sleep(0.5)
    press(UP)
    press(ENTER)
    time.sleep(1.5)
    look('cast')
    press(DOWN)
    press(ENTER)
    time.sleep(2)
    look('person', 1000)
    press(ESC, 2, 0.6)
    look('time-again', 1000)
    for small in ((1280, 720), (1000, 700), (700, 560)):
        u.MoveWindow(app.window()[0], 0, 0, *small, True)
        time.sleep(1.5)
        look(f'window-{small[0]}', 1000)
    u.MoveWindow(app.window()[0], 0, 0, size[0], size[1], True)
    time.sleep(1)
    press(SPACE)
    time.sleep(1)
    press(F)
    time.sleep(3)
    press(SPACE)
    time.sleep(2)
    look('full-screen')
    press(F)
    time.sleep(2)
    play('The Long Road', 600)
    time.sleep(15)
    press(SPACE)
    time.sleep(2)
    look('film')
    # The hour with the mouse: a click asks for it, and then it can be moved.
    click(size[0] - 8 - 60, evening())
    time.sleep(1)
    look('film-hour', 1000)
    hold_and_move(size[0] - 8 - 40, evening(), -150)
    time.sleep(1)
    look('film-hour-moved')
    say('alive', app.code(), app.hung())
    app.p.terminate() if app.code() is None else None
    notes('look')
else:
    random.seed(int(what.split('-')[-1]))
    end = time.time() + 12 * 60
    crashes = actions = 0
    titles = list(ids['ids'])
    last = []
    seen = {}
    while time.time() < end:
        action = random.choices(['toggle', 'quick', 'hour', 'cast', 'resize', 'full', 'seek', 'title', 'wait', 'bar', 'moon', 'leave'],
                                [18, 10, 9, 9, 9, 5, 7, 5, 3, 26, 12, 4])[0]
        last = (last + [action])[-12:]
        if slow and random.random() < 0.15:
            line(random.choice([45, 150, 400, 1500, -1]))
        actions += 1
        if action == 'toggle':
            picture()
            time.sleep(random.uniform(0.05, 1.8))
        elif action == 'quick':
            for _ in range(random.randint(2, 7)):
                picture()
                time.sleep(random.uniform(0.03, 0.35))
        elif action == 'hour':
            press(SPACE)
            time.sleep(random.uniform(0.1, 1.4))
            press(TAB, 2, 0.08)
            press(UP)
            if random.random() < 0.4:
                press(ENTER, random.randint(1, 3), 0.1)
            press(random.choice([LEFT, RIGHT]), random.randint(0, 6), 0.05)
            press(random.choice([UP, DOWN]), random.randint(0, 2), 0.05)
            time.sleep(random.uniform(0.1, 1))
        elif action == 'cast':
            press(SPACE)
            time.sleep(random.uniform(0.2, 1.2))
            press(TAB, 2, 0.08)
            press(ENTER)
            time.sleep(random.uniform(0.1, 0.8))
            press(DOWN, random.randint(0, 2), 0.06)
            press(ENTER)
            time.sleep(random.uniform(0.1, 0.8))
            press(ESC, random.randint(1, 3), 0.15)
        elif action == 'resize':
            win = app.window()
            size = random.choice([(1920, 1032), (1600, 900), (1000, 728), (760, 560), (1280, 720)])
            if win:
                u.MoveWindow(win[0], 0, 0, size[0], size[1], True)
            time.sleep(random.uniform(0.1, 1))
        elif action == 'full':
            press(F)
            time.sleep(random.uniform(0.3, 1.5))
            press(SPACE)
            time.sleep(random.uniform(0.1, 1))
            press(F)
            time.sleep(1)
        elif action == 'seek':
            press(random.choice([LEFT, RIGHT]), random.randint(1, 4), 0.1)
        elif action == 'bar':
            # Looks along the bar, and goes to places on it.
            if random.random() < 0.65:
                press(SPACE)
                time.sleep(random.uniform(0.1, 1.6))
            for _ in range(random.randint(1, 4)):
                for _ in range(random.randint(1, 5)):
                    u.SetCursorPos(int(size[0] * random.uniform(0.08, 0.92)), int(bar()))
                    time.sleep(random.uniform(0.02, 0.15))
                if random.random() < 0.7:
                    click(size[0] * random.uniform(0.08, 0.92), bar())
                    time.sleep(random.uniform(0.1, 2.4))
            seen[action] = seen.get(action, 0) + 1
            if seen[action] <= 3:
                look(f'bar-{seen[action]}', 900)
        elif action == 'moon':
            press(SPACE)
            time.sleep(random.uniform(0.5, 1.6))
            if random.random() < 0.5:
                click(size[0] - random.uniform(50, 110), evening())
            else:
                hold_and_move(size[0] - random.uniform(44, 440), evening() + random.uniform(-8, 24), random.uniform(-200, 200))
            time.sleep(random.uniform(0.1, 0.8))
            seen[action] = seen.get(action, 0) + 1
            if seen[action] <= 3:
                look(f'moon-{seen[action]}', 900)
        elif action == 'leave':
            # Out of the player with the mouse on the bar, and into a film again.
            hover(random.random())
            time.sleep(random.uniform(0, 0.6))
            press(ESC, random.randint(1, 3), random.uniform(0.1, 0.9))
            time.sleep(random.uniform(0.2, 2))
            play(random.choice(titles), random.randint(60, 1100))
            time.sleep(random.uniform(2, 8))
        elif action == 'title':
            play(random.choice(titles), random.randint(60, 900))
            time.sleep(random.uniform(3, 9))
        else:
            time.sleep(random.uniform(2, 14))
        gone = app.code() is not None or app.window() is None
        if not gone and app.hung():
            time.sleep(6)
            gone = app.hung()
        if gone:
            crashes += 1
            say('CRASH after', actions, 'steps, exit code', app.code(), 'steps before it', last)
            look(f'crash-{crashes}', 900)
            if app.code() is None:
                app.p.kill()
            if crashes >= 4:
                break
            time.sleep(2)
            app = start()
            size = (1000, 728)
            play('The Bazaar', 300)
            time.sleep(8)
        if actions % 60 == 0:
            look(f'after-{actions}', 640)
    say(f'RESULT {what}: {actions} steps, {crashes} crashes')
    app.p.terminate() if app.code() is None else None
    notes(what)
