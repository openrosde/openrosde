"""Collect the state of a session from the one owner of each fact.

'tmux' knows which panes exist, the state file of a pane what its launch file does, the log of a pane which nodes died, Docker the container, and the kernel the ports and the load of this machine.
Nothing here changes any of them.
"""

import json
import os
import re
import shutil
import subprocess
import time
from dataclasses import dataclass
from datetime import datetime
from pathlib import Path

ROSBRIDGE_PORT = 9090

# Names of the simulators, of which one ends the name of every layout that runs in simulation, the same as 'OPENROSDE_SIMULATOR_NAMES' of 'scripts/load-session-panes.bash'.
SIMULATOR_NAMES = ("gazebo", "mujoco", "simulation")

# The mark and the word of every state, with the mark of a terminal without UTF-8, from the worst to the calmest, which is how a tab picks the one it shows.
STATE_MARKS = {
    "failed": ("✗", "X"),
    "degraded": ("!", "!"),
    "closed": ("×", "x"),
    "stopping": ("◌", "~"),
    "running": ("▸", ">"),
    "starting": ("·", "."),
    "waiting": ("◌", "o"),
    "finished": ("✓", "v"),
    "shell": ("$", "$"),
}

# The states where a launch file runs, and those where its pane waits for a key at its prompt.
RUNNING_STATES = ("running", "degraded", "stopping")
READY_STATES = ("waiting", "finished", "failed")

# The lines of 'roslaunch' and of 'ros2 launch' about their nodes, which differ in their brackets alone.
ESCAPE_PATTERN = re.compile(rb"\x1b(?:\[[0-?]*[ -/]*[@-~]|\][^\x07\x1b]*(?:\x07|\x1b\\)|[@-_])")
DEATH_PATTERN = re.compile(rb"\[(?:ERROR\] \[)?([\w./-]+-\d+)\](?::)? process has died \[pid \d+, exit code (-?\d+)")
START_PATTERN = re.compile(rb"process\[([\w./-]+-\d+)\]: started with pid|\[INFO\] \[([\w./-]+-\d+)\]: process started with pid")
REQUIRED_PATTERN = re.compile(rb"REQUIRED process \[([\w./-]+)\] has died!|process\[([\w./-]+)\] was required: shutting down")
# The script of a pane, with the launch file that it runs, in the command line of its shell in the container.
PANE_SCRIPT_PATTERN = re.compile(r"/run-ros-launch-repeatedly\.bash (?:[^\s:]+:)?(\S+)")
SIMULATOR_PATTERN = re.compile(r"(?:^|[/ ])(?:gzserver|gz sim|gz-sim-main)(?: |$)")
# The terminal shows 'Ctrl+C' as '^C', at the start of a line or right before the next line of the launch file, while a node may print the same in a sentence, such as 'To quit, press ^C'.
INTERRUPTION_PATTERN = re.compile(rb"\] killing on exit|user interrupted with ctrl-c|(?:^|\r)\^C(?![ .,;:'\")])|\^C\[")

# What the script of a pane writes in its state file.
PANE_FILE_KEYS = {"package", "state", "mode", "run_count", "started_at", "ended_at", "exit_code", "interrupted", "process_id", "process_start"}


def describe_state(pane):
    """Return the state of a pane as a label, with the mode of a launch file that runs."""
    return pane["state"].capitalize() + (f", {pane['mode']}" if pane["state"] in RUNNING_STATES and pane.get("mode") else "")


