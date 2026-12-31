"""Start and stop the launch files of a session, by pressing the keys that a person would press in their panes.

A launch file so starts in its usual pane, where a person sees it and stops it with 'Ctrl+C' as always.
A key only goes to a pane whose state allows it, read again right before, since it would type into a running program otherwise.
"""

import subprocess
import time

from .state import READY_STATES, RUNNING_STATES, SessionReader, needs_person, run_command

START_KEYS = {"local": "l", "remote": "r"}
START_TIMEOUT = 10
# Seconds to watch a launch file that has started, since 'ros2 launch' takes one to end when it finds no package.
START_WATCH = 3
READY_TIMEOUT = 5  # For the shell of a pane that has just opened.
STOP_TIMEOUT = 45
# Seconds to leave a launch file that a person seems to have stopped already, before the key is pressed once more.
STOP_PATIENCE = 15


class ControlError(Exception):
    """An action that did not happen, with the exit code of 'openrosde' for it."""

    def __init__(self, message, exit_code=1):
        super().__init__(message)
        self.exit_code = exit_code


class SessionControl:
    """The actions on the panes of the session of a project."""

    def __init__(self, settings):
        self.settings = settings
        self.reader = SessionReader(settings)
        # The runs that got 'Ctrl+C' from here, since a second one could interrupt a driver that stops its robot.
        self.interrupted_runs = set()

    def read(self):
        """Return the layout and the panes of the running session."""
        session = self.reader.read_session()
        if not session:
            self._refuse_lost_launches()
            raise ControlError(f"No session runs for the project '{self.settings.project}'.")
        return session["layout"], self.reader.read_panes(session["layout"])

    def find(self, name):
        """Return the pane with a launch file that a name gives, such as '1.1', 'robot.1', or the name of its launch file, with or without its extension."""
        _, panes = self.read()
        launches = [pane for pane in panes if pane["kind"] == "launch"]
        matches = [pane for pane in launches if name in (pane["number"], pane["pane"], pane["file"], f"{pane['package']}:{pane['file']}", pane["file"].partition(".")[0])]
        if not matches:
            self._refuse_lost_launches(name.rpartition(":")[2])
            raise ControlError(f"No pane of the session holds '{name}', only: " + ", ".join(f"{pane['number']} ({pane['file']})" for pane in launches) + ".", 2)
        if len(matches) > 1:
            raise ControlError(f"Several panes hold '{name}', so name one of them: " + ", ".join(pane["number"] for pane in matches) + ".", 2)
        return matches[0]

    def send_key(self, pane, key):
        """Press a key in a pane, once it has left the copy mode, which would take the key otherwise."""
        if run_command("tmux", "display-message", "-p", "-t", pane["tmux_pane"], "#{pane_in_mode}") not in (None, "0"):
            run_command("tmux", "send-keys", "-t", pane["tmux_pane"], "-X", "cancel")
        if run_command("tmux", "send-keys", "-t", pane["tmux_pane"], key) is None:
            raise ControlError(f"'tmux' could not reach the pane {pane['number']}.")

    def wait_for(self, name, states, timeout):
        """Return a pane once it reaches one of the states, or None when it does not in time."""
        deadline = time.monotonic() + timeout
        while time.monotonic() < deadline:
            pane = self.find(name)
            if pane["state"] in states:
                return pane
            time.sleep(0.2)
        return None

    def explain_risk(self, pane, mode):
        """Say why a person must agree before the launch file of a pane starts, since a simulation may only need one because of what runs beside it."""
        layout, _ = self.read()
        if needs_person(layout, pane["pane"], pane["file"], mode, False):
            return f"Pane {pane['number']} can reach a real robot as {mode}"
        if self.reader.outside_launches:
            return f"Pane {pane['number']} is a simulation, but a launch file outside the sessions may drive a real robot, process " + ", ".join(map(str, self.reader.outside_launches))
        if self.reader.is_robot_session_open:
            return f"Pane {pane['number']} is a simulation, but another session on this machine may drive a real robot"
        return f"Pane {pane['number']} is a simulation, but another launch file of its session may drive a real robot"

    def start(self, name, mode, is_person_beside=False, is_watched=True):
        """Start the launch file of a pane that waits at its prompt, or is about to, and return the pane once it runs, or once it still runs after some seconds when it is watched."""
        pane = self.find(name)
        if mode in pane["needs_person"] and not is_person_beside:
            raise ControlError(f"{self.explain_risk(pane, mode)}, so only a person beside the robot may start it.", 5)
        if pane["state"] == "starting" and self.wait_for(pane["pane"], READY_STATES + RUNNING_STATES + ("closed",), READY_TIMEOUT):
            return self.start(pane["pane"], mode, is_person_beside, is_watched)
        if pane["state"] in RUNNING_STATES:
            return pane
        if pane["state"] not in READY_STATES:
            raise ControlError(f"Pane {pane['number']} is {pane['state']}, so it cannot start.")
        self._refuse_lost_launches(pane["pane"], pane["file"])
        run_count = pane["run_count"]
        self.send_key(pane, START_KEYS[mode])
        deadline = time.monotonic() + START_TIMEOUT
        watch_end = None
        while time.monotonic() < deadline:
            pane = self.find(pane["pane"])
            if pane["run_count"] > run_count:
                if pane["state"] in ("failed", "closed") or (pane["state"] == "stopping" and pane["dead_nodes"]):
                    raise ControlError(f"Pane {pane['number']} started and failed at once, and 'openrosde logs {pane['number']}' shows why.")
                watch_end = watch_end or time.monotonic() + (START_WATCH if is_watched else 0)
                if pane["state"] not in RUNNING_STATES or time.monotonic() >= watch_end:
                    return pane
                deadline = watch_end + 1
            time.sleep(0.2)
        raise ControlError(f"Pane {pane['number']} did not start within {START_TIMEOUT} seconds.")

    def stop(self, name, wait=True, is_key_repeated=False):
        """Stop the launch file of a pane with 'Ctrl+C', and return the pane once it is back at its prompt.

        A launch file that stops already keeps its time to do so, unless the key is to be repeated.
        """
        pane = self.find(name)
        if pane["state"] not in RUNNING_STATES:
            self._refuse_lost_launches(pane["pane"], pane["file"])
            return pane
        if is_key_repeated:
            self.send_key(pane, "C-c")
        elif pane["state"] != "stopping":
            self._interrupt(pane)
        if not wait:
            return pane
        stopped = None
        if self._get_run(pane) not in self.interrupted_runs:  # A person pressed the key, or the log only looks so.
            stopped = self.wait_for(pane["pane"], READY_STATES + ("closed",), STOP_PATIENCE)
            if not stopped:
                self._interrupt(pane)
        stopped = stopped or self.wait_for(pane["pane"], READY_STATES + ("closed",), STOP_TIMEOUT)
        if not stopped:
            raise ControlError(f"Pane {pane['number']} did not stop within {STOP_TIMEOUT} seconds.")
        return stopped

    def _refuse_lost_launches(self, *names):
        """Raise an error while a launch file runs on without its pane, where no key reaches it any more, among the panes and the launch files given by their names or all of them.

        The signal of its advice goes to the whole process group, as 'Ctrl+C' does, since 'ros2 launch' leaves its nodes for five seconds when it gets the signal alone.
        """
        if not self.reader.outside_launches:
            return
        container_id = run_command("docker", "inspect", "--format", "{{.Id}}", self.settings.container)
        lost = {key: groups for key, groups in self.reader.find_lost_launches(container_id).items() if not names or not set(names).isdisjoint((*key, key[1].partition(".")[0]))}
        if lost:
            launches = " and ".join(sorted({f"'{file}'" for _, file in lost}))
            groups = " ".join(f"-{group}" for group in sorted({group for groups in lost.values() for group in groups}))
            raise ControlError(f"The launch file {launches} runs on without its pane, so stop it with 'docker exec {self.settings.container} kill -INT -- {groups}' first.")

    def is_interrupted(self, pane):
        """Tell whether the run of a pane got 'Ctrl+C' from here and runs on, such as a driver that hangs without a line in its log."""
        return pane["state"] in RUNNING_STATES and self._get_run(pane) in self.interrupted_runs

    def _interrupt(self, pane):
        """Press 'Ctrl+C' in a pane, once for each run of its launch file."""
        if self._get_run(pane) not in self.interrupted_runs:
            self.send_key(pane, "C-c")
            self.interrupted_runs.add(self._get_run(pane))

    def _get_run(self, pane):
        """Return what tells a run from every other one, with its start, since a pane that opens again counts its runs from one again."""
        return pane["pane"], pane["run_count"], pane["started_at"]

    def reopen(self, name):
        """Run the command of a closed pane again, which brings its prompt back."""
        pane = self.find(name)
        if pane["state"] != "closed":
            raise ControlError(f"Pane {pane['number']} is {pane['state']}, not closed.")
        self._refuse_lost_launches(pane["pane"], pane["file"])
        if run_command("tmux", "respawn-pane", "-k", "-t", pane["tmux_pane"]) is None:
            raise ControlError(f"'tmux' could not open the pane {pane['number']} again.")

    def close(self):
        """Stop every launch file, the first pane last, since its launch file started the ROS 1 master most often, then close the session, and return the panes whose launch file ran, or None without a session."""
        if not self.reader.read_session():
            self._refuse_lost_launches()
            return None
        _, panes = self.read()
        running = [pane for pane in panes if pane["state"] in RUNNING_STATES]
        for pane in running[1:]:
            self.stop(pane["pane"], wait=False)
        for pane in running[1:] + running[:1]:
            self.stop(pane["pane"])
        self.read()
        self._refuse_lost_launches()
        # The shells of the panes would stay in the container, since the end of 'docker exec' does not end them, so end them while the dashboard, whose tab closes with the session, can still do it.
        script = "docker/openrosde-base/scripts/end-session-shells.bash"
        run_command("docker", "exec", self.settings.container, "bash", "-c", f'exec bash "${{OPENROSDE_CONTAINER_ROOT_DIR}}/{script}" "$1"', "bash", self.settings.session, timeout=10)
        subprocess.run(["tmux", "kill-session", "-t", f"={self.settings.session}"], stdin=subprocess.DEVNULL, check=False)
        return running
