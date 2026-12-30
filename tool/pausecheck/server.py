"""server.py folder: sets the new server up and writes down what the check needs to know."""
import json, os, sys, time, urllib.request
root = sys.argv[1]
base = 'http://127.0.0.1:8096'
token = None
sys.stdout.reconfigure(line_buffering=True)


def api(method, path, body=None):
    headers = {'Content-Type': 'application/json',
               'Authorization': 'MediaBrowser Client="t", Device="t", DeviceId="t", Version="1"' + (f', Token="{token}"' if token else '')}
    request = urllib.request.Request(base + path, method=method, headers=headers,
                                     data=json.dumps(body).encode() if body is not None else None)
    answer = urllib.request.urlopen(request, timeout=30).read()
    return json.loads(answer) if answer else None


for path in ('/System/Info/Public', '/Startup/User'):
    for _ in range(90):
        try:
            api('GET', path)
            break
        except Exception:
            time.sleep(1)
api('POST', '/Startup/Configuration', {'UICulture': 'en-US', 'MetadataCountryCode': 'US', 'PreferredMetadataLanguage': 'en'})
api('POST', '/Startup/User', {'Name': 'cobra', 'Password': 'test1234'})
api('POST', '/Startup/RemoteAccess', {'EnableRemoteAccess': True, 'EnableAutomaticPortMapping': False})
api('POST', '/Startup/Complete')
signed = api('POST', '/Users/AuthenticateByName', {'Username': 'cobra', 'Pw': 'test1234'})
token, user = signed['AccessToken'], signed['User']['Id']
for name, kind in (('Movies', 'movies'), ('Shows', 'tvshows')):
    api('POST', f'/Library/VirtualFolders?name={name}&collectionType={kind}&refreshLibrary=false',
        {'LibraryOptions': {'PathInfos': [{'Path': os.path.join(root, name)}], 'EnableRealtimeMonitor': False,
                            'EnableTrickplayImageExtraction': True, 'ExtractTrickplayImagesDuringLibraryScan': True,
                            'EnableChapterImageExtraction': False}})
api('POST', '/Library/Refresh')
items = []
for _ in range(120):
    found = api('GET', f'/Users/{user}/Items?Recursive=true&IncludeItemTypes=Movie,Episode&Fields=MediaSources')['Items']
    items = [item for item in found if item.get('RunTimeTicks')]
    if len(items) >= 6:
        break
    time.sleep(1)
print('titles', [(item['Type'], item['Name'], item['RunTimeTicks'] / 1e7) for item in items])
# The pictures for the timeline.
began = time.time()
while time.time() - began < 600:
    found = api('GET', f'/Users/{user}/Items?Recursive=true&IncludeItemTypes=Movie,Episode&Fields=Trickplay')['Items']
    ready = [item['Name'] for item in found if item.get('Trickplay')]
    if len(ready) == len(found):
        break
    time.sleep(3)
print('pictures for the timeline', ready, f'{time.time() - began:.0f} s', [item.get('Trickplay') for item in found][:1])
ids = {item['Name']: item['Id'] for item in items}
json.dump({'server': api('GET', '/System/Info/Public')['Id'], 'user': user, 'token': token, 'ids': ids}, open('ids.json', 'w'))
sys.exit(0 if len(items) >= 6 else 1)
