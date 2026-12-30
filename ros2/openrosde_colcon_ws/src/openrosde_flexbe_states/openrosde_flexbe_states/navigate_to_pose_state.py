"""State that sends a mobile robot to a waypoint with Nav2."""

import math
import time
from dataclasses import dataclass

from action_msgs.msg import GoalStatus
from flexbe_core import EventState, Logger
from flexbe_core.proxy import ProxyActionClient
from nav2_msgs.action import NavigateToPose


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

    # Seconds to wait for the end of the goal before this one, which takes a moment to cancel.
    PREVIOUS_GOAL_TIMEOUT = 5.0

    def __init__(self, action_topic='/navigate_to_pose', frame_id='map'):
        super().__init__(outcomes=['arrived', 'failed'], input_keys=['waypoint'])
        self._action_topic = action_topic
        self._frame_id = frame_id
        self._enter_time = 0.0
        self._is_sent = False
        self._client = ProxyActionClient({self._action_topic: NavigateToPose})

    def on_enter(self, userdata):
        self._enter_time = time.monotonic()
        self._is_sent = False

    def execute(self, userdata):
        if not self._is_sent:
            return self._send_goal(userdata)
        if self._client.is_active(self._action_topic):
            return None
        # A goal that Nav2 refused ends with no result, so only the status tells whether the robot arrived.
        if self._client.get_status(self._action_topic) == GoalStatus.STATUS_SUCCEEDED:
            return 'arrived'
        result = self._client.get_result(self._action_topic)
        Logger.logwarn("The robot did not reach the waypoint: %s" % (getattr(result, 'error_msg', '') or self._client.get_status_string(self._action_topic)))
        return 'failed'

    def _send_goal(self, userdata):
        """Send the waypoint to Nav2, and return the outcome of the state when that fails."""
        if self._client.is_active(self._action_topic) and time.monotonic() - self._enter_time < self.PREVIOUS_GOAL_TIMEOUT:
            return None
        try:
            goal = NavigateToPose.Goal()
            goal.pose.header.frame_id = self._frame_id
            goal.pose.pose.position.x = float(userdata.waypoint.x)
            goal.pose.pose.position.y = float(userdata.waypoint.y)
            goal.pose.pose.orientation.z = math.sin(userdata.waypoint.theta / 2.0)
            goal.pose.pose.orientation.w = math.cos(userdata.waypoint.theta / 2.0)
            self._client.send_goal(self._action_topic, goal)
        except Exception as error:  # pylint: disable=broad-except
            Logger.logwarn("Could not send the waypoint to '%s': %s" % (self._action_topic, error))
            return 'failed'
        self._is_sent = True
        return None

    def on_exit(self, userdata):
        self._cancel_goal()

    def on_pause(self):
        self._cancel_goal()

    def on_resume(self, userdata):
        self.on_enter(userdata)

    def on_stop(self):
        self._cancel_goal()

    def _cancel_goal(self):
        """Stop the robot when the state ends before the robot arrives."""
        if self._is_sent and self._client.is_active(self._action_topic):
            self._client.cancel(self._action_topic)
        self._is_sent = False
