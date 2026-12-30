#!/usr/bin/env python3
"""Draw the badges as enamel pins: cells of flat colour between lines of polished metal.

Writes one 200x200 SVG per badge to assets/badges/, named after the id of its `BadgeKind`. All are
committed. A new badge is one more `pin(...)` below: its outline, the coloured cells, what is drawn on
top of them, and the light on the enamel. Rare badges are gold, the others steel.

    python3 scripts/codegen/draw_badges.py
"""

import math
from pathlib import Path

GOLD = ['#FFF4D2', '#E8BD5E', '#9C6B22', '#FFE7A6', '#B98634']
STEEL = ['#FFFFFF', '#BAC4D0', '#66717F', '#EDF2F7', '#8893A1']
NAVY, BLUE, SKY = '#101B33', '#2563D9', '#7DB4F5'
CREAM, WHITE = '#F6EBD9', '#FFFDF8'
RED, YELLOW, ORANGE = '#D9412F', '#F6B93B', '#EE7F2F'
GREEN, TEAL, PINK, BROWN, INK = '#3C9C5F', '#14857F', '#F28BA0', '#7A4626', '#14161C'

pins = {}

def pin(name, metal, outline, cells, extra='', gloss=()):
    pins[name] = (metal, outline, cells, extra, gloss)

def rot(x, y, a, cx, cy):
    a = math.radians(a)
    return cx + (x-cx)*math.cos(a) - (y-cy)*math.sin(a), cy + (x-cx)*math.sin(a) + (y-cy)*math.cos(a)

def circle(cx, cy, r, ry=None):
    ry = ry or r
    return f'M{cx-r:g} {cy:g}a{r:g} {ry:g} 0 1 0 {2*r:g} 0a{r:g} {ry:g} 0 1 0 {-2*r:g} 0Z'

def rrect(x, y, w, h, r, a=0, c=None):
    c = c or (x+w/2, y+h/2)
    k = r*0.4477
    pts = [('M', [(x+r, y)]), ('L', [(x+w-r, y)]), ('C', [(x+w-k, y), (x+w, y+k), (x+w, y+r)]),
           ('L', [(x+w, y+h-r)]), ('C', [(x+w, y+h-k), (x+w-k, y+h), (x+w-r, y+h)]),
           ('L', [(x+r, y+h)]), ('C', [(x+k, y+h), (x, y+h-k), (x, y+h-r)]),
           ('L', [(x, y+r)]), ('C', [(x, y+k), (x+k, y), (x+r, y)])]
    return poly(pts, a, c)

def poly(pts, a=0, c=(100, 100)):
    out = ''
    for op, ps in pts:
        out += op + ' '.join('%.1f %.1f' % rot(px, py, a, *c) for px, py in ps)
    return out + 'Z'

def dot(cx, cy, r, fill=INK, ry=None):
    return f'<path d="{circle(cx, cy, r, ry)}" fill="{fill}"/>'

def line(d, w=5, color=INK):
    return f'<path d="{d}" fill="none" stroke="{color}" stroke-width="{w}" stroke-linecap="round" stroke-linejoin="round"/>'

def metal(d, w=4):
    return f'<path d="{d}" fill="none" stroke="url(#m)" stroke-width="{w}" stroke-linecap="round" stroke-linejoin="round"/>'

def eye(cx, cy, r=5):
    return dot(cx, cy, r) + dot(cx - r*0.3, cy - r*0.35, r*0.34, '#FFFFFF')

def star(cx, cy, r, inner=0.42, n=5):
    p = []
    for i in range(2*n):
        q = r if i % 2 == 0 else r*inner
        a = math.pi*i/n - math.pi/2
        p.append((cx+q*math.cos(a), cy+q*math.sin(a)))
    return poly([('M', [p[0]])] + [('L', [x]) for x in p[1:]])


