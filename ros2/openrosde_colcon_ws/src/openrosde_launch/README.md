# openrosde_launch

The `openrosde_launch` package provides shared launch files common to all platforms on ROS 2, beside the package of the same name in `ros1/openrosde_catkin_ws/` for the platforms on ROS 1.

- Maintainer: Lotfi El Hafi ([lotfi@coarobo.com](mailto:lotfi@coarobo.com)).
- Author: Lotfi El Hafi ([lotfi@coarobo.com](mailto:lotfi@coarobo.com)).

## Launch Files

| Launch File | Description |
| --- | --- |
| `flexbe_webui_default.launch.xml` | FlexBE behavior engine and WebUI, in a desktop window or, with `headless:=true`, in a browser at `http://127.0.0.1:8000` |
| `goal_watchdog_default.launch.xml` | Watchdog that cancels the goals of a client of `rosbridge` that goes silent while its robot moves, with the arguments `actions` and `timeout`, which no session starts by itself |
| `rosbridge_server_default.launch.xml` | ROSBridge WebSocket server (port 9090) with the file service of the robot model, the one transport of OpenRoSDE for clients such as web and Unity applications, with the argument `max_message_size` (100,000,000 bytes by default) |
| `rqt_suite_default.launch.xml` | RQT monitoring suite (`rqt_topic`, `rqt_image_view`, `rqt_tf_tree`, `rqt_service_caller`) |

The FlexBE App has no launch file here, since no release of it exists for ROS 2 Lyrical, and the FlexBE WebUI takes its place.

## Goal Watchdog

`rosbridge` keeps a goal running when the client that sent it disconnects, so a robot would drive on after its application crashed or lost the network.
`goal_watchdog.py` cancels the goals of such a client, which has to follow this protocol:

1. Check that the node `/goal_watchdog` runs, such as with the service `/rosapi/subscribers`, and send no goal without it.
2. Publish `true` on `/goal_watchdog/heartbeat`, a `std_msgs/msg/Bool`, several times per second, from just before the goal is sent.
3. Publish `false` once the goal has ended.

The heartbeat can share the connection of the goal, since `rosbridge` sends each goal and calls each service in a thread of its own.
When `true` is the last message and nothing follows it for a second, the watchdog cancels every goal of its actions, whoever sent them, and repeats it until the server of each action has taken the cancel or the next heartbeat comes.
It watches one client at a time, since the heartbeat of a second client would hide that the first went silent, and it cannot tell two clients of one `rosbridge` apart.
It replaces no emergency stop.

## Scripts

The package installs `maximize-app-window.bash` of the package of ROS 1 into `lib/openrosde_launch/`, so one script serves both ROS.
A launch file of ROS 2 runs it as an `executable`, which passes no ROS argument to it:

```xml
<executable cmd="$(find-pkg-prefix openrosde_launch)/lib/openrosde_launch/maximize-app-window.bash RViz" />
```
