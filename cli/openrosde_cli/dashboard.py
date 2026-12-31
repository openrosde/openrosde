"""Show the state of a session on one screen, and pass the keys of a person on to its panes.

The dashboard fits in 80 columns by 23 lines, which is a terminal of 24 lines with the status bar of 'tmux', and shows every state with a mark and a word, so that nothing depends on a color.
A larger terminal shows the logo of OpenRoSDE beside the facts, one per line.
Every label starts with a capital letter, while a key, a command, and a name keep the case in which a person types them.
"""

import contextlib
import curses
import itertools
import locale
import os
import select
import shutil
import signal
import subprocess
import sys
import termios
import textwrap
import threading
import time
import tty
from datetime import datetime

from .control import ControlError, SessionControl
from .state import (READY_STATES, ROSBRIDGE_PORT, RUNNING_STATES, STATE_MARKS, MachineReader, SessionReader, build_state, describe_state, is_port_open, is_simulation,
                    list_warnings, read_container, run_command)

REFRESH_SECONDS = 1
PROBE_SECONDS = 5

# The colors of 256 of each role, which stay readable on a dark and on a light terminal, and the named color of a terminal with fewer.
COLORS = {"brand": ("1;38;5;255;48;5;61", "1;7"), "accent": ("38;5;105", "1"), "dim": ("38;5;245", "0"), "good": ("38;5;71", "32"), "warning": ("38;5;172", "33"), "error": ("1;38;5;203", "1;31"),
          "selected": ("1;38;5;255;48;5;61", "7"), "logo-back": ("38;5;146", "1"), "logo-front": ("38;5;62", "1"), "logo-over": ("38;5;111", "1")}
STATE_ROLES = {"running": "good", "degraded": "warning", "stopping": "warning", "failed": "error", "closed": "error"}

# The logo of OpenRoSDE, drawn with the block characters of Unicode, and the part of the logo that each of its characters belongs to: the back, the front, or the band over both.
LOGO_LINES = ["    █▙▄▖     ", "    ▝████▄▄  ", "    ▗▟██████▙", " ▗▄███████▀▀ ", "▜██████▛▘    ", "  ▀▀████▖    ", "     ▝▀▜█    "]
LOGO_PARTS = ["    bbbb     ", "    bbbbbbb  ", "    ffooobbbb", " ffffooobbbb ", "ffffooobb    ", "  fffffff    ", "     ffff    "]
LOGO_ROLES = {"b": "logo-back", "f": "logo-front", "o": "logo-over", " ": None}

# The footer, as pairs of a key and what it does.
FOOTER_KEYS = [("j/k", "Move"), ("Enter", "Go"), ("l", "Local"), ("r", "Remote"), ("s", "Stop"), ("a", "Again"), ("g", "Log"), ("Q", "Close"), ("?", "Help")]

KEY_SEQUENCES = {b"\x1b[A": "k", b"\x1bOA": "k", b"\x1b[B": "j", b"\x1bOB": "j", b"\n": "enter", b"\r": "enter"}

HELP_LINES = [
    "j k, arrows  Select a launch file      Enter  Go to its pane",
    "l            Start as local            r      Start as remote",
    "s            Stop with Ctrl+C          a      Stop, then start again the same way",
    "g            Read the log              p      Open a closed pane again",
    "Q            Stop everything and close the session",
    "q            Leave the dashboard, which opens again with RUN-TMUX-SESSION.bash",
    "",
    "A start that can reach a real robot asks whether a person is beside it.",
    "The key s is a normal stop, never the emergency stop, which is the button of the robot.",
]


def format_duration(seconds):
    seconds = max(0, int(seconds))
    return f"{seconds // 3600}:{seconds // 60 % 60:02d}:{seconds % 60:02d}"


def format_age(time_text):
    return "" if not time_text else format_duration(time.time() - datetime.fromisoformat(time_text).timestamp())