@dataclass(frozen=True)
class Settings:
    """The settings of the active setup, as 'scripts/load-openrosde-env.bash' exports them."""

    root_dir: Path
    project: str
    container: str
    platform: str
    setup: str
    extensions: tuple
    ros_version: int
    ros_distro: str
    remote_hostname: str
    domain_id: str
    image: str
    extension_images: tuple

    @classmethod
    def from_environment(cls):
        def read(name):
            return os.environ.get(f"OPENROSDE_{name}", "")

        return cls(
            root_dir=Path(read("ROOT_DIR") or "."),
            project=read("DOCKER_PROJECT"),
            container=read("DOCKER_CONTAINER"),
            platform=read("ROBOT_PLATFORM"),
            setup=read("ROBOT_SETUP"),
            extensions=tuple(read("ROBOT_EXTENSIONS").split()),
            ros_version=int(read("ROS_VERSION") or 1),
            ros_distro=read("ROS_DISTRO"),
            remote_hostname=read("ROS_REMOTE_HOSTNAME"),
            domain_id=read("ROS2_DOMAIN_ID"),
            image=f"{read('LOCAL_IMAGE_PREFIX')}/user-devel:latest",
            extension_images=tuple(read("EXTENSION_IMAGES").split()),
        )

    @property
    def session(self):
        return f"openrosde-{self.platform}-{self.project}"

    @property
    def session_dir(self):
        return self.root_dir / ".openrosde" / "sessions" / self.session


def run_command(*command, timeout=5):
    """Return the output of a command, or None when it is missing, fails, or takes too long."""
    try:
        result = subprocess.run(command, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, timeout=timeout, check=True)
    except (OSError, subprocess.SubprocessError):
        return None
    return result.stdout.decode(errors="replace").rstrip("\n")


def is_simulation(layout):
    """Tell whether the name of a layout says that it runs in simulation, where any other layout may drive a real robot."""
    return layout.endswith(tuple(f"-{name}" for name in SIMULATOR_NAMES))


def needs_person(layout, pane, file, mode, may_robot_run):
    """Tell whether a person beside the robot must agree before a launch file starts.

    A launch file only counts as a simulation in a layout of the simulation, in the local mode, which keeps its nodes on this machine, and outside the window 'user', whose launch file can hold anything.
    The name that the pane got when it opened tells its window, since a person can rename the window or move the pane.
    A launch file whose name says 'realworld' never counts as a simulation, whatever layout holds it.
    It also needs that nothing else on this machine may drive a real robot, since both would share the ROS master or the domain.
    """
    return not (is_simulation(layout) and mode == "local" and pane.rpartition(".")[0] != "user" and "realworld" not in file and not may_robot_run)


def read_pane_file(path):
    """Return what the script of a pane wrote last, or None without a whole state file, such as before its first prompt."""
    try:
        written = json.loads(path.read_text())
    except (OSError, ValueError):
        return None
    return written if isinstance(written, dict) and PANE_FILE_KEYS <= written.keys() and written["state"] in STATE_MARKS else None


class PaneLog:
    """The nodes that died in the current run of a launch file, read from the log of its pane, which grows between two readings."""

    def __init__(self, path):
        self.path = path
        self._reset()

    def _reset(self):
        self.offset = 0
        self.rest = b""
        self.dead_nodes = {}
        self.interrupted = False

    def update(self):
        try:
            size = self.path.stat().st_size
            if size < self.offset:  # A new run has emptied the log.
                self._reset()
            if size == self.offset:
                return
            with open(self.path, "rb") as log_file:
                log_file.seek(self.offset)
                while True:
                    chunk = log_file.read(1 << 20)
                    if not chunk:
                        break
                    self.offset += len(chunk)
                    lines = (self.rest + chunk).split(b"\n")
                    self.rest = lines.pop()[-4096:]
                    for line in lines:
                        self._read_line(line)
            # A launch file that hangs after 'Ctrl+C' never ends the line that shows the key.
            if ESCAPE_PATTERN.sub(b"", self.rest).rpartition(b"\r")[2] == b"^C":
                self.interrupted = True
        except OSError:  # No log yet.
            pass

    def _read_line(self, line):
        if b"process" not in line and b"^C" not in line and b"killing on exit" not in line and b"ctrl-c" not in line:
            return
        line = ESCAPE_PATTERN.sub(b"", line)
        death = DEATH_PATTERN.search(line)
        start = START_PATTERN.search(line)
        required = REQUIRED_PATTERN.search(line)
        if required and not self.interrupted:  # The end of a node that the others need stops them all, so their own deaths are no news.
            self.dead_nodes.setdefault((required.group(1) or required.group(2)).decode(), None)
            self.interrupted = True
        elif death and not self.interrupted:  # A node that ends after 'Ctrl+C' is part of a normal stop.
            self.dead_nodes[death.group(1).decode()] = int(death.group(2))
        elif start:  # A node that starts again after its death is back.
            self.dead_nodes.pop((start.group(1) or start.group(2)).decode(), None)
        elif INTERRUPTION_PATTERN.search(line):
            self.interrupted = True


