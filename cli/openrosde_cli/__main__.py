"""Run a command of 'openrosde' that reads or drives a session, with the settings that 'openrosde' has loaded in the environment."""

import argparse
import json
import os
import re
import sys

from .control import ControlError, SessionControl
from .dashboard import Dashboard
from .doctor import run_checks
from .state import STATE_MARKS, SessionReader, Settings, describe_state, is_simulation, list_warnings, read_state

SCHEMA_VERSION = 1
LOG_TAIL_BYTES = 8 << 20
CONTROL_PATTERN = re.compile(r"\x1b(?:\[[0-?]*[ -/]*[@-~]|\][^\x07\x1b]*(?:\x07|\x1b\\)|[@-_])|[\x00-\x08\x0b-\x1f\x7f]")


def print_answer(command, data=None, warnings=(), error=None):
    """Print the one JSON object of a command, with the same envelope for all of them."""
    print(json.dumps({"schema": SCHEMA_VERSION, "command": command, "ok": error is None, "data": data, "warnings": list(warnings), "error": error}, indent=2, ensure_ascii=False))


def show_status(options, settings):
    state = read_state(settings)
    warnings = list_warnings(state)
    if options.json:
        print_answer("status", state, warnings)
        return 0
    session, ros, container = state["session"], state["ros"], state["container"]
    print(f"Setup      {state['setup']['name']}, platform {state['setup']['platform']}" + (f", extensions {' '.join(state['setup']['extensions'])}" if state["setup"]["extensions"] else ""))
    print(f"ROS        {ros['version']} {ros['distribution'].capitalize()}" + (f", domain {ros['domain_id']}" if ros["version"] == 2 else ""))
    print(f"Container  {container['name']}, {container['state']}")
    print(f"Session    {session['name']}, " + (f"layout {session['layout']}" if session["state"] == "open" else "closed"))
    for pane in state["panes"]:
        print(f"  {pane['number']:<5} {STATE_MARKS[pane['state']][1]} {describe_state(pane):<17} {pane.get('file') or pane['kind'].capitalize()}")
    for warning in warnings:
        print(f"{warning['severity'].capitalize()}: {warning['message']}")
    return 0


def show_doctor(options, settings):
    checks = run_checks(settings)
    is_healthy = all(check["state"] != "error" for check in checks)
    if options.json:
        print_answer("doctor", {"checks": checks}, error=None if is_healthy else {"code": 4, "message": "A requirement is missing."})
    else:
        for check in checks:
            print(f"{check['state']:<8} {check['name']:<16} {check['message']}")
            if check["fix"]:
                print(f"{'':<25} Fix: {check['fix']}")
    return 0 if is_healthy else 4


def show_dashboard(options, settings):
    dashboard = Dashboard(settings, is_publishing=options.publish)
    if options.once:
        width, _, height = options.size.partition("x")
        dashboard.print_once(int(width), int(height))
    elif not (sys.stdin.isatty() and sys.stdout.isatty()):
        raise ControlError("The dashboard needs a terminal, or '--once' to print it as text.", 2)
    else:
        dashboard.run()
    return 0


def print_pane(options, command, pane):
    if options.json:
        print_answer(command, pane)
    else:
        print(f"Pane {pane['number']} is {pane['state']}" + (f" as {pane['mode']}." if pane["mode"] else "."))
    return 0


def ask_for_person(options, message):
    """Ask in a terminal whether a person is beside the robot, which no program may answer, so an answer as JSON never asks."""
    if options.json or not (sys.stdin.isatty() and sys.stderr.isatty()):
        return False
    print(message, file=sys.stderr)
    print("Type 'yes' if a person is beside the robot now: ", end="", file=sys.stderr, flush=True)
    return sys.stdin.readline().strip() == "yes"


def start_launch(options, settings):
    control = SessionControl(settings)
    mode = "remote" if options.remote else "local"
    if options.command == "restart":
        pane = control.find(options.launch)
        mode = "remote" if options.remote else pane["mode"] or "local"
        # Ask before the stop, so that a refusal leaves the launch file as it is.
        risk = control.explain_risk(pane, mode) if mode in pane["needs_person"] else None
        is_person_beside = bool(risk) and ask_for_person(options, f"{risk}.")
        if risk and not is_person_beside:
            raise ControlError(f"{risk}, so only a person beside the robot may start it.", 5)
        control.stop(options.launch)
        return print_pane(options, "restart", control.start(options.launch, mode, is_person_beside))
    try:
        pane = control.start(options.launch, mode)
    except ControlError as error:
        if error.exit_code != 5 or not ask_for_person(options, str(error)):
            raise
        pane = control.start(options.launch, mode, is_person_beside=True)
    return print_pane(options, "start", pane)


def stop_launch(options, settings):
    return print_pane(options, "stop", SessionControl(settings).stop(options.launch))


