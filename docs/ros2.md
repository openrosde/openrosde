# ROS 2

OpenRoSDE runs ROS 1 and ROS 2 side by side, and never drops ROS 1, since robots such as the Fetch run only on ROS 1.
Each platform declares the ROS it runs in its template, and everything else follows from that choice: the base image, the workspaces, the launch tool, the `tmux` panes of the core, the network settings, and the jobs of the CI.
Clients such as Coarobo Viewport and Coarobo Sightline reach either ROS through `rosbridge` on port `9090`, so no bridge between ROS 1 and ROS 2 is needed.

```mermaid
---
config:
  theme: neutral
---
flowchart TD
    template["Template of the platform<br/>'env/#lt;platform#gt;.env'"]
    template -->|"'OPENROSDE_ROS_VERSION=1' (default)"| ros1["'openrosde-base-ros1'<br/>Ubuntu 20.04, ROS Noetic<br/>'ros1/#lt;name#gt;_catkin_ws', 'roslaunch'"]
    template -->|"'OPENROSDE_ROS_VERSION=2'"| ros2["'openrosde-base-ros2'<br/>Ubuntu 26.04, ROS 2 Lyrical<br/>'ros2/#lt;name#gt;_colcon_ws', 'ros2 launch'"]
    ros1 --> bridge["'rosbridge' on port 9090<br/>with the file service of the robot model"]
    ros2 --> bridge
```

The template of the platform selects the base image, the workspaces, and the launch tool, and both versions of ROS meet again at `rosbridge` on port `9090`.

## 🧭 Choosing the ROS of a Platform

A platform runs ROS 1 unless its template sets the two lines that `env/openrosde-ros2.env` of the core holds:

```shell
OPENROSDE_ROS_VERSION=2
OPENROSDE_ROS_DISTRO=lyrical
```

| Item | ROS 1 | ROS 2 |
| --- | --- | --- |
| Settings | `OPENROSDE_ROS_VERSION=1`, `OPENROSDE_ROS_DISTRO=noetic`, the defaults of `.env` | `OPENROSDE_ROS_VERSION=2`, `OPENROSDE_ROS_DISTRO=lyrical`, set by the template |
| Base image | `openrosde-base-ros1`: Ubuntu 20.04, ROS Noetic, CUDA 11.2, Gazebo Classic | `openrosde-base-ros2`: Ubuntu 26.04, ROS 2 Lyrical Luth, Gazebo Jetty through `ros_gz` |
| Workspaces | `ros1/<name>_catkin_ws`, built with `catkin build` | `ros2/<name>_colcon_ws`, built with `colcon build` |
| Workspaces of the core | `ros1/openrosde_catkin_ws` and `ros1/user_catkin_ws` | `ros2/openrosde_colcon_ws` and `ros2/user_colcon_ws` |
| Launch files | `roslaunch`, `.launch` | `ros2 launch`, `.launch.xml` or `.launch.py` |
| Panes of the core | `tmux/openrosde-ros1.panes` | `tmux/openrosde-ros2.panes` |
| Network | A ROS master, at `OPENROSDE_ROS_REMOTE_HOSTNAME` | No master: the domain `OPENROSDE_ROS2_DOMAIN_ID` and the discovery of ROS 2 |
| Robot model | `robot_description` as a parameter, `file_server/GetBinaryFile` | `robot_description` as a transient local topic, `file_server2/srv/GetBinaryFile` |
| FlexBE | Behavior engine and FlexBE App | Behavior engine and FlexBE WebUI, built from its submodule, which supersedes the FlexBE App |

Both base images share the helper scripts of `docker/openrosde-base/scripts/`, which read the ROS of the platform from the settings, so the shell functions keep their names on ROS 2, such as `openrosde-build-ros-workspaces`, which builds the colcon workspaces there.
`scripts/load-extension-paths.bash` derives `OPENROSDE_BASE_IMAGE_NAME`, `OPENROSDE_ROS_WORKSPACE_FOLDER`, and `OPENROSDE_ROS_WORKSPACE_SUFFIX` from `OPENROSDE_ROS_VERSION`, and the entry scripts stop on any version other than `1` or `2`.

## ➕ Adding a Platform on ROS 2

A platform on ROS 2 takes the layout of any platform, as the [Extensions](extensions.md) guide describes, with these differences:

