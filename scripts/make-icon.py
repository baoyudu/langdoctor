#!/usr/bin/env python3
"""Generates assets/icon.svg: a speech bubble holding "• • ✦" (three taps of the space bar,
the last one turning into a fix) on an ink squircle, following the macOS icon grid
(824px body inside a 1024px canvas). Uses only gradients, masks and <use>, no SVG filters,
so it renders the same in browsers, Quick Look and AppKit (which builds the .icns).
"""
import math
import pathlib

INK_TOP, INK_BOTTOM = "#262B35", "#0C0E12"
MINT, EMERALD = "#6EE7B7", "#059669"
GLOW = "#10B981"


def squircle(cx, cy, a, n=5.0, steps=240):
    pts = []
    for i in range(steps):
        t = 2 * math.pi * i / steps
        c, s = math.cos(t), math.sin(t)
        pts.append(f"{cx + a * math.copysign(abs(c) ** (2 / n), c):.1f} "
                   f"{cy + a * math.copysign(abs(s) ** (2 / n), s):.1f}")
    return "M" + "L".join(pts) + "Z"


def bubble(x0, y0, x1, y1, r, tip_y):
    # Rounded rect whose bottom-left corner sweeps down into a pointed tail under the left edge.
    return (f"M{x0 + r} {y0}H{x1 - r}A{r} {r} 0 0 1 {x1} {y0 + r}V{y1 - r}A{r} {r} 0 0 1 {x1 - r} {y1}"
            f"H{x0 + r * 0.95:.0f}C{x0 + r * 0.5:.0f} {y1} {x0 + 30} {tip_y - 18} {x0} {tip_y}"
            f"C{x0} {tip_y - 30} {x0} {y1 - r * 0.5:.0f} {x0} {y1 - r * 0.9:.0f}V{y0 + r}"
            f"A{r} {r} 0 0 1 {x0 + r} {y0}Z")


def sparkle(cx, cy, rx, ry, k):
    return (f"M{cx} {cy - ry}Q{cx + k} {cy - k} {cx + rx} {cy}Q{cx + k} {cy + k} {cx} {cy + ry}"
            f"Q{cx - k} {cy + k} {cx - rx} {cy}Q{cx - k} {cy - k} {cx} {cy - ry}Z")


def main():
    body = squircle(512, 512, 412)
    shape = bubble(262, 304, 762, 668, 172, 744)
    cy = 486
    marks = (f'<circle cx="398" cy="{cy}" r="37"/><circle cx="510" cy="{cy}" r="37"/>'
             f'<path d="{sparkle(634, cy, 60, 84, 8)}"/>')
    # Soft drop shadow: a stack of slightly larger, lower, faint copies of the body.
    shadow = "".join(
        f'<use href="#body" opacity="0.045" transform="translate(512 {518 + i * 2}) scale({1 + i * 0.004:.3f}) '
        f'translate(-512 -512)"/>' for i in range(1, 9))
    svg = f'''<svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" viewBox="0 0 1024 1024">
  <defs>
    <path id="body" d="{body}"/>
    <linearGradient id="ink" x1="0" y1="0" x2="0" y2="1">
      <stop offset="0" stop-color="{INK_TOP}"/><stop offset="1" stop-color="{INK_BOTTOM}"/>
    </linearGradient>
    <linearGradient id="green" x1="0.15" y1="0" x2="0.85" y2="1">
      <stop offset="0" stop-color="{MINT}"/><stop offset="1" stop-color="{EMERALD}"/>
    </linearGradient>
    <radialGradient id="glow" cx="512" cy="510" r="360" gradientUnits="userSpaceOnUse"
                    gradientTransform="translate(512 510) scale(1.12 1) translate(-512 -510)">
      <stop offset="0" stop-color="{GLOW}" stop-opacity="0.42"/>
      <stop offset="0.5" stop-color="{GLOW}" stop-opacity="0.16"/>
      <stop offset="1" stop-color="{GLOW}" stop-opacity="0"/>
    </radialGradient>
    <linearGradient id="rim" x1="0" y1="0" x2="0" y2="1">
      <stop offset="0" stop-color="#FFFFFF" stop-opacity="0.18"/>
      <stop offset="0.45" stop-color="#FFFFFF" stop-opacity="0"/>
    </linearGradient>
    <clipPath id="clip"><use href="#body"/></clipPath>
    <mask id="cutouts" maskUnits="userSpaceOnUse" x="0" y="0" width="1024" height="1024">
      <rect width="1024" height="1024" fill="#FFFFFF"/>
      <g fill="#000000">{marks}</g>
    </mask>
  </defs>
  <g fill="#000000">{shadow}</g>
  <use href="#body" fill="url(#ink)"/>
  <g clip-path="url(#clip)">
    <rect width="1024" height="1024" fill="url(#glow)"/>
    <path d="{shape}" fill="url(#green)" mask="url(#cutouts)"/>
  </g>
  <use href="#body" fill="none" stroke="url(#rim)" stroke-width="3"/>
</svg>
'''
    out = pathlib.Path(__file__).resolve().parent.parent / "assets" / "icon.svg"
    out.write_text(svg)
    print(f"wrote {out}")


if __name__ == "__main__":
    main()
