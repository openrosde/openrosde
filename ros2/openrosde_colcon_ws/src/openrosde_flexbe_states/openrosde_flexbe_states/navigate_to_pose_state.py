"""State that sends a mobile robot to a waypoint with Nav2."""

import math
from dataclasses import dataclass

from flexbe_core import EventState, Logger
from nav2_msgs.action import NavigateToPose

from openrosde_flexbe_states.action_goal import ActionGoal


@dataclass
class Waypoint:
    """
    Position in meters and heading in radians of a waypoint on the map.

    It takes the place of 'geometry_msgs/Pose2D' of ROS 1, with the same fields, since ROS 2 Lyrical holds no such message.
    """

    x: float = 0.0
    y: float = 0.0
    theta: float = 0.0


class NavigateToPoseState(EventState):
    """
    Send a mobile robot to a waypoint with Nav2, as 'MoveBaseState' does with 'move_base' on ROS 1.

    -- action_topic  string    Action of Nav2 that takes the goal.
    -- frame_id      string    Frame of the waypoint.

    ># waypoint      Waypoint  Waypoint to reach, any object with the fields 'x', 'y', and 'theta'.

    <= arrived                 The robot reached the waypoint.
    <= failed                  Nav2 is not available, refused the waypoint, or did not reach it.
    """

    def __init__(self, action_topic='/navigate_to_pose', frame_id='map'):
        super().__init__(outcomes=['arrived', 'failed'], input_keys=['waypoint'])
        self._action_topic = action_topic
        self._frame_id = frame_id
        self._outcome = None
        self._goal = ActionGoal(self._action_topic, NavigateToPose)

    def on_enter(self, userdata):
        self._outcome = None
        self._goal.start()

    def execute(self, userdata):
        """Return the outcome of the state, which stays the same until the state starts again, so that nothing moves the robot while an operator decides about it."""
        if self._outcome is None:
            self._outcome = self._follow_goal(userdata)
        return self._outcome

    def _follow_goal(self, userdata):
        """Send the waypoint, wait until Nav2 is done with it, and return the outcome then."""
        if not self._goal.is_sent:
            return self._send_goal(userdata)
        if self._goal.is_running():
            return None
        if self._goal.has_succeeded():
            return 'arrived'
        Logger.logwarn("The robot did not reach the waypoint: %s", getattr(self._goal.get_result(), 'error_msg', '') or self._goal.get_status_string())
        return 'failed'

    def _send_goal(self, userdata):
        """Send the waypoint to Nav2, and return the outcome of the state when that fails."""
        if not self._goal.is_ready():
            return None
        try:
            goal = NavigateToPose.Goal()
            goal.pose.header.frame_id = self._frame_id
            goal.pose.pose.position.x = float(userdata.waypoint.x)
            goal.pose.pose.position.y = float(userdata.waypoint.y)
            goal.pose.pose.orientation.z = math.sin(userdata.waypoint.theta / 2.0)
            goal.pose.pose.orientation.w = math.cos(userdata.waypoint.theta / 2.0)
            self._goal.send(goal)
        except Exception as error:  # pylint: disable=broad-except
            Logger.logwarn("Could not send the waypoint to '%s': %s", self._action_topic, error)
            return 'failed'
        return None

    def on_exit(self, userdata):
        self._goal.cancel()

    def on_pause(self):
        self._goal.cancel()

    def on_resume(self, userdata):
        if self._outcome is None:
            self.on_enter(userdata)

    def on_stop(self):
        self._goal.cancel()
