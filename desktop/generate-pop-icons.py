#!/usr/bin/env python3
"""Draw the Pop icon set: desktop/icons/pop/*.svg, one vivid rounded tile each.

    python3 desktop/generate-pop-icons.py

Plain shapes and linear gradients only: Qt draws these files, without filters,
and an old tablet draws them once. Apps without a drawing here get a tile of
the same shape around Papercraft's when the package is staged (pop-tiles).
"""
from pathlib import Path

OUT = Path(__file__).with_name('icons') / 'pop'
W = '#ffffff'
INK = '#2b2350'


def tile(top, bottom, art, title):
    return f'''<svg xmlns="http://www.w3.org/2000/svg" width="512" height="512" viewBox="0 0 512 512">
  <title>{title}</title>
  <defs>
    <linearGradient id="tile" x1="0" y1="0" x2="1" y2="1">
      <stop stop-color="{top}"/>
      <stop offset="1" stop-color="{bottom}"/>
    </linearGradient>
  </defs>
  <rect x="32" y="44" width="448" height="448" rx="116" fill="{INK}" opacity=".28"/>
  <rect x="32" y="28" width="448" height="448" rx="116" fill="url(#tile)"/>
  <path d="M148 28H364A116 116 0 0 1 480 144V170C400 236 150 250 32 196V144A116 116 0 0 1 148 28Z" fill="{W}" opacity=".16"/>
{art.strip(chr(10))}
</svg>
'''


def rect(x, y, w, h, r, fill, extra=''):
    return f'  <rect x="{x}" y="{y}" width="{w}" height="{h}" rx="{r}" fill="{fill}"{extra}/>\n'


def circle(x, y, r, fill, extra=''):
    return f'  <circle cx="{x}" cy="{y}" r="{r}" fill="{fill}"{extra}/>\n'


def path(d, fill='none', extra=''):
    return f'  <path d="{d}" fill="{fill}"{extra}/>\n'


def line(d, colour, width):
    return path(d, 'none', f' stroke="{colour}" stroke-width="{width}" stroke-linecap="round" stroke-linejoin="round"')


def dots(points, r, fill):
    return ''.join(circle(x, y, r, fill) for x, y in points)


def gear():
    teeth = ''.join(f'  <rect x="226" y="104" width="60" height="72" rx="22" fill="{W}" transform="rotate({a} 256 252)"/>\n' for a in range(0, 360, 45))
    return teeth + circle(256, 252, 104, W) + circle(256, 252, 50, '#ff5d8f') + circle(256, 252, 22, '#ffd23f')


