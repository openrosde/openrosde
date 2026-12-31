# User Overlay

The **user overlay** is Layer 3 of the OpenRoSDE image stack:

- **Layer 1**, `openrosde-base-ros1`: shared Ubuntu 20.04, ROS Noetic, Gazebo, and FlexBE toolchain, built once and shared by all platforms, or `openrosde-base-ros2` for a platform on ROS 2, as [ROS 2](ros2.md) describes.
- **Layer 2**, `<platform>-devel`: robot-specific packages for the platform selected by `OPENROSDE_ROBOT_PLATFORM`, pulled from the registry.
- **Layer 3**, `user-devel`: your customization layer, always built locally on top of Layer 2, or on top of the last Docker layer of the active extensions, as [Extensions](extensions.md) describes.

```
openrosde-base-ros1 (L1)  ->  <platform>-devel (L2)  ->  user-devel (L3, this layer)
```

It lets you add your own ROS packages, system dependencies, and environment variables without forking OpenRoSDE or touching any platform files, and the tab `User` of every `tmux` session runs its starter.

The user overlay is platform-agnostic: the same overlay rebuilds on top of whichever `OPENROSDE_ROBOT_PLATFORM` you currently have selected.

## 🗂️ File Map

| Path | Purpose |
| --- | --- |
| [`docker/user-devel/Dockerfile`](../docker/user-devel/Dockerfile) | User Docker layer. Add your `apt-get` or `pip3` dependencies here. |
| [`docker/docker-compose-user.yaml`](../docker/docker-compose-user.yaml) | User Docker Compose overlay. Add extra `environment:` and `volumes:` here. |
| [`ros1/user_catkin_ws/`](../ros1/user_catkin_ws/) | User Catkin workspace. Drop your packages under `src/`. |
| [`ros1/user_catkin_ws/src/openrosde_user_launch/`](../ros1/user_catkin_ws/src/openrosde_user_launch/) | Starter launch package with `user_example_default.launch` and a `config/` directory (`rviz/`, `maps/`) for your assets. |
| [`ros1/user_catkin_ws/src/openrosde_user_behaviors/`](../ros1/user_catkin_ws/src/openrosde_user_behaviors/) | Starter FlexBE behaviors package with `User Example Behavior`. |
| [`ros2/user_colcon_ws/src/openrosde_user_launch/`](../ros2/user_colcon_ws/src/openrosde_user_launch/) | Starter launch package of the platforms on ROS 2, with `user_example_default.launch.xml`, which a colcon workspace builds, as [ROS 2](ros2.md) describes. |
| [`ros2/user_colcon_ws/src/openrosde_user_behaviors/`](../ros2/user_colcon_ws/src/openrosde_user_behaviors/) | Starter FlexBE behaviors package of the platforms on ROS 2, with the same `User Example Behavior`. |
| [`env/user.env`](../env/user.env) | User overlay environment template (reference only). |

## 🚀 Quick Start

The user overlay ships with working starter content.
To verify it on the currently selected platform:

```shell
bash ./BUILD-DOCKER-IMAGE.bash
bash ./RUN-DOCKER-CONTAINER.bash
```

Inside the container, build the workspaces of the core, the platform, the active extensions, and the user overlay:

```shell
openrosde-reset-ros-workspaces
```

Then check that the user package is discoverable:

```shell
rospack find openrosde_user_launch
roslaunch openrosde_user_launch user_example_default.launch
```

On ROS 2, the same two commands read:

```shell
ros2 pkg prefix openrosde_user_launch
ros2 launch openrosde_user_launch user_example_default.launch.xml
```

To run your user-overlay launches alongside the full platform stack, open the `tmux` session of the platform from the Ubuntu development machine:

```shell
bash ./RUN-TMUX-SESSION.bash
```

Its tab `User` runs `openrosde_user_launch:user_example_default.launch`, or `user_example_default.launch.xml` on ROS 2, beside a shell in the container, from the panes of the core in `tmux/openrosde-ros1.panes` or `tmux/openrosde-ros2.panes`, as [Advanced Usage](advanced-usage.md) describes.
Each pane waits for a key before it launches, so the starter runs only when you ask for it.

