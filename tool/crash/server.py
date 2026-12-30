import json,os,subprocess,time,urllib.request,random,concurrent.futures as cf
import sys
from PIL import Image, ImageDraw
R=sys.argv[1]; B='http://127.0.0.1:8096'
movies=[("The Long Harbour",2025,["Action","Adventure"]),("Paper Lanterns",2024,["Drama","Romance"]),("Night Signal",2025,["Science Fiction","Thriller"]),("Copper Sky",2023,["Action","Science Fiction"]),("The Quiet Orchard",2022,["Drama","Mystery"]),("Red Meridian",2025,["Action","Thriller"]),("Glasshouse",2024,["Horror","Mystery"]),("Winter Atlas",2023,["Adventure","Fantasy"]),("Low Tide",2025,["Comedy","Drama"]),("Second Sun",2024,["Science Fiction","Adventure"]),("Broken Compass",2021,["Action","Comedy"]),("The Cartographer",2025,["Drama","History"]),("Neon River",2024,["Action","Thriller"]),("Small Hours",2023,["Comedy","Romance"])]
shows=[("Harbour Lights",2024,["Drama","Crime"]),("Station Nine",2025,["Science Fiction","Drama"]),("The Understudies",2023,["Comedy","Drama"]),("Cold Archive",2025,["Crime","Mystery"]),("Far Country",2022,["Adventure","Drama"]),("Lamplighters",2024,["Fantasy","Mystery"])]
anime=[("Blue Comet Academy",2025,["Animation","Action"]),("Rain Over Kisaragi",2024,["Animation","Drama"]),("Iron Lotus",2023,["Animation","Action"]),("Moonlit Courier",2025,["Animation","Fantasy"]),("Paper Dragons",2022,["Animation","Adventure"])]
def run(*a): subprocess.run(a,check=True,stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL)
clip=R+'/clip.mp4'
os.makedirs(R,exist_ok=True); open(clip,'wb').write(os.urandom(200000))
def art(d,name,seed):
    r=random.Random(seed); c=lambda:(r.randint(10,60),r.randint(30,110),r.randint(80,200))
    a,b=c(),c()
    for file,size in (('fanart',(1920,1080)),('poster',(600,900))):
        g=Image.linear_gradient('L').resize(size); im=Image.composite(Image.new('RGB',size,a),Image.new('RGB',size,b),g)
        dr=ImageDraw.Draw(im)
        for _ in range(60): x,y=r.randint(0,size[0]),r.randint(0,size[1]); q=r.randint(20,200); dr.ellipse((x,y,x+q,y+q),outline=c(),width=6)
        dr.text((40,size[1]//2),name,fill='white'); im.save(f'{d}/{file}.jpg',quality=88)
def nfo(tag,n,y,g): return f"<{tag}><title>{n}</title><year>{y}</year><plot>{n}: a story made up for testing the page.</plot><rating>7.{len(n)%10}</rating><lockdata>true</lockdata>"+''.join(f'<genre>{x}</genre>' for x in g)+f"</{tag}>"
def movie(m):
    n,y,g=m; d=f'{R}/Movies/{n} ({y})'; os.makedirs(d,exist_ok=True); 
    if not os.path.exists(f'{d}/{n}.mp4'): os.link(clip,f'{d}/{n}.mp4')
    open(f'{d}/movie.nfo','w').write(nfo('movie',n,y,g)); art(d,n,n)
def show(a):
    lib,(n,y,g)=a; d=f'{R}/{lib}/{n} ({y})'; os.makedirs(f'{d}/Season 01',exist_ok=True)
    for e in (1,2,3):
        p=f'{d}/Season 01/{n} S01E0{e}.mp4'
        if not os.path.exists(p): os.link(clip,p)
    open(f'{d}/tvshow.nfo','w').write(nfo('tvshow',n,y,g)); art(d,n,n)
with cf.ThreadPoolExecutor(4) as ex:
    list(ex.map(movie,movies)); list(ex.map(show,[('Shows',s) for s in shows]+[('Anime',s) for s in anime]))
tok=None
def api(m,p,b=None):
    h={'Content-Type':'application/json','Authorization':'MediaBrowser Client="t", Device="t", DeviceId="t", Version="1"'+(f', Token="{tok}"' if tok else '')}
    r=urllib.request.Request(B+p,method=m,headers=h,data=json.dumps(b).encode() if b is not None else None)
    s=urllib.request.urlopen(r,timeout=30).read(); return json.loads(s) if s else None
for i in range(60):
    try: api('GET','/System/Info/Public'); break
    except Exception: time.sleep(1)
for i in range(40):
    try: api('GET','/Startup/User'); break
    except Exception: time.sleep(1)
api('POST','/Startup/Configuration',{"UICulture":"en-US","MetadataCountryCode":"US","PreferredMetadataLanguage":"en"})
api('POST','/Startup/User',{"Name":"cobra","Password":"test1234"}); api('POST','/Startup/RemoteAccess',{"EnableRemoteAccess":True,"EnableAutomaticPortMapping":False}); api('POST','/Startup/Complete')
a=api('POST','/Users/AuthenticateByName',{"Username":"cobra","Pw":"test1234"}); tok=a['AccessToken']; uid=a['User']['Id']
for name,kind in (('Movies','movies'),('Shows','tvshows'),('Anime','tvshows')):
    api('POST',f'/Library/VirtualFolders?name={name}&collectionType={kind}&refreshLibrary=false',{"LibraryOptions":{"PathInfos":[{"Path":os.path.join(R,name)}],"EnableRealtimeMonitor":False}})
api('POST','/Library/Refresh')
for i in range(60):
    c=api('GET','/Items/Counts'); 
    if c['MovieCount']==14 and c['SeriesCount']==11 and c['EpisodeCount']==33: break
    time.sleep(1)
sys.stdout.reconfigure(line_buffering=True)
print(c['MovieCount'],c['SeriesCount'],c['EpisodeCount'])
print(json.dumps(api('GET','/Library/VirtualFolders'))[:1500])
sys.exit(0 if c['MovieCount'] else 1)