1. Its template `env/<platform>.env` sets `OPENROSDE_ROS_VERSION=2` and `OPENROSDE_ROS_DISTRO=lyrical`, and may set `OPENROSDE_ROS2_DOMAIN_ID`.
2. Its `docker/<platform>-devel/Dockerfile` builds on `ARG OPENROSDE_BASE_IMAGE=ghcr.io/openrosde/openrosde-base-ros2:main`, which the build and the CI replace with the base image of ROS 2.
3. Its packages live in colcon workspaces, `ros2/<name>_colcon_ws/src/`, with the sources that no distribution releases as Git submodules pinned by commit, and patches for Lyrical in `patches/ros2/<name>_colcon_ws/src/<submodule>/`.
4. Its panes in `tmux/<platform>.panes` name launch files of ROS 2, such as `turtlebot3_bringup_default_gazebo.launch.py`, in its launch package.
5. Its name ends in `-ros2`, which the launch package and the workspaces leave out, so `turtlebot3-ros2` starts the launch files of `openrosde_turtlebot3_launch`.
6. Its FlexBE states and behaviors, where it has any, live in `openrosde_<robot>_flexbe_states` and `openrosde_<robot>_flexbe_behaviors`, which `ci/check-flexbe-behaviors.bash` loads in the CI.
7. Its `ci/check-in-container.bash` drives the simulated robot with no network, since a build alone does not show that the packages of the maker run on Lyrical.

One repository may hold the same robot on both ROS as two platforms, as `openrosde-platform-turtlebot3` holds `turtlebot3-ros1` on ROS 1 and `turtlebot3-ros2` on ROS 2.
The loader then takes the workspaces, the Docker Compose overlay, and the panes of the active platform alone, since a file named after the other platform is left out.

## 🩹 Porting Packages to Lyrical

Most makers release their packages for an earlier distribution, such as Humble or Jazzy, so a platform pins the sources of the maker as Git submodules and patches only what Lyrical changed.
These changes came up in the platforms of OpenRoSDE:

| Where | What fails on Lyrical | What the patch does |
| --- | --- | --- |
| `CMakeLists.txt` | `ament_target_dependencies` no longer exists | Links the targets with `target_link_libraries`, such as `rclcpp::rclcpp` or `${sensor_msgs_TARGETS}` |
| C++ sources | The headers of `tf2`, its packages, and `message_filters` that end in `.h` are gone | Includes the ones that end in `.hpp` |
| C++ sources | `cv::aruco::getPredefinedDictionary` of OpenCV returns a value and no pointer | Keeps the dictionary by value |
| Packages with PCL | CMake stops on a missing `jsoncpp`, which VTK needs | Installs `libjsoncpp-dev`, and calls `find_package(jsoncpp REQUIRED)` before PCL |
| Hardware of `ros2_control` | `export_state_interfaces` and `export_command_interfaces` no longer exist | Lets the base class create the interfaces, and uses `get_command`, `set_state`, and `set_command` |
| Controllers of `ros2_control` | `get_value()` of an interface no longer exists | Reads `get_optional()`, and handles a value that is missing |
| Controllers of `ros2_control` | `trylock()` and `msg_` of `realtime_tools::RealtimePublisher` no longer exist | Fills a message of its own, and calls `try_publish` |
| Launch files with controllers | The controllers no longer inherit the settings of the simulator, and fail to configure | Gives the settings to each `spawner` with `--param-file` |
| Files for Gazebo | The types `ignition.msgs.*` and the plugins `ignition-gazebo-*` are unknown | Names them `gz.msgs.*` and `gz-sim-*` |
| Launch files with transforms | `static_transform_publisher` refuses plain values | Names each one, such as `--frame-id` and `--child-frame-id` |
| Settings of Nav2 | `bt_navigator` stops on `error_code_names` | Writes `error_code_name_prefixes`, such as `compute_path` and `follow_path` |
| Settings of Nav2 | Nav2 sends `geometry_msgs/msg/TwistStamped`, which the base ignores | Sets `enable_stamped_cmd_vel: false`, or gives the base the stamped type |
| Launch files with Nav2 | `localization_launch.py` starts no lifecycle manager, so the map and AMCL stay inactive | Adds `map_server` and `amcl` to the nodes of the lifecycle manager |

