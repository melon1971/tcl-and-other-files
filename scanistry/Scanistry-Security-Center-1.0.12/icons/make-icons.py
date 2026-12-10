#!/usr/bin/python3
"""Scanistry cat's-eye icons: a blue cat's eye inside a black ring, with each program's own mark on it.
Alert versions (panel icon when protection is off) have an orange eye. GPL-3.0-or-later."""
import os
import sys

MARKS = {
    # Security Center / Scanistry Lite: "I"
    'I': '<path d="M86 66 H170 V98 H146 V160 H170 V192 H86 V160 H110 V98 H86 Z" fill="#fff" stroke="#05070d" stroke-width="7" '
         'paint-order="stroke" stroke-linejoin="round" transform="translate(128 129) scale(0.74) translate(-128 -129)"/>',
    # Scanistry AV: "AV"
    'AV': '<g fill="#fff" stroke="#05070d" stroke-width="7" paint-order="stroke" stroke-linejoin="round" '
          'transform="translate(128 130) scale(0.96) translate(-135 -128)">'
          '<path d="M71 166 L95 90 H113 L137 166 H118 L113 149 H95 L90 166 Z M99 134 H109 L104 116 Z"/>'
          '<path d="M133 90 H152 L166 141 L180 90 H199 L175 166 H157 Z"/></g>',
    # Scanistry IDPS: "SI"
    'SI': '<g transform="translate(128 129) scale(1.12) translate(-128 -129)">'
          '<path d="M120 96 H95 Q86 96 86 105 V120 Q86 129 95 129 H111 Q120 129 120 138 V153 Q120 162 111 162 H84" fill="none" '
          'stroke="#05070d" stroke-width="27" stroke-linecap="square" stroke-linejoin="round"/>'
          '<path d="M120 96 H95 Q86 96 86 105 V120 Q86 129 95 129 H111 Q120 129 120 138 V153 Q120 162 111 162 H84" fill="none" '
          'stroke="#fff" stroke-width="15" stroke-linecap="square" stroke-linejoin="round"/>'
          '<path d="M136 88 H176 V104 H164 V154 H176 V170 H136 V154 H148 V104 H136 Z" fill="#fff" stroke="#05070d" stroke-width="6" '
          'paint-order="stroke" stroke-linejoin="round"/></g>',
    # Scanistry Web Shield: globe
    'globe': '<g fill="none" stroke-linecap="round" transform="translate(128 128) scale(0.9) translate(-128 -128)">'
             '<g stroke="#05070d" stroke-width="25"><circle cx="128" cy="128" r="58"/><ellipse cx="128" cy="128" rx="24" ry="58"/>'
             '<path d="M73 108 H183 M73 148 H183"/></g>'
             '<g stroke="#fff" stroke-width="13"><circle cx="128" cy="128" r="58"/><ellipse cx="128" cy="128" rx="24" ry="58"/>'
             '<path d="M73 108 H183 M73 148 H183"/></g></g>',
    # Scanistry PW Mgr: the key in a ring, as before (64-unit drawing scaled up)
    'key': '<g fill="none" stroke-linecap="round" transform="translate(128 128) scale(3.5) translate(-32 -36)">'
           '<g stroke="#05070d" stroke-width="7"><circle cx="32" cy="27" r="8"/><path d="M32 35v14m0-6h6m-6 5h4"/></g>'
           '<g stroke="#fff" stroke-width="4"><circle cx="32" cy="27" r="8"/><path d="M32 35v14m0-6h6m-6 5h4"/></g></g>',
    # Scanistry 5.0: keyhole
    'keyhole': '<path d="M128 72 a26 26 0 0 1 14 47.9 L152 178 H104 L114 119.9 A26 26 0 0 1 128 72 Z" fill="#fff" '
               'stroke="#05070d" stroke-width="7" paint-order="stroke" stroke-linejoin="round"/>',
}

EYE = {False: ('#bfe3ff', '#3b9bff', '#1456d6', '#0a2a78'), True: ('#ffe2a6', '#ffa23b', '#e2602a', '#7a2a0a')}


STYLE = 'providence'      # 'providence' (eye in a triangle with rays, as on the dollar bill) or 'cat' (eye fills the ring)


def svg(mark, alert=False, name=''):
    if STYLE == 'providence':
        return svg_providence(mark, alert, name)
    return svg_cat(mark, alert, name)


