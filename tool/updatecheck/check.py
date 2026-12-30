"""check.py setups what: the app updates itself on Windows, and everything that shows up on screen is written down."""
import hashlib, http.server, io, json, os, shutil, subprocess, sys, threading, time
sys.path.insert(0, 'tool/updatecheck')
from drive import *
from PIL import Image, ImageDraw, ImageGrab

setups, what = os.path.abspath(sys.argv[1]), sys.argv[2]
FROM, TO = {'before': ('old', 'old'), 'first': ('old', 'new'), 'keys': ('old', 'new'), 'later': ('new', 'next'), 'opened': ('new', 'next'),
            'broken': ('new', 'broken'), 'locked': ('new', 'next')}[what]
home = os.path.expandvars(r'%LOCALAPPDATA%\Programs\lgscobra.xyz')
exe = os.path.join(home, 'lgscobra.exe')
ENTER, TAB = 13, 9
offer = {'file': None}
T0 = time.time()


# ---- GitHub's part
class GitHub(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path == '/latest':
            file = offer['file']
            release = {'tag_name': 'v3.0.0' if file else 'v0.0.1', 'html_url': 'http://127.0.0.1:8099/page', 'assets': []}
            if file:
                digest = hashlib.sha256(open(file, 'rb').read()).hexdigest()
                release['assets'] = [{'name': 'lgscobra-setup.exe', 'digest': 'sha256:' + digest, 'browser_download_url': 'http://127.0.0.1:8099/setup'}]
            body, kind = json.dumps(release).encode(), 'application/json'
        else:
            body, kind = open(offer['file'], 'rb').read(), 'application/octet-stream'
            offer['file'] = None  # The new version is not offered itself again.
            event('the download starts')
        self.send_response(200)
        self.send_header('Content-Type', kind)
        self.send_header('Content-Length', str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *a):
        pass


# ---- What is on the screen
events = []


def event(*a):
    events.append((time.time(), ' '.join(str(x) for x in a)))


def windows():
    found = {}

    @ctypes.WINFUNCTYPE(ctypes.c_bool, w.HWND, w.LPARAM)
    def each(h, _):
        if u.IsWindowVisible(h):
            r = w.RECT()
            u.GetWindowRect(h, ctypes.byref(r))
            pid = w.DWORD()
            u.GetWindowThreadProcessId(h, ctypes.byref(pid))
            name, title = ctypes.create_unicode_buffer(200), ctypes.create_unicode_buffer(200)
            u.GetClassNameW(h, name, 200)
            u.InternalGetWindowText(h, title, 200)
            found[h] = (pid.value, name.value, title.value, r.right - r.left, r.bottom - r.top)
        return True

    u.EnumWindows(each, 0)
    return found


watching = True


def watch():
    before, front = windows(), None
    looks = 0
    while watching:
        now = windows()
        for h in now.keys() - before.keys():
            event('SHOWN', *now[h])
        for h in before.keys() - now.keys():
            event('GONE ', *before[h])
        before = now
        h = u.GetForegroundWindow()
        if h != front:
            front = h
            event('FRONT', *now.get(h, ('no window',)))
        looks += 1
        time.sleep(0.004)
    event('looked', looks, 'times')


pictures = []


def film():
    while watching:
        at = time.time()
        image = ImageGrab.grab()
        image.thumbnail((640, 640))
        pictures.append((at, image))
        time.sleep(max(0, 0.1 - (time.time() - at)))


def send(image, name, quality=70):
    out = io.BytesIO()
    image.convert('RGB').save(out, 'JPEG', quality=quality)
    text = base64.b64encode(out.getvalue()).decode()
    print(f'SHOT {name} {image.size}')
    for i in range(0, len(text), 4000):
        print('B64', name, text[i:i + 4000])
    print(f'END {name}', flush=True)


def look(name, width=1000):
    image = ImageGrab.grab()
    image.thumbnail((width, width))
    send(image, f'{what}-{name}')


def sheet(name, start, end, count=20, columns=5):
    chosen = [(at, image) for at, image in pictures if start <= at <= end]
    step = max(1, len(chosen) / count)
    chosen = [chosen[int(i * step)] for i in range(min(count, len(chosen)))]
    if not chosen:
        return
    cw, ch = chosen[0][1].size
    all_ = Image.new('RGB', (columns * cw, -(-len(chosen) // columns) * ch))
    for n, (at, image) in enumerate(chosen):
        image = image.copy()
        ImageDraw.Draw(image).text((8, ch - 18), f'{at - start:.2f} s', fill='yellow')
        all_.paste(image, (n % columns * cw, n // columns * ch))
    all_.thumbnail((2000, 2000))
    send(all_, f'{what}-{name}', 60)


def copies():
    out = subprocess.run(['tasklist', '/fi', 'imagename eq lgscobra.exe', '/fo', 'csv', '/nh'], capture_output=True, text=True).stdout
    return [int(line.split('","')[1]) for line in out.splitlines() if 'lgscobra.exe' in line]


def install(file):
    done = subprocess.run([file, '/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART'], timeout=180)
    say('installed', os.path.basename(file), done.returncode, os.path.exists(exe))


def sums(folder):
    result = {}
    for at, _, files in os.walk(folder):
        for file in files:
            path = os.path.join(at, file)
            try:
                result[os.path.relpath(path, folder)] = hashlib.sha256(open(path, 'rb').read()).hexdigest()
            except OSError as error:
                say('cannot read', file, error)
    return result


def open_app():
    # As with a double click, so that nothing here is its parent.
    app = App(exe, 'shell')
    for _ in range(100):
        time.sleep(0.2)
        if app.window():
            break
    time.sleep(7)
    app.front(140, 60, 1000, 728)
    return app


# ---- The run
server = http.server.ThreadingHTTPServer(('127.0.0.1', 8099), GitHub)
threading.Thread(target=server.serve_forever, daemon=True).start()
install(os.path.join(setups, FROM + '.exe'))

# Another program behind the app, to see which of the two is in front in the end.
behind = subprocess.Popen([sys.executable, '-c', """
import tkinter
root = tkinter.Tk(); root.title('Another program'); root.geometry('1010x740+0+0'); root.configure(bg='#d8c9a8')
tkinter.Label(root, text='Another program', font=('Segoe UI', 30), bg='#d8c9a8').pack(pady=20); root.mainloop()"""])
time.sleep(3)

app = App(exe, 'dumps')
for _ in range(100):
    time.sleep(0.2)
    if app.window():
        break
time.sleep(8)
app.front(0, 0, 1000, 728)
time.sleep(2)
click(300, 378)
keys('cobra')
key(TAB)
keys('test1234')
time.sleep(0.5)
key(ENTER)
time.sleep(9)
look('who', 700)
key(ENTER)
time.sleep(9)
look('home', 700)
key(ENTER)
time.sleep(3)
app.p.terminate()
time.sleep(2)

file = os.path.join(setups, TO + '.exe')
if TO == 'broken':
    shutil.copy(r'C:\Windows\System32\where.exe', file)
offer['file'] = file
app = open_app()
time.sleep(4)
look('asks')
if what == 'locked':
    # Another program has one of the files open and lets nobody change it.
    target = os.path.join(home, 'data', 'flutter_assets', 'NOTICES.Z')
    holder = subprocess.Popen([sys.executable, '-c', f"""
import ctypes, time
k = ctypes.windll.kernel32
k.CreateFileW.restype = ctypes.c_void_p
print(k.CreateFileW({target!r}, 0x80000000, 1, None, 3, 0, None), flush=True)
time.sleep(600)"""], stdout=subprocess.PIPE, text=True)
    say('held', holder.stdout.readline().strip())
first = app.p.pid
say('process', first, 'window', app.window())
threads = [threading.Thread(target=watch), threading.Thread(target=film)]
for thread in threads:
    thread.start()
time.sleep(1)
pressed = time.time()
event('PRESS "Update now"')
key(ENTER)
closed = came = None
tries = []
while time.time() - pressed < 90:
    time.sleep(0.02)
    if what == 'broken' and time.time() - pressed > 12:
        break
    shown = [e for e in events if 'FLUTTER_RUNNER' in e[1] and e[0] > pressed]
    gone = [at for at, text in shown if text.startswith('GONE')]
    back = [at for at, text in shown if text.startswith('SHOWN')]
    if gone and not closed:
        closed = gone[0]
    if closed and what == 'keys' and not back:
        # Whatever has the keyboard now must not do anything with it.
        key(ENTER)
        key(27)
        key(32)
        time.sleep(0.2)
    if closed and what == 'opened' and not back:
        # Someone who cannot wait.
        tries.append(subprocess.Popen([exe]).pid)
        time.sleep(0.15)
    if closed and back:
        came = back[0]
        time.sleep(7)
        break
watching = False
for thread in threads:
    thread.join()
print('--- everything that showed up or went away, seconds after the press')
for at, text in events:
    print(f'{at - pressed:8.3f}  {text}')
print('---', flush=True)
if closed:
    sheet('press', pressed - 0.2, closed + 0.3, 10)
    sheet('gap', closed - 0.3, (came or closed + 10) + 0.7, 12, 3)
look('end')
now = copies()
h = u.GetForegroundWindow()
pid = w.DWORD()
u.GetWindowThreadProcessId(h, ctypes.byref(pid))
say('first process', first, 'now', now, 'in front', pid.value, 'tries', len(tries))
strange = sorted({text for at, text in events if text.startswith('SHOWN') and at > pressed and 'FLUTTER_RUNNER' not in text})
if what == 'locked':
    say('holder still there', holder.poll() is None)
    holder.kill()
if what == 'opened':
    time.sleep(20)
    say('copies later', copies())
expected = os.path.join(setups, TO)
wrong = None
if os.path.isdir(expected):
    have, want = sums(home), sums(expected)
    wrong = [name for name in want if have.get(name) != want[name]]
    say('files', len(want), 'not as in the new version', wrong[:10])
say(f'RESULT {what}: pressed to closed {closed and round(closed - pressed, 2)} s, closed to back {closed and came and round(came - closed, 2)} s, '
    f'copies {len(now)}, a new one {bool(now) and first not in now}, in front {pid.value in now}, wrong files {wrong and len(wrong)}, other windows {strange}')
updates = os.path.join(os.environ['TEMP'], 'updates')
say('left in', updates, os.listdir(updates) if os.path.isdir(updates) else None, 'setup still running',
    'lgscobra-setup' in subprocess.run(['tasklist'], capture_output=True, text=True).stdout)
behind.terminate()
for one in copies():
    subprocess.run(['taskkill', '/f', '/pid', str(one)], capture_output=True)