- Change the least that works, since each patch has to follow the next release of the maker, and drop a patch once the maker releases for Lyrical.
- Keep a patch that adds a file apart from those that change one, since `scripts/apply-submodule-patches.bash` compares the files that it changed.
- Leave the packages that the simulation does not need out of the build, with `packages-ignore` in a file that `COLCON_DEFAULTS_FILE` of the image names, rather than patch them too.
- Check the motion of the simulated robot, and not the build alone, since a controller without its settings or a base that ignores its velocity still builds and starts.

## 🔌 Network on ROS 2

ROS 2 has no master, so the shell of the container sets the domain and the discovery instead:

- `local_mode` keeps the discovery on this machine, with `ROS_AUTOMATIC_DISCOVERY_RANGE=LOCALHOST`, the default when `OPENROSDE_ROS_REMOTE_HOSTNAME` is `localhost`.
- `remote_mode` extends it to the local network, with `ROS_AUTOMATIC_DISCOVERY_RANGE=SUBNET` and the robot as a static peer in `ROS_STATIC_PEERS`, from `OPENROSDE_ROS_REMOTE_HOSTNAME`.
- `ROS_DOMAIN_ID` comes from `OPENROSDE_ROS2_DOMAIN_ID`, `0` by default, which the robot must share.
- On a machine without a screen, such as over SSH, where `DISPLAY` is empty, the simulations of ROS 2 open no window and render the cameras all the same, while RViz and rqt fail in their panes.
- `GZ_PARTITION` comes from `OPENROSDE_GZ_PARTITION`, or from the names of the machine and of the Docker project when it is empty, so that two simulations on one network never mix their clocks and their robots.

`rosbridge` on ROS 2 answers a service call with an error after 5 seconds, although the service goes on, while on ROS 1 it waits for the answer.
A client that calls a slower service, such as one that plans or moves, sets its own `timeout` in seconds in the `call_service` message.

> [!IMPORTANT]
> The nodes of the robot must run the same middleware as the container, Fast DDS by default, in the same domain, and a ROS 2 distribution whose messages match those of Lyrical.

> [!WARNING]
> A simulation and its real robot share the names of their topics and actions, so what you start for one drives the other wherever both are in one domain and within reach.
> Start the launch files of a simulation with `l`, which keeps them on this machine, and only while no driver of a real robot runs on it.

## 🧱 Colcon Workspaces

- `openrosde-reset-ros-workspaces` updates `rosdep` for Lyrical, removes the `build/`, `install/`, and `log/` spaces of every colcon workspace, then builds them all in order, and `openrosde-build-ros-workspaces` builds them again.
- `colcon build` runs without `--symlink-install`, since the file service of the robot model refuses a file whose real path leaves the share folder of its package, which a symbolic link into `src/` does.
- A colcon workspace serves its meshes from its install space, so build it again after `bash ./scripts/generate-mesh-glbs.bash` adds a GLB, as [Robot Models](robot-models.md) describes.
- `OPENROSDE_BUILD_JOBS` caps the packages that `colcon build` builds at once, and the jobs of `make` while the load stays below it.

## 🐕 Goal Watchdog

A client that drives a robot through `rosbridge` and then goes silent, such as after a lost network, leaves the robot moving toward its last goal.
The goal watchdog of `openrosde_launch` cancels the goals of the actions that it watches once such a client goes silent, and no session starts it by itself:

```shell
ros2 launch openrosde_launch goal_watchdog_default.launch.xml
```

It watches the action `/navigate_to_pose` of Nav2 alone by default, and lets the goals of every other action run on.
The argument `actions` names the actions to watch instead, such as that of MoveIt for an arm:

```shell
ros2 launch openrosde_launch goal_watchdog_default.launch.xml "actions:=['/move_group']"
```

> [!IMPORTANT]
> Start it before any client of `rosbridge` drives a robot, name every action that the client uses, and let the client send the heartbeat that [its README](../ros2/openrosde_colcon_ws/src/openrosde_launch/README.md) describes, since the watchdog watches nothing else.

## ✅ Checks in the CI