ICONS = {
    'omacalc': ('Calculator', '#ffb02e', '#ff6a3d',
                rect(136, 100, 240, 304, 44, W) + rect(164, 130, 184, 70, 22, INK) + rect(288, 156, 40, 18, 9, '#7dffb2')
                + dots([(190, 244), (256, 244), (190, 304), (256, 304), (190, 364), (256, 364)], 22, '#ffb9a3')
                + circle(322, 244, 22, '#ff4f81') + rect(300, 282, 44, 104, 22, '#8a5cff')),
    'org.orchardlinux.camera': ('Camera', '#ff7ac6', '#b14bff',
                rect(196, 124, 120, 80, 30, W) + rect(104, 160, 304, 220, 56, W) + circle(256, 270, 84, INK)
                + circle(256, 270, 58, '#4cc9ff') + circle(256, 270, 30, '#2b6bff') + circle(234, 246, 14, W)
                + circle(362, 206, 15, '#ffd23f')),
    'omactivity': ('Activity', '#2fe6a6', '#0fa3b1',
                rect(100, 116, 312, 272, 56, W) + rect(140, 268, 40, 80, 18, '#ff5d8f') + rect(200, 216, 40, 132, 18, '#ffb02e')
                + rect(260, 244, 40, 104, 18, '#4cc9ff') + rect(320, 164, 40, 184, 18, '#8a5cff')),
    'omarchy-browser': ('Web', '#4cc9ff', '#3a5bff',
                circle(256, 252, 144, W) + path('M256 108C176 170 176 334 256 396C336 334 336 170 256 108Z', '#a8e4ff')
                + line('M118 212H394M118 292H394', '#3a7bff', 20) + line('M256 112V392', '#3a7bff', 20)
                + path('M286 270L410 316L354 340L332 398Z', '#ff4f81', f' stroke="{W}" stroke-width="16" stroke-linejoin="round"')),
    'folio': ('Files', '#5ad1ff', '#2f7bff',
                path('M108 170A34 34 0 0 1 142 136H214L250 172H370A34 34 0 0 1 404 206V340H108Z', '#ffb02e')
                + rect(146, 164, 220, 150, 20, W) + line('M178 200H300', '#ff9ec0', 16)
                + path('M100 236A30 30 0 0 1 130 206H382A30 30 0 0 1 412 236V338A44 44 0 0 1 368 382H144A44 44 0 0 1 100 338Z', '#ffd84d')
                + rect(214, 322, 84, 20, 10, '#ff9f1c')),
    'foot': ('Terminal', '#6a4dff', '#3a1f9e',
                rect(96, 120, 320, 264, 52, INK) + dots([(140, 160)], 13, '#ff5d8f') + dots([(178, 160)], 13, '#ffd23f') + dots([(216, 160)], 13, '#2fe6a6')
                + line('M154 222L214 272L154 322', '#7dffb2', 32) + line('M250 322H340', '#ff8fd0', 32)),
    'org.omarchy.settings': ('Settings', '#ff8fb1', '#ff4d6d', gear()),
    'org.gnome.Software': ('App Store', '#8a7bff', '#4b3bff',
                line('M204 200V172A52 52 0 0 1 308 172V200', W, 24) + path('M124 192H388L408 354A40 40 0 0 1 368 398H144A40 40 0 0 1 104 354Z', W)
                + rect(168, 236, 76, 64, 20, '#ff5d8f') + rect(268, 236, 76, 64, 20, '#ffb02e')
                + rect(168, 314, 76, 52, 18, '#2fd9a0') + rect(268, 314, 76, 52, 18, '#4cc9ff')),
    'mpv': ('Video', '#ff6bd6', '#7a3cff',
                circle(256, 252, 142, W) + path('M218 184A14 14 0 0 1 240 172L344 238A16 16 0 0 1 344 266L240 332A14 14 0 0 1 218 320Z', '#ff4f81')),
    'imv': ('Pictures', '#7dffb2', '#12b886',
                rect(100, 120, 312, 264, 52, W) + circle(330, 188, 32, '#ffd23f')
                + path('M124 336L206 226A16 16 0 0 1 232 226L316 340V360H148A24 24 0 0 1 124 336Z', '#3a7bff')
                + path('M246 344L304 274A16 16 0 0 1 328 274L388 344A24 24 0 0 1 364 360H246Z', '#2fd9a0')),
    'omawrite': ('Write', '#ffe15a', '#ff9f1c',
                rect(128, 104, 232, 300, 40, W) + line('M172 172H316M172 224H316M172 276H250', '#c9bfff', 20)
                + path('M392 212L426 246L298 374L248 388L262 340Z', '#ff4f81', f' stroke="{W}" stroke-width="14" stroke-linejoin="round"')),
    'org.gnome.Papers': ('Documents', '#ff9a5a', '#ff3d5a',
                path('M150 104H298L370 176V360A44 44 0 0 1 326 404H150A44 44 0 0 1 106 360V148A44 44 0 0 1 150 104Z', W, ' transform="translate(18 0)"')
                + path('M316 104L388 176H340A24 24 0 0 1 316 152Z', '#ffc2cc') + line('M172 236H340M172 288H340M172 340H262', '#ff6b81', 20)),
    'org.gnome.DiskUtility': ('Disks', '#a0b4ff', '#5566ff',
                rect(108, 116, 296, 272, 56, W) + circle(256, 228, 84, '#d9e0ff') + circle(256, 228, 30, '#ff5d8f')
                + line('M300 272L348 326', INK, 22) + dots([(160, 346)], 14, '#2fd9a0')),
    'omaview': ('Viewer', '#4ff0d0', '#2196f3',
                path('M88 252C150 150 362 150 424 252C362 354 150 354 88 252Z', W) + circle(256, 252, 66, '#6a4dff') + circle(256, 252, 32, INK) + circle(278, 230, 14, W)),
    'omasnap': ('Screenshot', '#ffd23f', '#ff5d5d',
                line('M128 196V156A28 28 0 0 1 156 128H196M316 128H356A28 28 0 0 1 384 156V196M384 308V348A28 28 0 0 1 356 376H316M196 376H156A28 28 0 0 1 128 348V308', W, 30)
                + circle(256, 252, 62, W) + circle(256, 252, 34, '#ff4f81')),
}
ALIASES = {'gnome-software': 'org.gnome.Software', 'omarchy-terminal': 'foot', 'Alacritty': 'foot'}


def main():
    OUT.mkdir(exist_ok=True)
    for old in OUT.glob('*.svg'):
        old.unlink()
    for name, (title, top, bottom, art) in ICONS.items():
        (OUT / f'{name}.svg').write_text(tile(top, bottom, art, title), encoding='utf-8')
    for name, source in ALIASES.items():
        (OUT / f'{name}.svg').symlink_to(f'{source}.svg')


if __name__ == '__main__':
    main()
