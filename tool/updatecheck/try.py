"""How Setup hands an update over to itself, with a small program in place of the app."""
import os, subprocess, sys, threading, time
sys.path.insert(0, 'tool/updatecheck')
sys.argv = ['check.py', 'setups', 'before']
source = open('tool/updatecheck/check.py', encoding='utf-8').read().split('# ---- The run')[0]
exec(source)
setup = os.path.abspath('setups/try.exe')
seen = set()


def commands():
    while watching:
        out = subprocess.run(['powershell', '-NoProfile', '-Command', "Get-CimInstance Win32_Process | Where-Object Name -like 'try*' | ForEach-Object { \"$($_.ProcessId) < $($_.ParentProcessId) $($_.CommandLine)\" }"],
                             capture_output=True, text=True).stdout
        for line in out.splitlines():
            if line not in seen:
                seen.add(line)
                event('RUNS', line)


subprocess.run([setup, '/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART'], timeout=100)
for how in ('/SILENT', '/VERYSILENT'):
    events.clear()
    seen.clear()
    watching = True
    pressed = time.time()
    threads = [threading.Thread(target=watch), threading.Thread(target=commands)]
    for t in threads:
        t.start()
    time.sleep(1)
    subprocess.Popen([setup, how, '/SUPPRESSMSGBOXES', '/NORESTART', '/CLOSEAPPLICATIONS', '/relaunch=yes', rf'/LOG=C:\{how[1:]}.log'])
    time.sleep(2.5)
    look(f'try-{how[1:]}', 800)
    key(ENTER)
    key(27)
    time.sleep(9)
    watching = False
    for t in threads:
        t.join()
    print('=====', how)
    for at, text in events:
        print(f'{at - pressed:8.3f}  {text}')
    print(open(rf'C:\{how[1:]}.log', encoding='utf-8-sig').read()[:3000])
    subprocess.run(['taskkill', '/f', '/im', 'lgscobra.exe'], capture_output=True)
if os.path.exists(r'C:\handed.log'):
    print('===== the second one')
    print(open(r'C:\handed.log', encoding='utf-8-sig').read()[:3000])
