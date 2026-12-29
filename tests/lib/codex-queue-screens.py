"""Scripted Codex screens for the busy-send cases, in the shape of the 0.179.0 captures. Usage: <out.json> <name> [width]"""
import json
import sys

WIDTH = int(sys.argv[3]) if len(sys.argv) > 3 else 200
RULE = "─" * WIDTH
MODEL = "  GPT-6-Luna low · ~/demo/project"
WORK = "• Working (7s • esc to interrupt)"
EMPTY = "Ask Codex to do anything"


def screen(above, box, tail=MODEL):
    return "\n".join(above + ["", RULE, "› " + box, RULE, tail])


def block(*entries, header=True):
    top = ["• Queued follow-up inputs"] if header else []
    return top + ["  ↳ " + e for e in entries] + ["    shift+← edit last queued message"]


def busy(*entries, header=True):
    return screen([WORK, ""] + (block(*entries, header=header) if entries else []), EMPTY)


def draft(*entries, header=True, box="{text}"):
    above = [WORK] + ([""] + block(*entries, header=header) if entries else [])
    return screen(above, box, MODEL + "\n  tab to queue message")


done = ["› older prompt", "• older answer"]
approval = "  Would you like to run the following command?\n\n› 1. Yes, proceed\n  2. No\n\n  Press enter to confirm or esc to cancel"
menu = screen([WORK, "  enter/tab insert · esc close · ↑/↓ select"], "{text}")
ended = screen(done, "{text}")
# name: (screen before the paste, script)
cases = {
    "queue": (busy(), {"paste": draft(), "tab": busy("{text}")}),
    "queue-one": (busy("first entry"), {"paste": draft("first entry"), "tab": busy("first entry", "{text}")}),
    "queue-same": (busy("say again"), {"paste": draft("say again"), "tab": busy("say again", "say again")}),
    "queue-and-line": (busy(), {"paste": draft(), "tab": screen(["› {text}", WORK, ""] + block("{text}"), EMPTY)}),
    "ended": (busy(), {"paste": ended, "enter": screen(done + ["› {text}", "• new answer"], EMPTY)}),
    "approval-first": (busy(), {"paste": approval}),
    "menu-first": (busy(), {"paste": menu}),
    "bare-first": (busy(), {"paste": "\n".join(["› {text}", "  more"])}),
    "blank-above-first": (busy(), {"paste": "\n".join(["", "", RULE, "› {text}", RULE, MODEL])}),
    "exit": (busy(), {"paste": draft(), "exit": "tab"}),
    "line-only": (busy(), {"paste": draft(), "tab": screen(["› {text}", WORK], EMPTY)}),
    "empty": (busy(), {"paste": draft(), "tab": busy()}),
    "other-entry": (busy(), {"paste": draft(), "tab": busy("somebody else")}),
    "approval-after": (busy(), {"paste": draft(), "tab": approval}),
    "cut-before": (busy(), {"paste": draft("say hello", header=False), "tab": busy("say hello")}),
    "older-runs": (busy("say hello"), {"paste": draft("say hello"), "tab": screen(["› {text}", WORK], EMPTY)}),
    "resize": (busy(), {"paste": draft(), "tab": busy("{text}"), "resize": 190}),
    "blank-block": (busy("say hello"), {"paste": screen(["", ""], "{text}", MODEL + "\n  tab to queue message"), "tab": busy("say hello")}),
}
before, script = cases[sys.argv[2]]
out = sys.argv[1]
with open(out + ".screen", "w") as f:
    f.write(before)
json.dump({"script": script, "screen": out + ".screen"}, open(out, "w"))