In the FlexBE App on ROS 1 or the FlexBE WebUI on ROS 2, which the tab `Tools` starts, load and execute `User Example Behavior` to confirm the FlexBE setup.

## ➕ Adding Your Own ROS Package

1. Create your package under [`ros1/user_catkin_ws/src/`](../ros1/user_catkin_ws/src/), or under [`ros2/user_colcon_ws/src/`](../ros2/user_colcon_ws/src/) on ROS 2 (you can also `git clone` an existing package there).
2. Inside the container, rebuild the user workspace:

    ```shell
    openrosde-build-ros-workspaces
    ```

3. Source the new package and run it:

    ```shell
    source "${OPENROSDE_CONTAINER_ROOT_DIR}/ros1/user_catkin_ws/devel/setup.bash"
    rosrun <your_package> <your_node>
    ```

    On ROS 2:

    ```shell
    source "${OPENROSDE_CONTAINER_ROOT_DIR}/ros2/user_colcon_ws/install/setup.bash"
    ros2 run <your_package> <your_node>
    ```

The user workspace is automatically:

- Sourced at container startup ([`source-ros-workspaces.bash`](../docker/openrosde-base/scripts/source-ros-workspaces.bash)).
- Rebuilt by `openrosde-reset-ros-workspaces` ([`reset-ros-workspaces.bash`](../docker/openrosde-base/scripts/reset-ros-workspaces.bash)).
- Added to `ROS_PACKAGE_PATH` on ROS 1, which ROS 2 does not read ([`initialize-bash-shell.bash`](../docker/openrosde-base/scripts/initialize-bash-shell.bash)).

## ➕ Adding a System Dependency

1. Edit [`docker/user-devel/Dockerfile`](../docker/user-devel/Dockerfile) and add your `apt-get install` or `pip3 install` block, as its examples show.

    The image of a platform on ROS 2 holds no `pip3`, and Ubuntu 26.04 refuses by default to install a package with it into the system.
    Prefer a package of Ubuntu there, such as `python3-<name>`, and follow the example of the file for ROS 2 otherwise.

2. Rebuild the user image, on top of the platform image, which the script pulls again when a newer one is published:

    ```shell
    bash ./BUILD-DOCKER-IMAGE.bash
    ```

3. Restart the container:

    ```shell
    bash ./RUN-DOCKER-CONTAINER.bash
    ```

## ➕ Adding an Environment Variable

1. Add the variable to `.env.custom`, as [`env/user.env`](../env/user.env) shows (example: `OPENROSDE_USER_MY_VAR=my-value`).
2. Expose it to the container by editing [`docker/docker-compose-user.yaml`](../docker/docker-compose-user.yaml):

    ```yaml
    services:
      openrosde:
        environment:
          - OPENROSDE_USER_MY_VAR=${OPENROSDE_USER_MY_VAR}
    ```

[`scripts/load-openrosde-env.bash`](../scripts/load-openrosde-env.bash) exports every `OPENROSDE_*` variable, so Docker Compose interpolates it with no further step.

## 🆚 User Overlay vs. New Platform

| | User overlay | New platform |
| --- | --- | --- |
| Use case | Project-specific or personal customization | Upstream contribution adding support for a new robot |
| Where it lives | Your clone of OpenRoSDE, never pushed to `openrosde/openrosde` | A repository of its own, `openrosde-platform-<robot>`, listed in the core by a pull request into `dev` |
| Files touched | This page only | The step-by-step list in [CONTRIBUTING.md](../CONTRIBUTING.md#adding-a-new-robot-platform) |
| CI/CD | None (built locally) | The CI of the core, and the workflow `test-with-openrosde.yml` of the platform repository |
| Image registry | Local-only (`openrosde-local/<setup>/user-devel:latest`, which no `docker push` can publish) | Published by the CI to `ghcr.io/openrosde/<platform>-devel` as `main` and `dev`, and as `vX.Y.Z` for a release |

If you need more than a small customization (custom Gazebo worlds for an existing platform, additional FlexBE behaviors, etc.), start in the user overlay.
Promote it to a platform package or a new platform only when it stabilizes and is ready to be shared upstream.