class Style:
    """The colors and the marks that the terminal can show, plain with 'NO_COLOR' (https://no-color.org/)."""

    def __init__(self, color_count, is_utf8):
        self.color_count = color_count
        self.is_utf8 = is_utf8

    @classmethod
    def from_terminal(cls):
        color_count = 0
        if sys.stdout.isatty() and not os.environ.get("NO_COLOR"):
            with contextlib.suppress(curses.error):
                curses.setupterm()
                color_count = max(curses.tigetnum("colors"), 0)
        locale.setlocale(locale.LC_CTYPE, "")
        return cls(color_count, "utf" in locale.nl_langinfo(locale.CODESET).lower())

    def paint(self, role, text):
        if role is None or self.color_count < 8:
            return f"\x1b[7m{text}\x1b[0m" if role == "selected" and sys.stdout.isatty() else text
        return f"\x1b[{COLORS[role][0 if self.color_count >= 256 else 1]}m{text}\x1b[0m"

    def mark(self, state):
        return STATE_MARKS[state][0 if self.is_utf8 else 1]

    @property
    def rule(self):
        return "─" if self.is_utf8 else "-"

    def clip(self, text, width):
        if len(text) <= width:
            return text
        return text[:width - 1] + ("…" if self.is_utf8 else "~") if width > 0 else ""


def join_line(style, width, left, right=()):
    """Lay out one line from the parts '(role, text)' of its two sides, and clip the left one."""
    right_text = "".join(text for _, text in right)
    left_width = max(0, width - len(right_text))
    line, used = "", 0
    for role, text in left:
        text = style.clip(text, left_width - used)
        used += len(text)
        line += style.paint(role, text)
    return line + " " * (left_width - used) + "".join(style.paint(role, text) for role, text in right)


def describe_load(style, percent, text, meter_width):
    """Return the parts of a load of this machine, with a meter before its text when it has a width."""
    if not meter_width:
        return [(None, text)]
    filled = min(meter_width, round(percent * meter_width / 100))
    role = "error" if percent >= 90 else "warning" if percent >= 75 else "good"
    return [(role, "━" * filled), ("dim", "─" * (meter_width - filled)), (None, f" {text}")]


def list_facts(state, style, meter_width=0):
    """Return the facts about ROS, the container, and this machine, each as its label and its parts."""
    ros, container, machine = state["ros"], state["container"], state["machine"]
    network = [f"domain {ros['domain_id']}"] if ros["version"] == 2 else []
    modes = {pane["mode"] for pane in state["panes"] if pane["state"] in RUNNING_STATES}
    if modes == {"local"}:
        network.append("this machine only")
    elif "remote" in modes:
        network.append(f"remote, {ros['remote_hostname']}")
    facts = [("ROS", [(None, ", ".join([f"{ros['version']} {ros['distribution'].capitalize()}", *network]))])]
    container_role = {"running": "good", "unknown": "dim"}.get(container["state"], "error")
    facts.append(("Container", [(container_role, container["state"].capitalize()), *([("warning", ", older than its image")] if container["outdated"] else [])]))
    bridge = {True: ("good", "On"), False: ("dim", "Off"), None: ("dim", "Unknown")}[ros["rosbridge"]["open"]]
    facts.append(("Rosbridge", [bridge, *([(None, ", for the network")] if ros["rosbridge"]["public"] else [])]))
    if machine["cpu_percent"] is not None:
        facts.append(("CPU", describe_load(style, machine["cpu_percent"], f"{machine['cpu_percent']} %", meter_width)))
    if machine["memory_total_bytes"]:
        used, total = machine["memory_used_bytes"], machine["memory_total_bytes"]
        facts.append(("RAM", describe_load(style, 100 * used / total, f"{used / 2**30:.1f}/{total / 2**30:.1f} GB", meter_width)))
    if machine["gpu_percent"] is not None:
        facts.append(("GPU", describe_load(style, machine["gpu_percent"], f"{machine['gpu_percent']} %", meter_width)))
    return facts


def describe_header(state, style, is_large):
    """Return the lines about the session, ROS, and this machine: three lines, or the logo with a fact on each line beside it."""
    session = state["session"]
    is_open = session["state"] == "open"
    robot = f"{state['setup']['name']} / {session['layout']}" if is_open else state["setup"]["name"]
    right = [("error", "REAL ROBOT ")] if is_open and not is_simulation(session["layout"]) else []
    right.append(("dim", (f" Up {format_age(session['started_at'])} " if is_open else "") + datetime.now().strftime(" %H:%M:%S ")))
    if not is_large:
        facts = [[(None, f" {label} "), *parts, (None, " ")] for label, parts in list_facts(state, style)]
        lines = [([("brand", " OpenRoSDE "), ("accent", f" {robot}")], right), (sum(facts[:2], []), []), (sum(facts[2:], []), [])]
        return [join_line(style, state["width"], *line) for line in lines]
    facts = list_facts(state, style, meter_width=10)
    rows = [[("brand", " OpenRoSDE ")], [("dim", "Open Robotic SDE")], *([("dim", f"{label:<11}"), *parts] for label, parts in [("Robot", [("accent", robot)]), *facts[:3]])]
    # The loads of this machine share the last line.
    rows.append([part for label, parts in facts[3:] for part in [("dim", f"{label} "), *parts, (None, "   ")]])
    lines = []
    for logo_line, logo_parts, row in zip(LOGO_LINES, LOGO_PARTS, rows):
        logo = [(LOGO_ROLES[part], "".join(character for _, character in group)) for part, group in itertools.groupby(zip(logo_parts, logo_line), key=lambda pair: pair[0])]
        lines.append(join_line(style, state["width"], [(None, "  "), *logo, (None, "    "), *row], [] if lines else right))
    return lines