def is_process_alive(process_id, process_start):
    """Tell whether the script of a pane still runs, from its process ID, which the container shares with the host, and its start time.

    A machine without '/proc', such as a Mac, cannot tell, so the pane keeps the state it wrote last.
    """
    if not Path("/proc/self/stat").exists() or not process_id:
        return True
    try:
        fields = Path(f"/proc/{process_id}/stat").read_text(errors="replace").rpartition(") ")[2].split()
    except OSError:
        return False
    return process_start is None or int(fields[19]) == process_start


def read_command(process_id):
    """Return the command line of a process with a space between its arguments, or an empty text once it has ended."""
    try:
        return Path(f"/proc/{process_id}/cmdline").read_bytes().decode(errors="replace").replace("\0", " ")
    except OSError:
        return ""


def is_in_container(process_id, container_id):
    """Tell whether a process runs in a container."""
    try:
        return bool(container_id) and container_id in Path(f"/proc/{process_id}/cgroup").read_text()
    except OSError:
        return False


def is_launch_command(arguments):
    """Tell whether the command line of a process is 'roslaunch' or 'ros2 launch', which Python runs, or the shell for a stand-in."""
    names = [os.path.basename(argument) for argument in arguments]
    if names and re.match(r"python|bash$|sh$", names[0]):
        names = names[1:]
    return names[:1] == ["roslaunch"] or names[:2] == ["ros2", "launch"]


def find_process_group(process_id):
    """Return the ID of the process group of a process, which 'Ctrl+C' reaches as a whole, or None once the process has ended."""
    try:
        return os.getpgid(process_id)
    except OSError:
        return None


def find_launches():
    """Return the process IDs of the launch files that run on this machine, each with the set of its own process ID and those of its parents.

    The containers share their processes with the host, and a machine without '/proc', such as a Mac, shows none.
    """
    def find_parents(process_id):
        while process_id > 1:
            yield process_id
            process_id = int(Path(f"/proc/{process_id}/stat").read_text(errors="replace").rpartition(") ")[2].split()[1])

    launches = {}
    for path in Path("/proc").glob("[0-9]*"):
        try:
            if is_launch_command((path / "cmdline").read_bytes().decode(errors="replace").split("\0")):
                launches[int(path.name)] = set(find_parents(int(path.name)))
        except (OSError, ValueError, IndexError):  # The process has ended meanwhile.
            continue
    return dict(sorted(launches.items()))


def find_left_simulators(container_id):
    """Return the process IDs of the servers of Gazebo that run in a container, which can outlive the launch file that started them."""
    return sorted(int(path.name) for path in Path("/proc").glob("[0-9]*") if SIMULATOR_PATTERN.search(read_command(path.name)) and is_in_container(path.name, container_id))


def format_time(seconds):
    """Return a time in seconds since the epoch as ISO 8601 with the time zone of this machine."""
    return None if seconds is None else datetime.fromtimestamp(int(seconds)).astimezone().isoformat()


