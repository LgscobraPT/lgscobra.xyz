#!/usr/bin/env bash
# Temporary. $1: folder of the shows. Needs $TOKEN.
set -u
say() { echo "::notice title=android::$*"; }
pkg=xyz.lgscobra.app
scan() { curl -s -X POST -H "X-Emby-Token: $TOKEN" http://127.0.0.1:8096/Library/Refresh; }
notes() { adb shell dumpsys notification --noredact | grep -E "android.title=|android.text=" | sort -u | tr '\n' ' '; }
adb install -r app.apk; adb shell pm grant $pkg android.permission.POST_NOTIFICATIONS
adb logcat -c
round() { # name, episode, kill?
  adb shell am start -W -n "$(adb shell cmd package resolve-activity --brief $pkg | tail -1)" >/dev/null
  for i in $(seq 40); do adb logcat -d | grep -q "SMOKE \(planned\|FAILED\)" && break; sleep 2; done
  say "$1: $(adb logcat -d | grep SMOKE | tail -1)"
  cp smoke-episode.mkv "$2"; scan
  adb shell input keyevent HOME; sleep 4
  if [ "$3" = kill ]; then adb shell am kill $pkg; fi
  sleep 2; say "$1: process before the check: '$(adb shell pidof $pkg)'"
  for i in $(seq 40); do notes | grep -q "New episode\|new episode" && break; sleep 5; done
  say "$1: notifications: $(notes)"
  say "$1: worker: $(adb logcat -d | grep -E "WM-WorkerWrapper|WM-Processor|Episode check|FATAL|AndroidRuntime|E/flutter|E flutter" | tail -8 | tr '\n' '|')"
  adb shell cmd statusbar expand-notifications; sleep 3
  adb shell uiautomator dump /sdcard/ui.xml >/dev/null; adb pull /sdcard/ui.xml ui.xml >/dev/null
  xy=$(python3 -c "
import re
m=re.search(r'text=\"Dark\"[^>]*bounds=\"\[(\d+),(\d+)\]\[(\d+),(\d+)\]\"',open('ui.xml').read())
print((int(m[1])+int(m[3]))//2,(int(m[2])+int(m[4]))//2) if m else print('none')")
  say "$1: notification at $xy"
  [ "$xy" = none ] || adb shell input tap $xy
  sleep 12
  say "$1: after the press: $(adb shell dumpsys activity activities | grep -E 'topResumedActivity|dat=lgscobra' | sort -u | tr '\n' ' ') $(adb shell dumpsys activity activities | grep -o 'Intent {[^}]*lgscobra:[^}]*}' | sort -u | head -3 | tr '\n' ' ')"
  say "$1: left in the tray: $(notes)"
  adb logcat -c
}
round closed "$1/Dark (2017)/Season 01/Dark (2017) S01E03.mkv" kill
adb shell am force-stop $pkg
round behind "$1/Dark (2017)/Season 01/Dark (2017) S01E04.mkv" keep
exit 0