def describe_pane(pane, style, width, is_selected, tab=None):
    """Return the line of a pane: its tab, unless that is None, its number, its state, the time since it runs or ended, and its launch file, dim unless it runs or failed, with its arguments always dim."""
    launch = {"shell": "Shell in the container", "host": "Shell of this machine"}.get(pane["kind"]) or pane["file"]
    arguments = "".join(f" {argument}" for argument in pane.get("arguments") or [])
    role = STATE_ROLES.get(pane["state"], "dim")
    text_role = None if pane["state"] in STATE_ROLES else "dim"
    since = format_age(pane.get("started_at") if pane["state"] in RUNNING_STATES else pane.get("ended_at"))
    cells = [(None, "> " if is_selected else "  "), ("accent", "" if tab is None else f"{style.clip(tab, 11):<12}"), (None, f"{pane['number']:<6}"), (role, f"{style.mark(pane['state'])} {describe_state(pane):<17}"),
             (None, f"{since:<9}"), (text_role, launch), ("dim", arguments)]
    if is_selected:
        return style.paint("selected", style.clip("".join(text for _, text in cells), width).ljust(width))
    return join_line(style, width, cells)


def build_screen(state, warnings, style, width, height, selected=0, message=None, question=None, is_help=False):
    """Return the lines of the whole screen, exactly as many as it has."""
    # Leave an empty line above and below everything, and draw the logo, where every pane still fits beside them.
    window_count = len({pane["window"] for pane in state["panes"]})
    spare = height - len(state["panes"]) - window_count
    gap = [""] if spare >= 14 else []
    is_large = style.is_utf8 and width >= 100 and spare >= 19
    has_tabs = width >= 100
    state = {**state, "width": width}
    rule = style.paint("dim", style.rule * width)
    lines = [*gap, *describe_header(state, style, is_large), *(gap if is_large else []), rule]
    keys = [part for key, action in FOOTER_KEYS for part in [("accent", f" {key}"), ("dim", f" {action} ")]]
    footer = [rule, join_line(style, width, [("warning", f" {question}")] if question else keys), *gap]
    room = height - len(lines) - len(footer)
    notes = [("accent", f" {message}")] if message else []
    notes += [("error" if warning["severity"] == "error" else "warning", f" ! {warning['message']}") for warning in warnings]
    # A note goes on over the lines below it, since the process or the command that it names stands at its end.
    notes = [(role, line) for role, text in notes for line in textwrap.wrap(text, max(20, width), subsequent_indent="   ")]
    if is_help:
        body = ["", *(f" {line}" for line in HELP_LINES)]
        body = [style.clip(line, width) for line in body][:room]
    elif state["session"]["state"] != "open":
        body = ["", style.clip(f" No session runs for the project '{state['session']['name'].rpartition('-')[2]}'.", width), "", style.clip(" Open one with: bash ./RUN-TMUX-SESSION.bash [docker-project] [session-layout]", width)]
        if notes:
            body += ["", rule, *(join_line(style, width, [note]) for note in notes)]
        body = body[:room]
    else:
        note_count = min(len(notes), max(1, room - len(state["panes"]) - 2), 5)
        pane_room = max(1, room - 1 - (note_count + 1 if notes else 0))
        first = min(max(0, selected - pane_room + 1), max(0, len(state["panes"]) - pane_room))
        # Leave an empty line between two windows where all of them fit, so that the panes of one window stand together.
        window_starts = [index for index, pane in enumerate(state["panes"]) if index and pane["window"] != state["panes"][index - 1]["window"]]
        is_spaced = len(state["panes"]) + len(window_starts) <= pane_room
        body = [join_line(style, width, [("dim", "  " + (f"{'Tab':<12}" if has_tabs else "") + f"{'Pane':<6}{'State':<19}{'Since':<9}Launch File")])]
        for index, pane in list(enumerate(state["panes"]))[first:first + pane_room]:
            body += [""] if is_spaced and index in window_starts else []
            # Name the tab on the first line of its panes alone.
            tab = f"{pane['number'].partition('.')[0]} {pane['window'][:1].upper()}{pane['window'][1:]}" if index == first or index in window_starts else ""
            body.append(describe_pane(pane, style, width, index == selected, tab if has_tabs else None))
        if notes:
            shown = notes[:note_count]
            if note_count < len(notes):  # Mark the end of what fits.
                shown[-1] = (shown[-1][0], style.clip(shown[-1][1].ljust(width + 1), width))
            body.append(rule)
            body += [join_line(style, width, [note]) for note in shown]
    return (lines + body + [""] * height)[:height - len(footer)] + footer