# yes-or-no: two cards of the pile, one turned down and one asked for
back = rrect(38, 34, 78, 116, 13, -13, (77, 92))
front = rrect(84, 46, 78, 116, 13, 10, (123, 104))
def on(points, a, c): return ' '.join(('M' if i == 0 else 'L') + '%.1f %.1f' % rot(x, y, a, *c) for i, (x, y) in enumerate(points))
pin('yes-or-no', 'gold', [back, front],
    [(back, RED), (front, BLUE)],
    line(on([(50, 56), (72, 80)], -13, (77, 92)), 10, WHITE) + line(on([(72, 56), (50, 80)], -13, (77, 92)), 10, WHITE)
    + line(on([(102, 104), (118, 122), (146, 84)], 10, (123, 104)), 12, WHITE),
    [(rrect(91, 53, 64, 30, 8, 10, (123, 104)), .16)])

# season-in-a-day: an alarm clock that should have gone to bed
bellL, bellR = circle(54, 56, 22), circle(146, 56, 22)
face = circle(100, 108, 62)
legs = [rrect(50, 150, 18, 30, 8, 30), rrect(132, 150, 18, 30, 8, -30)]
pin('season-in-a-day', 'gold', legs + [bellL, bellR, rrect(92, 28, 16, 24, 7), face],
    [(legs[0], NAVY), (legs[1], NAVY), (bellL, RED), (bellR, RED), (rrect(92, 28, 16, 24, 7), YELLOW), (face, RED), (circle(100, 108, 48), WHITE)],
    dot(80, 104, 11, '#FFFFFF') + dot(120, 104, 11, '#FFFFFF')
    + dot(80, 108, 6) + dot(120, 108, 6)
    + f'<path d="M66 104a14 14 0 0 1 28 0Z" fill="{SKY}"/><path d="M106 104a14 14 0 0 1 28 0Z" fill="{SKY}"/>'
    + line('M66 104h28M106 104h28', 4) + line('M71 121q9 5 18 0M111 121q9 5 18 0', 3, '#B9A98F')
    + line('M90 136q10 -8 20 0', 4.5)
    + line('M100 66v6M100 144v6M58 108h5M137 108h5', 3.5),
    [('M52 84a54 54 0 0 1 60 -30a54 54 0 0 0 -52 44Z', .28)])

# triple-bill: three tickets
def ticket(a, cx=100, cy=172, w=58, h=112, top=36):
    x = 100 - w/2; r = 9; n = 9; y = top; m = top + h*0.70
    p = [('M', [(x+r, y)]), ('L', [(x+w-r, y)]), ('C', [(x+w-3, y), (x+w, y+3), (x+w, y+r)]), ('L', [(x+w, m-n)]),
         ('C', [(x+w-n*1.3, m-n), (x+w-n*1.3, m+n), (x+w, m+n)]), ('L', [(x+w, y+h-r)]), ('C', [(x+w, y+h-3), (x+w-3, y+h), (x+w-r, y+h)]),
         ('L', [(x+r, y+h)]), ('C', [(x+3, y+h), (x, y+h-3), (x, y+h-r)]), ('L', [(x, m+n)]),
         ('C', [(x+n*1.3, m+n), (x+n*1.3, m-n), (x, m-n)]), ('L', [(x, y+r)]), ('C', [(x, y+3), (x+3, y), (x+r, y)])]
    return poly(p, a, (cx, cy))
t1, t2, t3 = ticket(-30), ticket(30), ticket(0, top=30, h=126)
pin('triple-bill', 'steel', [t1, t2, t3], [(t1, TEAL), (t2, YELLOW), (t3, RED)],
    f'<path d="{star(100, 76, 20)}" fill="{WHITE}"/>' + line('M84 118h32', 3, '#FFFFFF').replace('/>', ' stroke-dasharray="1 7"/>')
    + line('M88 136h24', 5, WHITE),
    [('M77 40q0 -4 5 -4h36q5 0 5 4v12q-22 10 -46 6Z', .18)])

