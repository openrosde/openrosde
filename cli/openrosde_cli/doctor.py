"""Check what OpenRoSDE needs on this machine, and name the command that repairs what is missing, without running it."""

import os
import shutil
import sys
from pathlib import Path

from .state import ROSBRIDGE_PORT, is_port_open, run_command

LOW_DISK_BYTES = 20 * 2**30


def run_checks(settings):
    """Return every check with its state, 'ok', 'warning', or 'error', and the command that would repair it."""
    checks = []

    def add(name, state, message, fix=None):
        checks.append({"name": name, "state": state, "message": message, "fix": fix})

    add("platform", "ok", f"The setup '{settings.setup}' runs the platform '{settings.platform}' on ROS {settings.ros_version}.")

    # The folders of the extensions, or of their parts, which a setup clones when somebody switches to it.
    for extension in settings.extensions:
        is_cloned = (settings.root_dir / "extensions" / extension).is_dir() or any(settings.root_dir.glob(f"extensions/*/parts/{extension}"))
        add("extension", "ok" if is_cloned else "error", f"The extension '{extension}' is {'cloned' if is_cloned else 'missing'}.", None if is_cloned else f"bash ./SWITCH-ROBOT-SETUP.bash {settings.setup}")

    # Docker, its plugin Compose, and the image of the user overlay.
    if not shutil.which("docker"):
        add("docker", "error", "Docker is not installed.", "https://docs.docker.com/engine/install/")
    elif run_command("docker", "info", "--format", "{{.ServerVersion}}", timeout=15) in (None, ""):
        add("docker", "error", "Docker does not answer, or this user may not call it.", "sudo usermod -aG docker \"$USER\", then log in again")
    else:
        add("docker", "ok", f"Docker {run_command('docker', 'info', '--format', '{{.ServerVersion}}', timeout=15)} answers.")
        compose_version = run_command("docker", "compose", "version", "--short")
        add("compose", "ok" if compose_version else "error", f"Docker Compose {compose_version} is installed." if compose_version else "The plugin Docker Compose is not installed.",
            None if compose_version else "https://docs.docker.com/compose/install/linux/")
        is_built = bool(run_command("docker", "image", "inspect", "--format", "{{.Id}}", settings.image))
        add("image", "ok" if is_built else "warning", f"The image '{settings.image}' is {'built' if is_built else 'not built yet'}.", None if is_built else "bash ./BUILD-DOCKER-IMAGE.bash")
        # An image starts with the layers of its parent, so follow the images of the extensions up to the one of the user, which misses an extension that was added since its build.
        layers = [(run_command("docker", "image", "inspect", "--format", '{{join .RootFS.Layers " "}}', image) or "").split() for image in (*settings.extension_images, settings.image)] if is_built else []
        for image, parent_layers, child_layers in zip(settings.extension_images, layers, layers[1:]):
            is_held = bool(parent_layers) and child_layers[:len(parent_layers)] == parent_layers
            add("extension_image", "ok" if is_held else "warning", f"The image '{settings.image}' {'holds' if is_held else 'does not hold'} the layer '{image}'.", None if is_held else "bash ./BUILD-DOCKER-IMAGE.bash")

    # The tools of the entry scripts, where only a setup that names its robot by a host name looks that name up.
    for tool, purpose, severity in (("git", "every script", "error"), ("tmux", "RUN-TMUX-SESSION.bash", "error"), ("xhost", "the windows of the container", "warning"), ("avahi-resolve", "a robot whose host name ends with '.local'", "warning"), ("vcs", "a setup that clones its extensions", "warning")):
        if tool == "avahi-resolve" and not os.environ.get("OPENROSDE_ROBOT_HOSTNAME"):
            continue
        is_found = bool(shutil.which(tool))
        package = {"xhost": "x11-xserver-utils", "vcs": "vcstool", "avahi-resolve": "avahi-utils"}.get(tool, tool)
        add(tool, "ok" if is_found else severity, f"'{tool}' is {'installed' if is_found else 'missing'}, for {purpose}.", None if is_found else f"sudo apt-get install {package}")
    add("python3", "ok" if sys.version_info >= (3, 8) else "error", f"Python {sys.version.split()[0]} runs the dashboard.")

    # The screen, the network, and the disk.
    display = os.environ.get("DISPLAY")
    add("display", "ok" if display else "warning", f"The windows open on the display '{display}'." if display else "No display is set, so RViz and Gazebo open no window, as over SSH.")
    is_taken = is_port_open(ROSBRIDGE_PORT)
    add("rosbridge", "ok", f"The port {ROSBRIDGE_PORT} is " + {True: "in use, by 'rosbridge' or by another program.", False: "free.", None: "not known here."}[is_taken])
    free_bytes = shutil.disk_usage(settings.root_dir).free
    add("disk", "ok" if free_bytes > LOW_DISK_BYTES else "warning", f"{free_bytes / 2**30:.0f} GB are free.", None if free_bytes > LOW_DISK_BYTES else "docker system df")
    if Path("/proc/driver/nvidia/version").exists():
        is_ready = bool(shutil.which("nvidia-container-cli") or shutil.which("nvidia-ctk"))
        add("nvidia", "ok" if is_ready else "error", "The Nvidia Container Toolkit is " + ("installed." if is_ready else "missing, which the container needs with this Nvidia driver."),
            None if is_ready else "https://docs.nvidia.com/datacenter/cloud-native/container-toolkit/latest/install-guide.html")
    return checks