class TmuxPublisher:
    """The state in the title bars of the panes, in the tabs, and in the status bar, through options of the session that its formats read."""

    def __init__(self, settings, style):
        self.settings = settings
        self.style = style
        self.written = {}

    def _paint(self, role, text):
        if os.environ.get("NO_COLOR") or role is None:
            return text
        return f"#[fg=colour{ {'good': 71, 'warning': 172, 'error': 203, 'dim': 245}[role] }]{text}#[default]"

    def _title_style(self, role):
        # Lighter colors than in the status bar, since the title bar of a pane has a lighter background.
        return "" if os.environ.get("NO_COLOR") else f"fg=colour{ {'good': 114, 'warning': 215, 'error': 210, 'dim': 250}[role] }"

    def _set(self, scope, target, option, value):
        if self.written.get((scope, target, option)) != value:
            run_command("tmux", "set-option", *scope, "-t", target, option, value)
            self.written[(scope, target, option)] = value

    def publish(self, state):
        windows = {}
        for pane in state["panes"]:
            role = STATE_ROLES.get(pane["state"], "dim")
            # The title bar draws the state in this style in every pane but the current one, whose accent has a color of its own for text.
            self._set(("-p",), pane["tmux_pane"], "@openrosde-state-style", self._title_style(role))
            self._set(("-p",), pane["tmux_pane"], "@openrosde-state", f"{self.style.mark(pane['state'])} {describe_state(pane)}")
            if pane["kind"] == "launch":
                windows.setdefault(pane["window"], []).append(pane["state"])
        for window, states in windows.items():
            worst = min(states, key=list(STATE_MARKS).index)
            self._set(("-w",), f"={self.settings.session}:{window}", "@openrosde-mark", f" {self.style.mark(worst)}")
        states = [state for states in windows.values() for state in states]
        running, failed = sum(state in RUNNING_STATES for state in states), sum(state in ("failed", "degraded") for state in states)
        summary = self._paint("good", f" Running: {running} ") + (self._paint("error", f" Failed: {failed} ") if failed else "")
        self._set((), f"={self.settings.session}:", "@openrosde-summary", summary)

    def clear(self):
        """Remove every option, so that no old state stays on the screen once the dashboard is gone."""
        for scope, target, option in self.written:
            run_command("tmux", "set-option", *scope, "-u", "-t", target, option)
        self.written = {}