# night-owl
moon = circle(100, 100, 78)
owl = 'M56 58C52 44 56 34 60 32C68 34 76 40 82 46C94 43 106 43 118 46C124 40 132 34 140 32C144 34 148 44 144 58C154 76 156 104 150 126C144 152 124 168 100 168C76 168 56 152 50 126C44 104 46 76 56 58Z'
pin('night-owl', 'steel', [moon, owl], [(moon, YELLOW), (owl, NAVY),
    ('M72 116C76 104 124 104 128 116C132 138 122 158 100 158C78 158 68 138 72 116Z', SKY),
    (circle(78, 82, 23), WHITE), (circle(122, 82, 23), WHITE), ('M92 98L108 98L100 114Z', ORANGE)],
    dot(80, 84, 13) + dot(120, 84, 13) + dot(75, 78, 4.5, '#FFFFFF') + dot(115, 78, 4.5, '#FFFFFF')
    + metal('M84 126q5 6 10 0M106 126q5 6 10 0M90 140q5 6 10 0q5 6 10 0', 3)
    + metal('M50 100q10 24 6 44M150 100q-10 24 -6 44', 3.5),
    [('M34 66a74 74 0 0 1 30 -32q-14 18 -14 42Z', .4)])

# early-bird: a fried egg in a good mood
egg = 'M62 40C84 18 108 34 124 30C150 24 176 48 172 76C170 94 184 106 176 130C168 156 142 152 126 164C104 180 78 176 66 160C54 146 28 146 24 118C20 94 40 88 42 72C44 58 52 50 62 40Z'
pin('early-bird', 'steel', [egg], [(egg, WHITE), (circle(100, 98, 42), YELLOW)],
    f'<path d="M30 118C34 142 58 140 70 156C82 170 104 170 122 158C140 146 160 148 168 130C160 140 142 138 124 148C104 160 86 158 74 146C60 134 40 136 30 118Z" fill="#DDD3C4"/>'
    + eye(86, 94, 6) + eye(114, 94, 6) + line('M86 108q14 15 28 0', 5) + dot(76, 106, 5, '#F2893B') + dot(124, 106, 5, '#F2893B'),
    [('M70 82a34 34 0 0 1 28 -18q8 2 0 6a34 34 0 0 0 -22 16q-6 4 -6 -4Z', .75)])

# lights-on: the ghost is the one who is scared
ghost = 'M100 22C62 22 46 52 46 88L42 158C42 170 54 172 60 162C66 152 76 152 80 162C86 174 98 174 102 162C106 152 116 152 122 162C128 172 138 172 142 160C146 150 158 152 160 144L154 88C154 52 138 22 100 22Z'
lamp = 'M136 92L176 92L186 126L126 126Z'
pin('lights-on', 'steel', [ghost, lamp, rrect(150, 126, 12, 40, 5), rrect(136, 160, 40, 14, 7)],
    [(ghost, WHITE), (rrect(150, 126, 12, 40, 5), NAVY), (rrect(136, 160, 40, 14, 7), NAVY), (lamp, YELLOW)],
    dot(80, 74, 11, INK, 15) + dot(112, 74, 11, INK, 15) + dot(77, 68, 4, '#FFFFFF') + dot(109, 68, 4, '#FFFFFF')
    + dot(96, 106, 9, RED, 12) + line('M66 50q8 -8 16 -5M126 50q-8 -8 -16 -5', 4)
    + metal('M136 112q-12 6 -14 -4', 4) + dot(62, 94, 6, PINK) + dot(126, 92, 5, PINK),
    [('M58 78C60 50 74 36 90 32q8 0 2 5C76 44 68 58 66 78q-4 8 -8 0Z', .6)])

# iron-bladder: a very large drink, holding on
cup = 'M46 70L154 70L140 168Q138 180 126 180L74 180Q62 180 60 168Z'
lid = rrect(36, 52, 128, 22, 10)
straw = 'M104 56L116 14Q118 8 124 8L152 8Q158 8 158 13Q158 18 152 18L126 18L115 56Z'
pin('iron-bladder', 'gold', [straw, cup, lid], [(straw, YELLOW), (cup, RED), (lid, WHITE),
    ('M50 98L150 98L143 148L57 148Z', WHITE)],
    line('M70 110l13 6l-13 6M130 110l-13 6l13 6', 5) + line('M84 136q4 -7 8 0t8 0t8 0t8 0', 4.5)
    + f'<path d="M152 84q12 16 0 22q-12 -6 0 -22Z" fill="{SKY}"/>',
    [('M54 78L72 78L82 172Q72 174 69 166Z', .22), ('M44 57h70q4 3 0 5h-70q-4 -2 0 -5Z', .7)])

