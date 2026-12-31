# openrosde_flexbe_states

The `openrosde_flexbe_states` package provides the FlexBE states that the behaviors of several platforms on ROS 2 share, beside the states of `flexbe_states`.
Each of its two states stands in for a state that `flexbe_generic_states` has on ROS 1 and lacks on ROS 2.

- Maintainer: Lotfi El Hafi ([lotfi@coarobo.com](mailto:lotfi@coarobo.com)).
- Author: Lotfi El Hafi ([lotfi@coarobo.com](mailto:lotfi@coarobo.com)).

## Navigation State

`NavigateToPoseState` of `navigate_to_pose_state` sends a mobile robot to a waypoint with Nav2, as `MoveBaseState` of `flexbe_navigation_states` does with `move_base` on ROS 1, with the same input `waypoint` and the same outcomes `arrived` and `failed`.
ROS 2 Lyrical no longer holds `geometry_msgs/Pose2D`, so `Waypoint` of the same module gives its three fields:

```python
from openrosde_flexbe_states.navigate_to_pose_state import NavigateToPoseState, Waypoint

_state_machine.userdata.waypoint_1 = Waypoint(x=2.0, y=0.5, theta=-3.14)
```

It needs `nav2_msgs`, which the images of the mobile robots hold.

## Manipulation State

`SrdfStateToMoveit` of `srdf_state_to_moveit` moves an arm to a pose that its SRDF names, with the arguments, the output keys, and the outcomes `reached`, `planning_failed`, `control_failed`, and `param_error` of the state of the same name on ROS 1.
It reads the SRDF from the topic `/robot_description_semantic` when the state starts, for which `move_group` needs the parameter `publish_robot_description_semantic`, so a behavior may load before MoveIt runs.

Its argument `speed_scaling`, which the state of ROS 1 lacks, slows the arm down to a part of the top speed and acceleration that MoveIt knows for its joints:

```python
SrdfStateToMoveit(config_name='home', move_group='manipulator', speed_scaling=0.1)
```

It is `1.0` by default, the top speed, as on ROS 1.

## Action Goals

`ActionGoal` of `action_goal` is no state, but the goal that a state sends to an action server, follows, and cancels when the state ends first.
Both states above use it, and a state of a platform or of a user can too:

```python
from flexbe_core import EventState, Logger
from my_robot_interfaces.action import Dock
from openrosde_flexbe_states.action_goal import ActionGoal


class DockState(EventState):
    def __init__(self):
        super().__init__(outcomes=['docked', 'failed'])
        self._outcome = None
        self._goal = ActionGoal('/dock', Dock)

    def on_enter(self, userdata):
        self._outcome = None
        self._goal.start()

    def execute(self, userdata):
        if self._outcome is None:
            self._outcome = self._follow_goal()
        return self._outcome

    def _follow_goal(self):
        if not self._goal.is_sent:
            if not self._goal.is_ready():
                return None
            try:
                self._goal.send(Dock.Goal())
            except Exception as error:
                Logger.logwarn("Could not send the goal to '/dock': %s", error)
                return 'failed'
        if self._goal.is_running():
            return None
        return 'docked' if self._goal.has_succeeded() else 'failed'

    def on_exit(self, userdata):
        self._goal.cancel()

    def on_pause(self):
        self._goal.cancel()

    def on_resume(self, userdata):
        if self._outcome is None:
            self.on_enter(userdata)

    def on_stop(self):
        self._goal.cancel()
```

- Keep the outcome until the state starts again, as `_outcome` does here, since FlexBE calls `execute` again and again while an operator decides about an outcome, and a state that has failed would send its goal each time.
- `send` raises an error when the server is not available, which a state turns into its outcome for a failure.
- Each state follows its own goal, so two states can send goals to the same action in parallel.
- A canceled goal is canceled again every second until its server agrees, also after the state has ended.

The client of FlexBE waits for ever for a goal whose server died, and then refuses every later goal of that action, even once the server is back.
`ActionGoal` gives such a goal up instead, about 20 seconds after a crash, which is how long ROS takes to notice one, so that the state fails and the next goal goes through without a restart of FlexBE.
Nothing tells then whether the robot still moves, so look at the robot before you start the behavior again.

## Porting Steps

To bring a behavior of ROS 1 to ROS 2:

1. Import `SrdfStateToMoveit` from `openrosde_flexbe_states.srdf_state_to_moveit`, or replace `MoveBaseState` with `NavigateToPoseState` and `Pose2D` with `Waypoint`.
2. Give `__init__` of the behavior the argument `node`, and call `initialize_flexbe_core(node)` in it, which connects every state to ROS.
3. Install the folders `manifest/` and `config/` into `lib/<package>/`, where FlexBE looks for them on ROS 2.

The states, the transitions, and the parameters stay as they are, and `openrosde_user_behaviors` of `ros2/user_colcon_ws/` shows the whole package.
