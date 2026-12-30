#!/usr/bin/env python3
"""Bring the drawn profile pictures in: Microsoft's Fluent Emoji in 3D (MIT), cut to their own edges.

Writes assets/avatars/<name>.webp, named after the `BuiltinAvatar` that shows it. All are committed. The
source is the npm package @lobehub/fluent-emoji-3d, unpacked:

    npm pack @lobehub/fluent-emoji-3d@1.1.0 && tar xzf lobehub-fluent-emoji-3d-1.1.0.tgz
    python3 scripts/codegen/import_avatars.py package/assets

A new picture is one more line below and one more value in lib/profiles/builtin_avatar.dart.
"""

import sys
from pathlib import Path

from PIL import Image

PICTURES = {
    'ninja': '1f977',
    'astronaut': '1f9d1-200d-1f680',
    'detective': '1f575-fe0f',
    'hero': '1f9b8',
    'villain': '1f9b9',
    'wizard': '1f9d9',
    'elf': '1f9dd',
    'genie': '1f9de',
    'vampire': '1f9db',
    'zombie': '1f9df',
    'troll': '1f9cc',
    'king': '1fac5',
    'robot': '1f916',
    'alien': '1f47d',
    'invader': '1f47e',
    'ghost': '1f47b',
    'skull': '1f480',
    'pumpkin': '1f383',
    'ogre': '1f479',
    'goblin': '1f47a',
    'clown': '1f921',
    'devil': '1f608',
    'snowman': '2603-fe0f',
    'poop': '1f4a9',
    'cat': '1f431',
    'dog': '1f436',
    'fox': '1f98a',
    'wolf': '1f43a',
    'lion': '1f981',
    'tiger': '1f42f',
    'panda': '1f43c',
    'bear': '1f43b',
    'polar_bear': '1f43b-200d-2744-fe0f',
    'koala': '1f428',
    'rabbit': '1f430',
    'mouse': '1f42d',
    'hamster': '1f439',
    'frog': '1f438',
    'monkey': '1f435',
    'pig': '1f437',
    'cow': '1f42e',
    'unicorn': '1f984',
    'dragon': '1f432',
    'raccoon': '1f99d',
    'owl': '1f989',
    'penguin': '1f427',
    'chick': '1f425',
    'octopus': '1f419',
    'shark': '1f988',
    't_rex': '1f996',
    'snake': '1f40d',
    'sloth': '1f9a5',
    'hedgehog': '1f994',
    'black_cat': '1f408-200d-2b1b',
    'parrot': '1f99c',
    'flamingo': '1f9a9',
    'whale': '1f433',
    'turtle': '1f422',
    'bat': '1f987',
    'pet': '1f43e',
    'nerd': '1f913',
    'cool': '1f60e',
    'cowboy': '1f920',
    'party': '1f973',
    'starry': '1f929',
    'disguise': '1f978',
    'mind_blown': '1f92f',
    'sleepy': '1f634',
    'frozen': '1f976',
    'woozy': '1f974',
    'movie': '1f3ac',
    'popcorn': '1f37f',
    'projector': '1f4fd-fe0f',
    'tv': '1f4fa',
    'masks': '1f3ad',
    'music': '1f3a7',
    'game': '1f3ae',
    'pizza': '1f355',
    'burger': '1f354',
    'ramen': '1f35c',
    'donut': '1f369',
    'ice_cream': '1f366',
    'rocket': '1f680',
    'ufo': '1f6f8',
    'planet': '1fa90',
    'moon': '1f31d',
    'sun': '1f31e',
    'star': '1f31f',
    'fire': '1f525',
    'bolt': '26a1',
    'heart': '2764-fe0f',
    'crystal_ball': '1f52e',
    'crown': '1f451',
    'moai': '1f5ff',
    'guitar': '1f3b8',
    'football': '26bd',
    'swords': '2694-fe0f',
    'trophy': '1f3c6',
    'diamond': '1f48e',
    'clover': '1f340',
    'mushroom': '1f344',
    'cactus': '1f335',
    'avocado': '1f951',
    'dice': '1f3b2',
    'child': '1f9f8',
}


def main() -> None:
    source = Path(sys.argv[1])
    target = Path(__file__).resolve().parents[2] / 'assets/avatars'
    target.mkdir(parents=True, exist_ok=True)
    for name, code in PICTURES.items():
        picture = Image.open(source / f'{code}.webp').convert('RGBA')
        # A trace of a shadow must not count as an edge.
        solid = picture.getchannel('A').point(lambda alpha: 255 if alpha > 8 else 0)
        picture.crop(solid.getbbox()).save(target / f'{name}.webp', quality=94, method=6)
    for old in target.glob('*.webp'):
        if old.stem not in PICTURES:
            old.unlink()


if __name__ == '__main__':
    main()