class SessionReader:
    """The state of the session of a project, read again at each call, with the logs read on from where they were."""

    def __init__(self, settings):
        self.settings = settings
        self.logs = {}
        self.is_robot_session_open = False
        self.outside_launches = []
        self.other_bridges = []
        # The launch files with their parents, the states of the panes of this session that are gone, and the scripts of the open panes, which tell a launch file that runs on without its pane.
        self.launches = {}
        self.lost_panes = {}
        self.open_scripts = set()

    def read_session(self):
        """Return the session, or None when it does not run, and remember whether another one may drive a real robot, and which launch files run outside the panes.

        Such a launch file may drive a real robot unseen, as one that 'tmux kill-session' left in the container, one from a shell, the shell of a pane included, or one of another user.
        One whose pane is gone, such as after 'tmux kill-pane' or the end of its 'docker exec', counts too.
        """
        output = run_command("tmux", "list-sessions", "-F", "#{session_name}|#{session_created}|#{session_attached}|#{@openrosde-layout}|#{session_path}")
        rows = {row[0]: row[1:] for row in (line.split("|", 4) for line in (output or "").splitlines()) if len(row) == 5}
        output = run_command("tmux", "list-panes", "-a", "-F", "#{session_name}|#{@openrosde-pane}|#{pane_dead}")
        open_panes = {tuple(line.split("|")[:2]) for line in (output or "").splitlines() if not line.endswith("|1")}
        # A pane that runs no launch file of its own may hold a shell with one, which counts as outside.
        running, scripts = {}, {}
        for name, row in rows.items():
            for path in Path(row[3], ".openrosde", "sessions", name, "panes").glob("*.json"):
                written = read_pane_file(path)
                if written and is_process_alive(written["process_id"], written["process_start"]):
                    scripts[name, path.stem] = written["process_id"]
                    if written["state"] == "running":
                        running[name, path.stem] = written
        self.launches = find_launches()
        pane_processes = {written["process_id"] for key, written in running.items() if key in open_panes}
        self.outside_launches = [process_id for process_id, parents in self.launches.items() if parents.isdisjoint(pane_processes)]
        self.lost_panes = {pane: written for (name, pane), written in running.items() if name == self.settings.session and (name, pane) not in open_panes}
        self.open_scripts = {process_id for key, process_id in scripts.items() if key in open_panes}
        own_processes = {process_id for (name, pane), process_id in scripts.items() if name == self.settings.session and (name, pane) in open_panes}
        self.other_bridges = [process_id for process_id, parents in self.launches.items() if parents.isdisjoint(own_processes) and "rosbridge" in read_command(process_id)]
        # A session of OpenRoSDE without a layout, such as one that still opens, may drive a real robot too, and so may a launch file that needed a person in the layout of a simulation.
        self.is_robot_session_open = any(
            not is_simulation(row[2]) for name, row in rows.items() if name != self.settings.session and (row[2] or name.startswith("openrosde-"))
        ) or any(needs_person(rows[name][2], pane, str(written.get("file")), written["mode"], False) for (name, pane), written in running.items() if name != self.settings.session)
        if not rows.get(self.settings.session, ("", "", ""))[2]:
            return None
        created, attached, layout, _ = rows[self.settings.session]
        return {"name": self.settings.session, "state": "open", "layout": layout, "started_at": format_time(created), "attached_clients": int(attached)}

    def find_lost_launches(self, container_id):
        """Return the process groups of the launch files of the last reading that run on without their pane, by the name of the pane, or None, and that of the launch file.

        The state of a pane names it, until 'tmux kill-session' removes the session and a new one writes its own states, after which the script of the pane tells, as long as it runs in the container of the project.
        """
        lost = {}
        for process_id in self.outside_launches:
            parents = self.launches[process_id]
            key = next(((pane, str(written.get("file"))) for pane, written in self.lost_panes.items() if written["process_id"] in parents), None)
            if not key and parents.isdisjoint(self.open_scripts) and is_in_container(process_id, container_id):
                scripts = [PANE_SCRIPT_PATTERN.search(read_command(parent)) for parent in parents if self._is_pane_script(parent)]
                key = next(((None, script.group(1)) for script in scripts if script), None)
            group = find_process_group(process_id)
            if key and group:
                lost.setdefault(key, []).append(group)
        return lost

    def _is_pane_script(self, process_id):
        """Tell whether a process of the container began in a pane, whose environment names its state file, unlike a launch file in the terminal of a person."""
        return run_command("docker", "exec", self.settings.container, "grep", "-qz", "^OPENROSDE_PANE_STATE_FILE=", f"/proc/{process_id}/environ") is not None

    def read_panes(self, layout):
        """Return the panes of the session that 'RUN-TMUX-SESSION.bash' named, in the order of their windows."""
        output = run_command(
            "tmux", "list-panes", "-s", "-t", f"={self.settings.session}", "-F",
            "#{window_index}|#{pane_index}|#{pane_id}|#{pane_dead}|#{window_name}|#{@openrosde-pane}|#{@openrosde-number}|#{@openrosde-launch}")
        rows = [line.split("|", 7) for line in (output or "").splitlines()]
        rows = sorted((row for row in rows if len(row) == 8 and row[5]), key=lambda row: (int(row[0]), int(row[1])))
        panes = [self._read_pane(layout, *row[2:]) for row in rows]
        # A launch file that needed a person may drive a real robot, on the same ROS master or domain as every other pane.
        launches = [pane for pane in panes if pane["kind"] == "launch"]
        if any(pane["state"] in RUNNING_STATES and pane["mode"] in pane["needs_person"] for pane in launches):
            for pane in launches:
                pane["needs_person"] = ["local", "remote"]
        return panes

    def _read_pane(self, layout, tmux_pane, dead, window, name, number, launch):
        pane = {"pane": name, "number": number or name, "window": window, "tmux_pane": tmux_pane, "kind": launch if launch in ("shell", "host") else "launch"}
        if pane["kind"] != "launch":
            return {**pane, "state": "closed" if dead == "1" else "shell"}
        target, *arguments = launch.split()
        package, _, file = target.rpartition(":")
        pane.update(
            package=package or None, file=file, arguments=arguments, state="starting", mode=None, run_count=0, started_at=None, ended_at=None, exit_code=None, dead_nodes=[],
            needs_person=[mode for mode in ("local", "remote") if needs_person(layout, name, file, mode, self.is_robot_session_open or self.outside_launches)],
            log=str((self.settings.session_dir / "logs" / f"{name}.log").relative_to(self.settings.root_dir)))
        written = read_pane_file(self.settings.session_dir / "panes" / f"{name}.json")
        if written:
            # Read the log of another run from its start, since a pane that opens again counts its runs from one again.
            run = (written["process_id"], written["run_count"], written["started_at"])
            if name not in self.logs or self.logs[name][0] != run:
                self.logs[name] = (run, PaneLog(self.settings.session_dir / "logs" / f"{name}.log"))
            log = self.logs[name][1]
            log.update()
            pane.update({key: written[key] for key in ("package", "state", "mode", "run_count", "exit_code")})
            pane.update(started_at=format_time(written["started_at"]), ended_at=format_time(written["ended_at"]))
            if written["run_count"]:
                pane["dead_nodes"] = [{"name": node, "exit_code": code} for node, code in log.dead_nodes.items()]
            if pane["state"] == "running" and log.interrupted:
                pane["state"] = "stopping"
            elif pane["state"] == "running" and pane["dead_nodes"]:
                pane["state"] = "degraded"
            elif pane["state"] == "finished" and pane["dead_nodes"] and not written["interrupted"]:
                pane["state"] = "failed"  # 'roslaunch' ends with 0 once all of its nodes have died.
            if not is_process_alive(written["process_id"], written["process_start"]):
                pane["state"] = "closed"
        if dead == "1":
            pane["state"] = "closed"
        return pane