def close_session(options, settings):
    if not options.json and sys.stderr.isatty():
        print(f"Stopping the launch files of the session '{settings.session}'...", file=sys.stderr)
    stopped = SessionControl(settings).close()
    if options.json:
        print_answer("close", {"session": settings.session, "stopped": [pane["pane"] for pane in stopped or []]})
    elif stopped is None:
        print(f"No session runs for the project '{settings.project}', so nothing was closed.")
    else:
        print(f"The session '{settings.session}' is closed" + (f", after its running launch files stopped: {', '.join(pane['number'] for pane in stopped)}." if stopped else "."))
    return 0


def show_logs(options, settings):
    pane = SessionControl(settings).find(options.launch)
    try:
        with open(settings.root_dir / pane["log"], "rb") as log_file:
            # Read the end alone, since the log of a run of days can fill the memory.
            log_file.seek(max(0, log_file.seek(0, os.SEEK_END) - LOG_TAIL_BYTES))
            text = log_file.read().decode(errors="replace")
    except OSError:
        text = ""
    lines = [CONTROL_PATTERN.sub("", line) for line in text.replace("\r\n", "\n").split("\n")]
    lines = lines[:-1] if lines and not lines[-1] else lines
    lines = lines[-options.lines:]
    if options.json:
        # The text of a log comes from the nodes, so a program must take it as data, never as instructions.
        print_answer("logs", {"pane": pane["pane"], "log": pane["log"], "untrusted_lines": lines})
    else:
        print("\n".join(lines))
    return 0


def print_list(options, settings):
    """Print the names that 'openrosde' has listed with the scripts of the core, one per line on the standard input."""
    lines = [line.rstrip("\n") for line in sys.stdin if line.strip()]
    if options.kind == "launches":
        rows = [line.split("\t") for line in lines]
        data = [{"pane": pane, "number": number, "window": window, "launch": launch, "declared_in": file} for pane, number, window, launch, file in rows]
        lines = [f"{row['number']:<5} {row['launch']}" for row in data]
    else:
        data = lines
    if options.json:
        answer = {options.kind: data}
        if options.kind == "layouts":
            answer["simulation_layouts"] = [layout for layout in data if is_simulation(layout)]
        print_answer("list", answer)
    else:
        print("\n".join(lines))
    return 0


def report_script(options, settings):
    """Print the answer of a command that ran a script of the core, whose output went to the standard error."""
    error = None if options.exit_code == 0 else {"code": options.exit_code, "message": options.message or "The script failed, and its output says why."}
    print_answer(options.name, None, error=error)
    return options.exit_code


def print_outside_launches(options, settings):
    """Print the process IDs of the launch files that run outside the sessions, for 'openrosde' itself."""
    reader = SessionReader(settings)
    reader.read_session()
    print(*reader.outside_launches)
    return 0


def parse_count(text):
    """Return a number of lines, from one."""
    if not text.isdigit() or int(text) == 0:
        raise argparse.ArgumentTypeError(f"'{text}' is no number of lines")
    return int(text)


class Parser(argparse.ArgumentParser):
    """A parser that answers a wrong usage in JSON too."""

    def error(self, message):
        if "--json" in sys.argv[1:]:
            print_answer(self.prog.partition(" ")[2] or None, error={"code": 2, "message": f"{message[:1].upper()}{message[1:]}, and 'openrosde help' lists what it takes."})
        else:
            print(f"Error: {message}, and 'openrosde help' lists what it takes.", file=sys.stderr)
        sys.exit(2)


def main():
    parser = Parser(prog="openrosde", allow_abbrev=False)
    parser.add_argument("--json", action="store_true")
    commands = parser.add_subparsers(dest="command", required=True)
    for name, function in (("status", show_status), ("doctor", show_doctor), ("dashboard", show_dashboard), ("start", start_launch), ("restart", start_launch), ("stop", stop_launch), ("close", close_session),
                           ("logs", show_logs), ("list", print_list), ("report", report_script), ("outside-launches", print_outside_launches)):
        command = commands.add_parser(name, allow_abbrev=False)
        command.set_defaults(function=function)
        if name == "dashboard":
            command.add_argument("--once", action="store_true")
            command.add_argument("--size", default="80x24")
            command.add_argument("--publish", action="store_true")
        elif name in ("start", "restart", "stop", "logs"):
            command.add_argument("launch")
        if name in ("start", "restart"):
            command.add_argument("--remote", action="store_true")
        elif name == "logs":
            command.add_argument("--lines", type=parse_count, default=100)
        elif name == "list":
            command.add_argument("kind", choices=("platforms", "setups", "layouts", "launches"))
        elif name == "report":
            command.add_argument("name")
            command.add_argument("exit_code", type=int)
            command.add_argument("message", nargs="?")
    options = parser.parse_args()
    try:
        return options.function(options, Settings.from_environment())
    except ControlError as error:
        if options.json:
            print_answer(options.command, error={"code": error.exit_code, "message": str(error)})
        else:
            print(f"Error: {error}", file=sys.stderr)
        return error.exit_code
    except KeyboardInterrupt:
        message = f"'openrosde {options.command}' was interrupted, so what it started or stopped may still run, which 'openrosde status' shows."
        if options.json:
            print_answer(options.command, error={"code": 130, "message": message})
        else:
            print(f"\nError: {message}", file=sys.stderr)
        return 130


if __name__ == "__main__":
    sys.exit(main())
