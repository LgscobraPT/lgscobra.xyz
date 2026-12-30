"""media.py ffmpeg folder: a film of ten minutes with its own time written on it, and a series of it."""
import os, subprocess, sys, time
ffmpeg, root = sys.argv[1], sys.argv[2]
film = os.path.join(root, 'film.mkv')
trailer = r'C:\trailer.mp4'
source = ['-stream_loop', '-1', '-i', trailer] if os.path.exists(trailer) else ['-f', 'lavfi', '-i', 'testsrc2=s=1920x1080:r=24']
# Small, because there is no graphics card on the computer that shows it.
text = (r"crop=iw:trunc(iw/2.35/2)*2,scale=960:-2,drawtext=fontfile='C\:/Windows/Fonts/arialbd.ttf':text='%{pts\:gmtime\:0\:%M\\\:%S}'"
        ":x=30:y=25:fontsize=45:fontcolor=white:borderw=3:bordercolor=black")
# The app takes a chapter with this name for an intro, and offers to skip it.
chapters = os.path.join(root, 'chapters.txt')
with open(chapters, 'w') as out:
    out.write(';FFMETADATA1\n' + ''.join(f'[CHAPTER]\nTIMEBASE=1/1\nSTART={a}\nEND={b}\ntitle={name}\n' for a, b, name in
                                         [(0, 700, 'Before'), (700, 820, 'Intro'), (820, 1200, 'The road')]))
start = time.time()
done = subprocess.run([ffmpeg, '-v', 'error', '-y', *source, '-i', chapters, '-map', '0:v:0', '-map_chapters', '1', '-an', '-vf', text, '-r', '24', '-t', '1200',
                       '-c:v', 'libx264', '-preset', 'ultrafast', '-crf', '24', '-pix_fmt', 'yuv420p',
                       '-g', '144', '-keyint_min', '144', '-sc_threshold', '0', film])
print('film', done.returncode, os.path.getsize(film) if os.path.exists(film) else None, f'{time.time() - start:.0f} s', flush=True)
if done.returncode:
    sys.exit(1)


def put(path):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    os.link(film, path)


def nfo(path, tag, title, more=''):
    cast = ''.join(f'<actor><name>{name}</name><role>{role}</role><type>Actor</type></actor>' for name, role in
                   [('Marta Lindqvist', 'Sintel'), ('Henrik Vale', 'The shaman'), ('Yuki Tanabe', 'The merchant'), ('Idris Kane', 'The guard')])
    with open(path, 'w', encoding='utf-8') as out:
        out.write(f'<{tag}><title>{title}</title><year>2024</year><plot>Made up for a test.</plot><lockdata>true</lockdata>{more}{cast}</{tag}>')


put(rf'{root}\Movies\The Long Road (2024)\The Long Road (2024).mkv')
nfo(rf'{root}\Movies\The Long Road (2024)\The Long Road (2024).nfo', 'movie', 'The Long Road')
show = rf'{root}\Shows\High Pass (2024)'
for number, title in enumerate(['Snow', 'The Bazaar', 'Scales', 'Embers', 'Home'], 1):
    base = rf'{show}\Season 01\High Pass S01E0{number}'
    put(base + '.mkv')
    nfo(base + '.nfo', 'episodedetails', title, f'<season>1</season><episode>{number}</episode>')
nfo(rf'{show}\tvshow.nfo', 'tvshow', 'High Pass')