def read_container(settings):
    """Return the container of the project, and whether an image built since would replace it."""
    container = {"name": settings.container, "state": "unknown", "started_at": None, "outdated": None, "simulators": []}
    if not shutil.which("docker"):
        return container
    names = run_command("docker", "ps", "--all", "--filter", f"name=^{settings.container}$", "--format", "{{.Names}}")
    if names is None:
        return container
    if settings.container not in names.splitlines():
        return {**container, "state": "missing"}
    output = run_command("docker", "inspect", "--format", "{{.State.Status}}|{{.State.StartedAt}}|{{.Image}}|{{.Id}}", settings.container)
    if output and output.count("|") == 3:
        state, started_at, image_id, container_id = output.split("|")
        local_image_id = run_command("docker", "image", "inspect", "--format", "{{.Id}}", settings.image)
        container.update(state=state, started_at=started_at, outdated=None if not local_image_id else local_image_id != image_id, simulators=find_left_simulators(container_id))
    return container


def find_port_addresses(port):
    """Return the addresses on which a program of this machine listens on a port, as the kernel writes them, without connecting to it, or None where the kernel does not say."""
    addresses = None
    for path in ("/proc/net/tcp", "/proc/net/tcp6"):
        try:
            lines = Path(path).read_text().splitlines()[1:]
        except OSError:
            continue
        fields = [line.split() for line in lines]
        addresses = (addresses or set()) | {field[1].rpartition(":")[0] for field in fields if field[3] == "0A" and int(field[1].rpartition(":")[2], 16) == port}
    return addresses


