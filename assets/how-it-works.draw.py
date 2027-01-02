#!/usr/bin/env python3
"""Draw how-it-works-light.svg and -dark.svg beside this file: python3 assets/how-it-works.draw.py

The boxes, arrows and words are those of how-it-works.mmd, laid out in one narrow column so the picture reads at phone
width. Change the two files together.
"""
from pathlib import Path

W, H = 360, 762
MONO = "ui-monospace,SFMono-Regular,Menlo,Consolas,'Liberation Mono',monospace"
SANS = "-apple-system,BlinkMacSystemFont,'Segoe UI',Helvetica,Arial,sans-serif"
THEMES = {
    "light": {"text": "#1f2328", "line": "#59636e", "edge": "#afb8c1", "box": "#ffffff", "group": "#f6f8fa"},
    "dark": {"text": "#f0f6fc", "line": "#9198a1", "edge": "#59636e", "box": "#0d1117", "group": "#161b22"},
}


def draw(c):
    def rect(x, y, w, h, fill):
        return f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="6" fill="{c[fill]}" stroke="{c["edge"]}"/>'

    def text(x, y, words, font=MONO, size=13, anchor="middle", weight=400):
        return (f'<text x="{x}" y="{y}" font-family="{font}" font-size="{size}" font-weight="{weight}" '
                f'text-anchor="{anchor}" fill="{c["text"]}">{words}</text>')

    def box(y, words, x=56, w=248, **kw):
        return rect(x, y, w, 34, "box") + text(x + w / 2, y + 22, words, **kw)

    def path(d, head=True):
        end = ' marker-end="url(#head)"' if head else ""
        return f'<path d="{d}" fill="none" stroke="{c["line"]}" stroke-width="1.5"{end}/>'

    out = [
        f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {W} {H}" width="{W}" height="{H}">',
        '<defs><marker id="head" markerWidth="8" markerHeight="8" refX="7" refY="4" markerUnits="userSpaceOnUse" '
        f'orient="auto"><path d="M0 0 8 4 0 8Z" fill="{c["line"]}"/></marker></defs>',
        rect(6, 6, 348, 618, "group"),
        text(18, 28, "Your machine", SANS, 14, "start", 600),
        box(40, "bin/remote-session"),
        box(98, "lib/caller-1-helpers.sh"),
        box(156, "lib/caller-2-commands.sh"),
        box(224, "lib/host-0-mod.sh"),
        box(272, "lib/host-1-helpers.sh"),
        box(320, "lib/host-2-cloud.sh"),
        box(368, "lib/host-2-codex.sh"),
        box(416, "lib/host-2-hand.sh"),
        box(464, "lib/host-2-screen.sh"),
        box(512, "lib/host-3-commands.sh"),
        box(576, "one script", font=SANS, size=14),
        # entry to the caller files
        path("M180 74V97"),
        path("M180 132V155"),
        # entry to the seven host files, down the left
        path("M56 57H30V529", head=False),
        path("M30 241H55"),
        path("M30 289H55"),
        path("M30 337H55"),
        path("M30 385H55"),
        path("M30 433H55"),
        path("M30 481H55"),
        path("M30 529H55"),
        # the seven host files into one script, down the right
        path("M304 241H330", head=False),
        path("M304 289H330", head=False),
        path("M304 337H330", head=False),
        path("M304 385H330", head=False),
        path("M304 433H330", head=False),
        path("M304 481H330", head=False),
        path("M304 529H330", head=False),
        path("M330 241V593H305"),
        rect(6, 676, 348, 80, "group"),
        text(18, 698, "Host", SANS, 14, "start", 600),
        box(710, "bash runs the script and drives tmux", x=24, w=312, font=SANS, size=14),
        path("M180 610V709"),
        text(192, 654, "sent over ssh", SANS, 14, "start"),
        "</svg>",
    ]
    return "\n".join(out) + "\n"


for name, colours in THEMES.items():
    Path(__file__).with_name(f"how-it-works-{name}.svg").write_text(draw(colours))