- `build-base-ros2-image-job` builds or reuses `openrosde-base-ros2`, whose sources are `docker/openrosde-base-ros2/` and the shared scripts of `docker/openrosde-base/scripts/`, and the image of a platform on ROS 2 builds on it.
- `test-core-ros2-workspaces-job` tests the core alone on ROS 2, with the settings of `env/openrosde-ros2.env`, and `robot-model-fragments-job` tests it again through a `rosbridge` that splits every message above 1,000,000 bytes into `fragment` messages, which the check reassembles byte for byte.
- `ci/check-goal-watchdog.bash` checks that the goal watchdog of `openrosde_launch` cancels the goals of a client that goes silent and no other goal, also through `rosbridge`, with an action of its own that moves nothing.
- `ci/check-flexbe-behaviors.bash` loads every FlexBE behavior of the setup without starting it, and checks that each transition leads somewhere and that something gives each input that a state reads.
  It also checks that a state follows its goal, cancels it, and gives it up when the action server died, with an action of its own that moves nothing.
- `ci/check-launch-files.bash` resolves every launch entry point of the panes with `ci/resolve-launch-file.py`, which starts nothing, while the node names of two panes are not compared, since two nodes of one name do not stop each other on ROS 2.
- `ci/check-no-motion.bash` also fails on any `ros2 launch` that does more than show its arguments or print its description, and on every other command of `ros2` that can move a robot, which the head of the script lists, apart from the simulations that an allowlist names.

## 📌 Pinned Versions

| Component | Version | Where |
| --- | --- | --- |
| Base of the image | `ros:lyrical-ros-base`, pinned by the digest of its index of architectures | `docker/openrosde-base-ros2/Dockerfile` |
| Gazebo | Gazebo Jetty (`gz-sim` 10), through the vendor packages of the distribution that `ros_gz` 3 depends on, as REP 2000 pairs it with Lyrical | The packages of the image |
| `rosbridge_suite` | The version of the distribution, not pinned | The packages of the image |
| ROS# `file_server2` | `2.3.1`, commit `9e2644e1b201605417308e8d1a67cdd6b012b31c`, with the patches of `docker/openrosde-base-ros2/patches/ros-sharp/` | `docker/openrosde-base-ros2/Dockerfile` |

## ⚠️ Known Limits

> [!WARNING]
> **ROS 2 is experimental, and no real robot has moved on it yet.**
> The driver of the UR5e has read the state of a real arm and of its gripper, and a real RealSense D435i has run, while everything else on ROS 2 has run in simulation or with mock hardware only.
> Keep a person beside a real robot, with its emergency stop at hand, for its first motions on ROS 2.

- No FlexBE App is released for ROS 2 Lyrical, so ROS 2 takes the [FlexBE WebUI](https://github.com/FlexBE/flexbe_webui), its successor, built from the submodule `ros2/openrosde_colcon_ws/src/flexbe_webui` with the dependencies that the image installs, and started by the first pane of the window `tools` with `openrosde_launch:flexbe_webui_default.launch.xml`.
- The generic states of FlexBE for ROS 2 come from the submodule `ros2/openrosde_colcon_ws/src/flexbe_generic_states`, whose `MoveBaseState` raises `NotImplementedError` and which has no `SrdfStateToMoveit`, so `openrosde_flexbe_states` of `ros2/openrosde_colcon_ws/` provides `NavigateToPoseState` for Nav2 and `SrdfStateToMoveit` for MoveIt, and [its README](../ros2/openrosde_colcon_ws/src/openrosde_flexbe_states/README.md) gives the steps that bring a behavior of ROS 1 to ROS 2.
- The WebUI opens in a desktop window, or, with `headless:=true` or on a machine without a screen, in any browser at `http://127.0.0.1:8000`, whose address and port the arguments `host` and `port` change.
- Every canonical platform runs on ROS 2 but the Fetch, for which no driver of ROS 2 was found: `turtlebot3-ros2`, `ur5e-ros2`, `hsr-ros2`, `sciurus17-ros2`, `cobotta-ros2`, `kachaka-ros2`, and `reachy-mini-ros2`, each in the repository of its robot, as [Canonical Platforms](extensions.md#-canonical-platforms) lists.
- The images of `kachaka-ros2` and `reachy-mini-ros2` are published nowhere yet, so `bash ./BUILD-DOCKER-IMAGE.bash` builds them locally.