def is_port_open(port):
    """Tell whether a program of this machine listens on a port, or None where the kernel does not say."""
    addresses = find_port_addresses(port)
    return None if addresses is None else bool(addresses)


def is_port_public(port):
    """Tell whether a program of this machine listens on a port for other computers too, or None where the kernel does not say."""
    addresses = find_port_addresses(port)
    return None if addresses is None else any(address != "0" * 24 + "01000000" and not (len(address) == 8 and address.endswith("7F")) for address in addresses)


class MachineReader:
    """The load of this machine, where the processor needs two readings."""

    def __init__(self):
        self.cpu_times = None

    def read(self):
        machine = {"cpu_percent": None, "memory_used_bytes": None, "memory_total_bytes": None, "gpu_percent": None}
        try:
            times = [int(value) for value in Path("/proc/stat").read_text().splitlines()[0].split()[1:9]]
            idle, total = times[3] + times[4], sum(times)
            if self.cpu_times and total > self.cpu_times[1]:
                machine["cpu_percent"] = round(100 * (1 - (idle - self.cpu_times[0]) / (total - self.cpu_times[1])))
            self.cpu_times = (idle, total)
            memory = dict(line.split(":", 1) for line in Path("/proc/meminfo").read_text().splitlines())
            total_bytes, available_bytes = (int(memory[key].split()[0]) * 1024 for key in ("MemTotal", "MemAvailable"))
            machine.update(memory_total_bytes=total_bytes, memory_used_bytes=total_bytes - available_bytes)
        except (OSError, KeyError, ValueError, IndexError):  # No '/proc', such as on a Mac.
            pass
        if shutil.which("nvidia-smi"):
            output = run_command("nvidia-smi", "--query-gpu=utilization.gpu", "--format=csv,noheader,nounits")
            values = [int(line) for line in (output or "").split() if line.isdigit()]
            machine["gpu_percent"] = max(values) if values else None
        return machine


def build_state(settings, session, panes, container, rosbridge_open, machine, reader):
    """Join the facts of a session into the one state that every client reads."""
    return {
        "observed_at": format_time(time.time()),
        "setup": {"name": settings.setup, "platform": settings.platform, "extensions": list(settings.extensions)},
        "ros": {
            "version": settings.ros_version, "distribution": settings.ros_distro, "domain_id": int(settings.domain_id or 0) if settings.ros_version == 2 and (settings.domain_id or "0").isdigit() else None,
            "remote_hostname": settings.remote_hostname, "rosbridge": {"port": ROSBRIDGE_PORT, "open": rosbridge_open, "public": is_port_public(ROSBRIDGE_PORT), "other_launches": reader.other_bridges}},
        "container": container,
        "session": session or {"name": settings.session, "state": "closed", "layout": None, "started_at": None, "attached_clients": 0},
        "panes": panes,
        "outside_launches": reader.outside_launches,
        "machine": machine,
    }