# older-than-tv
tv = rrect(24, 60, 152, 104, 20)
pin('older-than-tv', 'steel', ['M94 62L58 22L64 17L104 60Z', 'M98 62L140 18L146 23L108 64Z', circle(60, 19, 6), circle(143, 19, 6),
    'M50 160L62 160L54 182L44 182Z', 'M138 160L150 160L156 182L146 182Z', tv],
    [('M50 160L62 160L54 182L44 182Z', BROWN), ('M138 160L150 160L156 182L146 182Z', BROWN), (circle(60, 19, 6), RED), (circle(143, 19, 6), RED),
     (tv, BROWN), (rrect(38, 74, 96, 76, 18), '#BFD3D6'), (circle(155, 90, 9), YELLOW), (circle(155, 116, 9), YELLOW)],
    metal('M147 138h16M147 146h16', 3.5)
    + eye(70, 100, 6) + eye(102, 100, 6)
    + f'<path d="M86 118C78 110 62 116 56 126C66 132 80 130 86 124C92 130 106 132 116 126C110 116 94 110 86 118Z" fill="{INK}"/>'
    + line('M78 138q8 5 16 0', 4) + line('M62 88q8 -6 14 -2M96 86q8 -4 14 2', 3.5),
    [('M46 92Q46 82 56 82L86 82L58 140Q46 138 46 126Z', .35)])

# now-what: nothing left but the desert
sun = circle(100, 94, 74)
cactus = 'M84 164L84 128L70 128C52 128 46 116 46 104L46 86C46 74 64 74 64 86L64 102C64 108 68 110 72 110L84 110L84 50C84 30 118 30 118 50L118 96L128 96C134 96 136 92 136 88L136 72C136 60 154 60 154 72L154 92C154 106 146 114 132 114L118 114L118 164Z'
sand = 'M22 158C44 144 70 152 92 152C120 152 148 140 178 156C182 172 170 178 156 178L44 178C28 178 18 172 22 158Z'
pin('now-what', 'gold', [sun, cactus, sand], [(sun, ORANGE), (cactus, GREEN), (sand, CREAM)],
    eye(93, 66, 5) + eye(110, 66, 5) + line('M95 84q7 -7 14 0', 4)
    + metal('M96 120v18M107 128v14M96 100v6M55 90v8M145 76v8', 3) + dot(94, 40, 4, PINK) + dot(101, 34, 6, PINK) + dot(108, 40, 4, PINK)
    + line('M52 166h20M88 170h12M124 165h26', 4, '#CDB58F'),
    [('M36 62a70 70 0 0 1 36 -34q-16 18 -20 36q-10 10 -16 -2Z', .3)])

# popcorn-for-dinner
corn = 'M46 82C30 80 26 58 42 52C38 34 60 26 70 38C76 20 104 18 110 34C122 20 144 28 142 46C162 42 172 66 156 78C152 84 148 84 144 84L56 84Z'
box = 'M42 80L158 80L144 172Q143 180 135 180L65 180Q57 180 56 172Z'
pin('popcorn-for-dinner', 'gold', [corn, box], [(corn, '#FFE9A8'), (box, RED),
    ('M66 80L86 80L90 180L76 180Z', WHITE), ('M114 80L134 80L124 180L110 180Z', WHITE)],
    metal('M42 52q10 -4 16 4M70 38q8 4 6 14M110 34q-8 6 -6 14M142 46q-10 0 -14 8M58 72q6 -10 16 -6q4 -12 18 -8q10 -8 18 2q14 -6 20 6q8 0 10 8', 3.5)
    + f'<path d="{circle(100, 128, 27)}" fill="{WHITE}" stroke="url(#m)" stroke-width="4"/>'
    + eye(91, 122, 5) + eye(109, 122, 5) + f'<path d="M88 132h24q-2 14 -12 14t-12 -14Z" fill="{INK}"/><path d="M94 142q6 -6 12 0q-2 4 -6 4t-6 -4Z" fill="{RED}"/>',
    [('M50 88L62 88L74 174Q66 176 64 168Z', .22)])