class Dashboard:
    """The screen, refreshed every second, and the keys of a person."""

    def __init__(self, settings, is_publishing=False):
        self.settings = settings
        self.style = Style.from_terminal()
        self.reader = SessionReader(settings)
        self.control = SessionControl(settings)
        self.publisher = TmuxPublisher(settings, self.style) if is_publishing else None
        self.machine_reader = MachineReader()
        self.probes = {"container": {"name": settings.container, "state": "unknown", "started_at": None, "outdated": None, "simulators": []}, "rosbridge": None, "machine": self.machine_reader.read()}
        self.selected = 0
        self.selected_name = None  # The pane that the person sees as selected, until a key finds it gone.
        self.message = None
        self.is_help = False
        self.typed = b""
        self.state = self.warnings = None

    def refresh(self):
        session = self.reader.read_session()
        panes = self.reader.read_panes(session["layout"]) if session else []
        self.state = build_state(self.settings, session, panes, self.probes["container"], self.probes["rosbridge"], self.probes["machine"], self.reader)
        self.warnings = list_warnings(self.state)
        # Stay on the same pane when another one before it opens or goes.
        names = [pane["pane"] for pane in panes]
        self.selected = names.index(self.selected_name) if self.selected_name in names else min(self.selected, max(0, len(panes) - 1))
        if names and not self.selected_name:
            self.selected_name = names[self.selected]
        if self.publisher and session:
            self.publisher.publish(self.state)

    def _probe(self, stop_event):
        # Ask what may take long, such as Docker, beside the screen, which so never waits for it.
        while True:
            self.probes = {"container": read_container(self.settings), "rosbridge": is_port_open(ROSBRIDGE_PORT), "machine": self.machine_reader.read()}
            if stop_event.wait(PROBE_SECONDS):
                return

    def draw(self, question=None):
        width, height = shutil.get_terminal_size()
        lines = build_screen(self.state, self.warnings, self.style, width, height, self.selected, self.message, question, self.is_help)
        sys.stdout.write("\x1b[H" + "\r\n".join(f"{line}\x1b[K" for line in lines))
        sys.stdout.flush()

    def print_once(self, width, height):
        """Print the screen once, as text."""
        self.probes = {"container": read_container(self.settings), "rosbridge": is_port_open(ROSBRIDGE_PORT), "machine": self.machine_reader.read()}
        self.refresh()
        print("\n".join(line.rstrip() for line in build_screen(self.state, self.warnings, self.style, width, height, selected=-1)))

    @contextlib.contextmanager
    def _screen(self):
        """Take the whole terminal, one key at a time, and give it back whatever happens."""
        attributes = termios.tcgetattr(sys.stdin)
        try:
            tty.setcbreak(sys.stdin)
            sys.stdout.write("\x1b[?1049h\x1b[?25l\x1b[2J")
            yield
        finally:
            sys.stdout.write("\x1b[?25h\x1b[?1049l")
            sys.stdout.flush()
            termios.tcsetattr(sys.stdin, termios.TCSADRAIN, attributes)

    def _read_key(self, timeout):
        """Return the next key, or None when none comes in time, and keep the keys that came with it for the next calls."""
        if not self.typed:
            if not select.select([sys.stdin], [], [], timeout)[0]:
                return None
            self.typed = os.read(sys.stdin.fileno(), 1024)
            if not self.typed:  # The terminal is gone.
                raise SystemExit(0)
        for sequence, key in KEY_SEQUENCES.items():
            if self.typed.startswith(sequence):
                self.typed = self.typed[len(sequence):]
                return key
        key, self.typed = self.typed[:1], self.typed[1:]
        return key.decode(errors="replace")

    def _ask(self, question, answer):
        """Return whether a person typed the answer, where any other text or 'Escape' means no."""
        typed = ""
        while True:
            self.draw(f"{question} {typed}")
            key = self._read_key(REFRESH_SECONDS)
            if key is None:
                self.refresh()
            elif key == "enter":
                return typed == answer
            elif key == "\x1b":
                return False
            elif key in ("\x7f", "\b"):
                typed = typed[:-1]
            elif key.isprintable():
                typed += key

    def _run(self, action, success):
        """Run an action, say what came of it, and return whether it happened."""
        try:
            action()
            self.message = success
            return True
        except ControlError as error:
            self.message = str(error)
            return False
        finally:
            self.refresh()

    def _start(self, pane, mode):
        if pane["state"] not in READY_STATES:
            self.message = f"Pane {pane['number']} is {pane['state']}, so it cannot start."
            return
        is_person_beside = False
        if mode in pane["needs_person"]:
            self.message = f"{self.control.explain_risk(pane, mode)}."
            if not self._ask("Type 'yes' if a person is beside the robot now:", "yes"):
                self.message = f"Pane {pane['number']} stays as it is."
                return
            is_person_beside = True
        self._run(lambda: self.control.start(pane["pane"], mode, is_person_beside, is_watched=False), f"Pane {pane['number']} started as {mode}.")

    def _go_to(self, pane):
        run_command("tmux", "select-window", "-t", f"={self.settings.session}:{pane['window']}")
        run_command("tmux", "select-pane", "-t", pane["tmux_pane"])
        if self.publisher:
            return
        if os.environ.get("TMUX"):
            run_command("tmux", "switch-client", "-t", f"={self.settings.session}")
        else:
            self._leave_screen_for(["tmux", "attach-session", "-t", f"={self.settings.session}"])

    def _leave_screen_for(self, command):
        attributes = termios.tcgetattr(sys.stdin)
        sys.stdout.write("\x1b[?25h\x1b[?1049l")
        sys.stdout.flush()
        try:
            subprocess.run(command, check=False)
        finally:
            termios.tcsetattr(sys.stdin, termios.TCSADRAIN, attributes)
            sys.stdout.write("\x1b[?1049h\x1b[?25l\x1b[2J")

    def handle_key(self, key):
        """Do what a key asks for, and return whether the dashboard goes on."""
        self.message = None
        if self.is_help:
            self.is_help = False
            return True
        if key == "q":
            return False
        if key == "?":
            self.is_help = True
        if key in ("l", "r", "s", "a", "p", "Q"):  # Act on what the panes do now, not on what the screen shows.
            self.refresh()
            names = [pane["pane"] for pane in self.state["panes"]]
            if key != "Q" and self.selected_name and self.selected_name not in names:  # Never act on the pane that took its place.
                self.message = "The selected pane is gone, so nothing was done."
                self.selected_name = names[self.selected] if names else None
                return True
        panes = self.state["panes"]
        if not panes:
            return True
        pane = panes[self.selected]
        if key in ("j", "k"):
            self.selected = (self.selected + (1 if key == "j" else -1)) % len(panes)
            self.selected_name = panes[self.selected]["pane"]
        elif key == "enter":
            self._go_to(pane)
        elif key == "Q":
            running = [pane["pane"] for pane in panes if pane["state"] in RUNNING_STATES]
            if self._ask(f"Stop {len(running)} launch files and close the session? Type 'yes':", "yes"):
                self.message = "Stopping every launch file..."
                self.draw()
                # The tab closes with its session, but stays with the reason when the session does.
                return not self._run(self.control.close, "The session is closed.") or self.publisher is None
        elif key in ("l", "r", "s", "a", "g", "p") and pane["kind"] != "launch":
            self.message = f"Pane {pane['number']} is a shell, so go to it with Enter."
        elif key in ("l", "r"):
            self._start(pane, {"l": "local", "r": "remote"}[key])
        elif key == "s":
            if pane["state"] == "stopping" or self.control.is_interrupted(pane):
                if self._ask(f"Pane {pane['number']} seems to stop already. Type 'yes' to press Ctrl+C once more:", "yes"):
                    self._run(lambda: self.control.stop(pane["pane"], wait=False, is_key_repeated=True), f"Pane {pane['number']} got Ctrl+C once more.")
            elif pane["state"] in RUNNING_STATES:
                self._run(lambda: self.control.stop(pane["pane"], wait=False), f"Pane {pane['number']} stops.")
            else:
                self.message = f"Pane {pane['number']} does not run."
        elif key == "a":
            if pane["state"] in RUNNING_STATES:
                self.message = f"Stopping pane {pane['number']}..."
                self.draw()
                if self._run(lambda: self.control.stop(pane["pane"]), None):
                    pane = next((now for now in self.state["panes"] if now["pane"] == pane["pane"]), None)
            if pane and not self.message:
                self._start(pane, pane["mode"] or "local")
        elif key == "g":
            log_path = self.settings.root_dir / pane["log"]
            if log_path.exists() and shutil.which("less"):
                self._leave_screen_for(["less", "-R", "+G", str(log_path)])
            else:
                self.message = f"The log is in '{pane['log']}'."
        elif key == "p":
            self._run(lambda: self.control.reopen(pane["pane"]), f"Pane {pane['number']} opens again.")
        return True

    def run(self):
        """Show the screen until a person leaves it or the terminal closes."""
        for name in (signal.SIGHUP, signal.SIGTERM):
            signal.signal(name, lambda *_: sys.exit(0))
        stop_event = threading.Event()
        threading.Thread(target=self._probe, args=(stop_event,), daemon=True).start()
        try:
            with self._screen():
                self.refresh()
                next_refresh = time.monotonic() + REFRESH_SECONDS
                while True:
                    self.draw()
                    key = self._read_key(max(0, next_refresh - time.monotonic()))
                    if key is not None and not self.handle_key(key):
                        return
                    if time.monotonic() >= next_refresh:
                        self.refresh()
                        next_refresh = time.monotonic() + REFRESH_SECONDS
        except KeyboardInterrupt:
            return
        finally:
            stop_event.set()
            if self.publisher:
                self.publisher.clear()