def svg_providence(mark, alert=False, name=''):
    c0, c1, c2, c3 = EYE[alert]
    what = 'orange (needs attention)' if alert else 'blue'
    rays = ''.join(f'<path d="M128 112 L{128 + 140 * __import__("math").cos(a):.1f} {112 + 140 * __import__("math").sin(a):.1f}"/>'
                   for a in [i * 3.14159265 / 12 for i in range(24)])
    # the mark sits in the lower part of the triangle, scaled down around (128, 186)
    m = f'<g transform="translate(128 182) scale(0.5) translate(-128 -129)">{MARKS[mark]}</g>'
    return f'''<?xml version="1.0" encoding="UTF-8"?>
<!-- {name}: {what} all-seeing cat's eye in a triangle with rays, in a black ring, with the program's own mark. GPL-3.0-or-later. -->
<svg xmlns="http://www.w3.org/2000/svg" width="256" height="256" viewBox="0 0 256 256">
  <defs>
    <radialGradient id="iris" cx="0.5" cy="0.5" r="0.5">
      <stop offset="0" stop-color="{c0}"/>
      <stop offset="0.45" stop-color="{c1}"/>
      <stop offset="0.85" stop-color="{c2}"/>
      <stop offset="1" stop-color="{c3}"/>
    </radialGradient>
    <linearGradient id="tri" x1="0" y1="0" x2="0" y2="1">
      <stop offset="0" stop-color="{c3}"/>
      <stop offset="1" stop-color="#05070d"/>
    </linearGradient>
    <clipPath id="ring"><circle cx="128" cy="128" r="112"/></clipPath>
  </defs>
  <circle cx="128" cy="128" r="124" fill="#000"/>
  <g clip-path="url(#ring)" stroke="{c1}" stroke-opacity="0.55" stroke-width="5">{rays}</g>
  <path d="M128 22 L230 210 H26 Z" fill="url(#tri)" stroke="{c1}" stroke-width="9" stroke-linejoin="round"/>
  <path d="M60 116 Q128 54 196 116 Q128 178 60 116 Z" fill="#f4f8ff" stroke="#05070d" stroke-width="6"/>
  <clipPath id="lid"><path d="M60 116 Q128 54 196 116 Q128 178 60 116 Z"/></clipPath>
  <g clip-path="url(#lid)">
    <circle cx="128" cy="116" r="38" fill="url(#iris)"/>
    <path d="M128 80 C137 100 137 132 128 152 C119 132 119 100 128 80 Z" fill="#000"/>
    <circle cx="114" cy="102" r="7" fill="#fff" fill-opacity="0.85"/>
  </g>
  {m}
</svg>
'''


def svg_cat(mark, alert=False, name=''):
    c0, c1, c2, c3 = EYE[alert]
    what = 'orange (needs attention)' if alert else 'blue'
    return f'''<?xml version="1.0" encoding="UTF-8"?>
<!-- {name}: {what} cat's eye in a black ring, with the program's own mark. GPL-3.0-or-later. -->
<svg xmlns="http://www.w3.org/2000/svg" width="256" height="256" viewBox="0 0 256 256">
  <defs>
    <radialGradient id="iris" cx="0.5" cy="0.5" r="0.5">
      <stop offset="0" stop-color="{c0}"/>
      <stop offset="0.45" stop-color="{c1}"/>
      <stop offset="0.85" stop-color="{c2}"/>
      <stop offset="1" stop-color="{c3}"/>
    </radialGradient>
  </defs>
  <circle cx="128" cy="128" r="124" fill="#000"/>
  <circle cx="128" cy="128" r="100" fill="url(#iris)"/>
  <g stroke="{c3}" stroke-opacity="0.35" stroke-width="3">
    <path d="M128 36 V64 M128 192 V220 M36 128 H64 M192 128 H220 M63 63 L83 83 M193 63 L173 83 M63 193 L83 173 M193 193 L173 173"/>
  </g>
  <path d="M128 30 C146 80 146 176 128 226 C110 176 110 80 128 30 Z" fill="#000"/>
  <ellipse cx="96" cy="86" rx="16" ry="10" fill="#fff" fill-opacity="0.75" transform="rotate(-35 96 86)"/>
  {MARKS[mark]}
</svg>
'''


SETS = {
    # name: (mark, has alert version)
    'scanistry-lite': ('I', False), 'scanistry-lite-tray': ('I', False), 'scanistry-lite-tray-alert': ('I', True),
    'scanistry-av': ('AV', False), 'scanistry-av-tray': ('AV', False), 'scanistry-av-tray-alert': ('AV', True),
    'scanistry-idps': ('SI', False), 'scanistry-idps-tray': ('SI', False), 'scanistry-idps-tray-alert': ('SI', True),
    'scanistry-web-shield': ('globe', False), 'scanistry-pw-mgr': ('key', False),
    'scanistry': ('keyhole', False), 'scanistry-tray': ('keyhole', False), 'scanistry-tray-alert': ('keyhole', True),
}

if __name__ == '__main__':
    out = sys.argv[1] if len(sys.argv) > 1 else 'svg'
    os.makedirs(out, exist_ok=True)
    for n, (m, alert) in SETS.items():
        with open(os.path.join(out, n + '.svg'), 'w', encoding='utf-8') as f:
            f.write(svg(m, alert, n))