# finish-it-tomorrow: half a doughnut
ring = 'M118 24C76 14 26 46 26 100C26 142 58 176 100 176C142 176 174 142 174 100C174 94 173 88 172 84C160 90 148 84 148 72C134 74 124 64 128 52C116 46 112 34 118 24Z'
icing = 'M112 38C78 34 40 58 40 98C40 112 48 112 54 122C60 134 66 128 74 138C84 150 92 142 102 146C116 152 122 140 132 136C144 132 146 122 154 114C160 106 160 102 160 98C146 98 138 90 137 82C124 80 116 70 116 60C108 54 108 46 112 38Z'
hole = circle(96, 100, 19)
sprinkles = ''.join(line(d, 6, c) for d, c in [('M66 74l8 -6', SKY), ('M58 100l2 10', YELLOW), ('M92 58l9 3', WHITE), ('M124 96l6 8', SKY), ('M118 124l9 -4', YELLOW), ('M78 124l8 5', WHITE), ('M104 132l4 -1', SKY), ('M118 80l4 4', WHITE)])
pin('finish-it-tomorrow', 'steel', [ring], [(ring, '#D99A55'), (icing, PINK), (hole, NAVY)], sprinkles,
    [('M50 84C54 64 74 48 96 48q8 2 0 6C78 56 64 68 58 84q-6 8 -8 0Z', .5)])

# the-usual: an espresso, no need to ask
saucer = 'M22 150C22 142 178 142 178 150C178 168 146 178 100 178C54 178 22 168 22 150Z'
mug = 'M44 74L142 74L136 126C134 146 122 156 104 156L82 156C64 156 52 146 50 126Z'
handle = 'M138 84C166 78 176 96 168 112C162 124 148 130 134 128L136 114C144 114 152 110 154 104C156 96 150 94 137 98Z'
pin('the-usual', 'steel', [saucer, handle, mug, 'M70 58C60 46 78 40 70 24L78 24C88 40 70 46 80 58Z', 'M106 58C96 46 114 40 106 24L114 24C124 40 106 46 116 58Z'],
    [(saucer, BLUE), (handle, WHITE), (mug, WHITE), ('M44 74L142 74L140.5 88L45.500 88Z', BROWN)],
    eye(78, 110, 6) + line('M100 110q7 -6 14 0', 5) + line('M82 126q13 12 26 0', 5) + dot(66, 122, 6, PINK) + dot(122, 122, 6, PINK)
    + line('M40 160q60 12 120 0', 4, SKY))

# eats-anything: three flavours that do not go together
cone = 'M58 112L142 112L104 184Q100 190 96 184Z'
s1, s2, s3 = circle(68, 90, 32), circle(132, 90, 32), circle(100, 54, 34)
pin('eats-anything', 'steel', [cone, s1, s2, s3, circle(112, 16, 9)], [(cone, '#E0A050'), (s1, PINK), (s2, TEAL), (s3, CREAM), (circle(112, 16, 9), RED)],
    metal('M72 116L112 168M92 116L120 152M128 116L88 168M108 116L80 152', 3)
    + eye(89, 54, 5) + eye(111, 54, 5) + line('M88 66q12 10 24 0', 4.5) + f'<path d="M98 71q8 14 14 -3Z" fill="{RED}"/>'
    + line('M50 84l5 -5M60 102l6 2M76 82l4 5', 4, WHITE) + line('M122 82l5 4M142 78l-3 6M136 102l6 -3', 4, '#8FE0C8'),
    [('M74 44a28 28 0 0 1 20 -18q7 1 0 6a26 26 0 0 0 -14 14q-5 5 -6 -2Z', .8)])

