"""Temporary: presses the language button of the installed app many times and reports a crash."""
import base64, ctypes, ctypes.wintypes as w, io, subprocess, sys, time
from PIL import ImageGrab

u = ctypes.windll.user32
k = ctypes.windll.kernel32
u.SetProcessDPIAware()


def say(*a):
    print(time.strftime('%H:%M:%S'), *a, flush=True)


def shot(name, width=900):
    im = ImageGrab.grab()
    im.thumbnail((width, width))
    b = io.BytesIO()
    im.convert('RGB').save(b, 'JPEG', quality=55)
    s = base64.b64encode(b.getvalue()).decode()
    print(f'SHOT {name} {im.size}')
    for i in range(0, len(s), 4000):
        print('B64', name, s[i:i + 4000])
    print(f'END {name}', flush=True)


def click(x, y):
    u.SetCursorPos(int(x), int(y))
    time.sleep(0.05)
    u.mouse_event(2, 0, 0, 0, 0)
    time.sleep(0.03)
    u.mouse_event(4, 0, 0, 0, 0)


def keys(text):
    for c in text:
        v = u.VkKeyScanW(ord(c))
        if v >> 8 & 1:
            u.keybd_event(0x10, 0, 0, 0)
        u.keybd_event(v & 255, 0, 0, 0)
        u.keybd_event(v & 255, 0, 2, 0)
        if v >> 8 & 1:
            u.keybd_event(0x10, 0, 2, 0)
        time.sleep(0.04)


def key(vk):
    u.keybd_event(vk, 0, 0, 0)
    u.keybd_event(vk, 0, 2, 0)


class App:
    def __init__(self, exe):
        import os
        self.out = open('app-output.txt', 'ab')
        self.p = subprocess.Popen([exe], cwd=os.path.dirname(exe), stdout=self.out, stderr=self.out, creationflags=0x04000000)
        self.h = None

    def window(self):
        found = []

        @ctypes.WINFUNCTYPE(ctypes.c_bool, w.HWND, w.LPARAM)
        def each(h, _):
            pid = w.DWORD()
            u.GetWindowThreadProcessId(h, ctypes.byref(pid))
            if pid.value == self.p.pid and u.IsWindowVisible(h):
                r = w.RECT()
                u.GetWindowRect(h, ctypes.byref(r))
                if r.right - r.left > 300:
                    found.append((h, r.left, r.top, r.right, r.bottom))
            return True

        u.EnumWindows(each, 0)
        return found[0] if found else None

    def front(self, x, y, width, height):
        win = self.window()
        say('window', win)
        if win:
            u.SetForegroundWindow(win[0])
            u.MoveWindow(win[0], x, y, width, height, True)

    def code(self):
        c = self.p.poll()
        return None if c is None else hex(c & 0xFFFFFFFF)

    def hung(self):
        win = self.window()
        return bool(win and u.IsHungAppWindow(win[0]))


def press_many(app, x, y, gaps, what):
    """Presses at window position x, y with these pauses. True if the app lived."""
    for n, gap in enumerate(gaps, 1):
        win = app.window()
        if win is None or app.code() is not None:
            say(f'{what}: GONE after press {n - 1}, exit code', app.code())
            return False
        click(win[1] + x, win[2] + y)
        time.sleep(gap)
        if app.code() is not None:
            say(f'{what}: CRASHED at press {n}, gap {gap}, exit code', app.code())
            return False
        if app.hung():
            say(f'{what}: HUNG at press {n}, gap {gap}')
            shot('hung')
            return False
    say(f'{what}: alive after {len(gaps)} presses')
    return True


def output():
    print('--- app output')
    print(open('app-output.txt', 'rb').read().decode('utf-8', 'replace')[-6000:], flush=True)