def list_warnings(state):
    """Return what a person should look at in a state, the errors first."""
    warnings = []

    def add(code, severity, message, pane=None):
        warnings.append({"code": code, "severity": severity, "message": message, "pane": pane})

    is_open = state["session"]["state"] == "open"
    if is_open and state["container"]["state"] not in ("running", "unknown"):
        add("container_down", "error", f"The container '{state['container']['name']}' does not run, so no launch file can.")
    for pane in state["panes"]:
        nodes = " and ".join(
            f"{node['name']}, which ended " + ("and stopped the others" if node["exit_code"] is None else f"with the exit code {node['exit_code']}") for node in pane.get("dead_nodes", []))
        if pane["state"] == "failed":
            add("pane_failed", "error", f"Pane {pane['number']} failed" + (f" without {nodes}." if nodes else f" with the exit code {pane['exit_code']}."), pane["pane"])
        elif pane["state"] == "degraded":
            add("pane_degraded", "error", f"Pane {pane['number']} runs without {nodes}.", pane["pane"])
    if state["outside_launches"]:
        add("launch_outside", "warning", "A launch file runs outside the sessions and may drive a robot, so a simulation needs a person too: process " + ", ".join(map(str, state["outside_launches"])) + ".")
    # A pane that runs a launch file may have started the simulator itself.
    if state["container"]["simulators"] and not state["outside_launches"] and not any(pane["state"] in RUNNING_STATES for pane in state["panes"]):
        add("simulator_left", "warning", "A server of Gazebo runs without a launch file, until 'openrosde-kill-ros-nodes' ends it in a shell of the container: process " + ", ".join(map(str, state["container"]["simulators"])) + ".")
    closed_panes = [pane["number"] for pane in state["panes"] if pane["state"] == "closed" and pane["kind"] == "launch"]
    if closed_panes:
        add("panes_closed", "warning", "Closed, until the key 'p' of the dashboard opens it again: pane " + ", ".join(closed_panes) + ".")
    modes = {pane["mode"] for pane in state["panes"] if pane["state"] in RUNNING_STATES}
    if len(modes) > 1:
        add("mixed_modes", "warning", "Some launch files run as local and others as remote, so their nodes may not find each other.")
    if state["container"]["outdated"]:
        add("container_outdated", "warning", "The container runs an older image than the one built last, which it takes once the session is closed and opened again.")
    is_bridge_running = any("rosbridge" in pane.get("file", "") and pane["state"] in RUNNING_STATES for pane in state["panes"])
    if is_open and state["ros"]["rosbridge"]["other_launches"]:
        add("port_taken", "warning", f"Another launch file runs a 'rosbridge' on this machine, where only one can hold the port {ROSBRIDGE_PORT}, so a program that connects there may reach another robot: process " + ", ".join(map(str, state["ros"]["rosbridge"]["other_launches"])) + ".")
    elif is_open and state["ros"]["rosbridge"]["open"] and not is_bridge_running:
        add("port_taken", "warning", f"Another program holds the port {ROSBRIDGE_PORT}, which 'rosbridge' of this session needs.")
    return sorted(warnings, key=lambda warning: warning["severity"] != "error")


def read_state(settings):
    """Read the whole state of a session once."""
    reader = SessionReader(settings)
    machine_reader = MachineReader()
    machine_reader.read()
    session = reader.read_session()
    panes = reader.read_panes(session["layout"]) if session else []
    container = read_container(settings)
    time.sleep(0.1)
    return build_state(settings, session, panes, container, is_port_open(ROSBRIDGE_PORT), machine_reader.read(), reader)