# in-good-company: glasses for two
frame = 'M20 62C20 54 26 50 34 50L166 50C174 50 180 54 180 62L176 122C175 134 168 140 158 140L130 140C116 140 114 124 108 112C104 104 96 104 92 112C86 124 84 140 70 140L42 140C32 140 25 134 24 122Z'
pin('in-good-company', 'steel', [frame], [(frame, WHITE), ('M36 66L88 66L82 104C78 118 76 126 66 126L46 126C40 126 38 122 38 116Z', RED), ('M112 66L164 66L162 116C162 122 160 126 154 126L134 126C124 126 122 118 118 104Z', '#2BA6C9')],
    dot(60, 94, 12, '#FFFFFF') + dot(140, 94, 12, '#FFFFFF') + dot(65, 95, 6.5) + dot(135, 95, 6.5)
    + line('M48 78q10 -7 22 -2M130 76q12 -5 22 2', 4),
    [('M42 70L56 70L48 120Q43 118 42 112Z', .3), ('M118 70L132 70L128 112Q122 104 120 92Z', .3)])

# like-sardines
tin = rrect(22, 62, 156, 112, 30)
def fish(x):
    return f'M{x-19} 158L{x-19} 104C{x-19} 82 {x-8} 70 {x} 64C{x+8} 70 {x+19} 82 {x+19} 104L{x+19} 158Z'
lidroll = rrect(28, 30, 144, 26, 13)
pin('like-sardines', 'gold', [tin, lidroll, rrect(160, 22, 14, 42, 6)], [(tin, RED), (lidroll, YELLOW), (rrect(160, 22, 14, 42, 6), NAVY), (rrect(34, 74, 132, 88, 20), NAVY),
    (fish(60), SKY), (fish(100), '#C3D7EC'), (fish(140), SKY)],
    ''.join(dot(x-7, 102, 7, '#FFFFFF') + dot(x+7, 102, 7, '#FFFFFF') + dot(x-7+o, 103, 3.6) + dot(x+7+o, 103, 3.6) for x, o in ((60, 3), (100, 0), (140, -3)))
    + line('M54 122h12', 4) + dot(100, 122, 5) + line('M134 124q6 -6 12 0', 4)
    + metal('M50 138q5 6 10 0q5 6 10 0M90 138q5 6 10 0q5 6 10 0M130 138q5 6 10 0q5 6 10 0', 3)
    + line('M44 43h98', 4, '#B9791E'),
    [('M30 92Q32 72 50 69L70 69Q42 76 38 104L32 104Z', .4)])

# told-you-so
horn = 'M34 88L128 38Q140 32 140 46L140 142Q140 156 128 150L34 112Q26 108 26 100Q26 92 34 88Z'
grip = 'M56 116L84 128L92 162Q93 172 84 172L76 172Q68 172 66 164Z'
waves = [rrect(154, 88, 28, 12, 6), rrect(150, 52, 28, 12, 6, -34), rrect(150, 124, 28, 12, 6, 34)]
pin('told-you-so', 'steel', [grip, horn] + waves, [(grip, NAVY), (horn, BLUE), ('M112 47L128 38Q140 32 140 46L140 142Q140 156 128 150L112 143Z', WHITE), (waves[0], YELLOW), (waves[1], YELLOW), (waves[2], YELLOW)],
    eye(64, 92, 5) + eye(88, 86, 5) + line('M66 106q14 10 28 -4', 5) + line('M56 80l12 -2M80 76l12 -7', 4),
    [('M118 52L128 47Q134 45 134 52L134 70L118 78Z', .7)])

# make-a-wish
smoke = 'M62 74C44 66 48 40 70 40C74 22 104 16 116 32C136 26 150 44 140 58C132 70 112 66 104 72C96 78 84 84 62 74Z'
lampb = 'M20 98C34 92 44 104 58 106C66 98 84 96 100 96C122 96 138 104 146 112C164 100 184 108 178 126C174 140 158 144 144 142C134 156 122 160 110 162L118 172Q122 180 112 180L78 180Q68 180 72 172L80 162C54 158 48 136 38 120C32 112 22 110 20 98Z'
knob = circle(100, 92, 10)
pin('make-a-wish', 'gold', [smoke, knob, lampb], [(smoke, SKY), (knob, RED), (lampb, YELLOW), ('M150 122C158 114 168 116 166 124C164 132 154 132 148 132Z', NAVY)],
    f'<path d="M88 36L110 49L88 62Z" fill="{WHITE}" stroke="{WHITE}" stroke-width="5" stroke-linejoin="round"/>'
    + metal('M58 122q44 14 84 0M80 162h30', 3.5) + f'<path d="{star(100, 142, 9)}" fill="{RED}"/>',
    [('M62 112q14 -8 30 -9q6 3 -2 5q-14 2 -24 8q-8 2 -4 -4Z', .75)])

# hiding-from-the-family: someone lives in this bauble
ball = circle(100, 112, 66)
cap = rrect(82, 32, 36, 22, 6)
loop = 'M100 10a13 13 0 1 0 .1 0ZM100 18a5 5 0 1 1 -.1 0Z'
pin('hiding-from-the-family', 'steel', ['M100 8a14 14 0 1 0 .1 0Z', cap, ball], [(ball, RED), (cap, YELLOW), ('M36 98C60 84 140 84 164 98C167 110 166 124 163 132C140 144 60 144 37 132C34 122 33 110 36 98Z', NAVY)],
    dot(100, 22, 6, '#0B0C10') + metal('M91 34v18M100 34v18M109 34v18', 3)
    + dot(80, 113, 13, '#FFFFFF') + dot(120, 113, 13, '#FFFFFF') + dot(86, 114, 7) + dot(126, 114, 7) + dot(84, 111, 2.4, '#FFFFFF') + dot(124, 111, 2.4, '#FFFFFF')
    + f'<path d="{star(72, 156, 7)}" fill="{WHITE}"/><path d="{star(100, 163, 8)}" fill="{WHITE}"/><path d="{star(128, 156, 7)}" fill="{WHITE}"/>'
    + f'<path d="{star(76, 74, 6)}" fill="{WHITE}"/><path d="{star(124, 74, 6)}" fill="{WHITE}"/>',
    [('M44 88a60 60 0 0 1 36 -36q8 0 0 6a56 56 0 0 0 -28 30q-6 6 -8 0Z', .55)])


def write(folder):
    folder.mkdir(parents=True, exist_ok=True)
    for name, (kind, outline, cells, extra, gloss) in pins.items():
        m = GOLD if kind == 'gold' else STEEL
        side = '#5E3F12' if kind == 'gold' else '#39424E'
        stops = ''.join(f'<stop offset="{o}" stop-color="{c}"/>' for o, c in zip((0, .3, .55, .74, 1), m))
        s = ['<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 200 200">',
             f'<defs><linearGradient id="m" gradientUnits="userSpaceOnUse" x1="30" y1="14" x2="168" y2="190">{stops}</linearGradient></defs>']
        for d in outline:
            s.append(f'<path d="{d}" transform="translate(0 5)" fill="{side}" stroke="{side}" stroke-width="11" stroke-linejoin="round"/>')
        for d in outline:
            s.append(f'<path d="{d}" fill="url(#m)" stroke="url(#m)" stroke-width="11" stroke-linejoin="round"/>')
        for d, fill in cells:
            s.append(f'<path d="{d}" fill="{fill}" stroke="url(#m)" stroke-width="4" stroke-linejoin="round"/>')
        s.append(extra)
        for d, o in gloss:
            s.append(f'<path d="{d}" fill="#FFFFFF" fill-opacity="{o}"/>')
        s.append('</svg>')
        (folder / f'{name}.svg').write_text('\n'.join(x for x in s if x) + '\n', encoding='utf-8')

if __name__ == '__main__':
    write(Path(__file__).resolve().parents[2] / 'assets' / 'badges')
