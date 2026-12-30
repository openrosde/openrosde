"""State that moves an arm to a pose that its SRDF names, with MoveIt."""

import time
import xml.etree.ElementTree as ElementTree

from action_msgs.msg import GoalStatus
from flexbe_core import EventState, Logger
from flexbe_core.proxy import ProxyActionClient, ProxySubscriberCached
from flexbe_core.proxy.qos import QOS_LATCH
from moveit_msgs.action import MoveGroup
from moveit_msgs.msg import Constraints, JointConstraint, MoveItErrorCodes
from std_msgs.msg import String


class SrdfStateToMoveit(EventState):
    """
    Move an arm to a pose that its SRDF names, with the arguments, the outcomes, and the output keys of the state of the same name on ROS 1.

    -- config_name    string    Name of the pose, a 'group_state' of the SRDF.
    -- move_group     string    Group of joints to move, or an empty string for the first group that has the pose.
    -- action_topic   string    Action of MoveIt that takes the goal.
    -- robot_name     string    Name of the robot in the SRDF, or an empty string for any.
    -- srdf_topic     string    Topic on which MoveIt publishes the SRDF.
    -- speed_scaling  float     Part of the top speed and acceleration of the joints to move at, above 0 and up to 1.

    #> config_name    string    Name of the pose.
    #> move_group     string    Group of joints that moved.
    #> robot_name     string    Name of the robot in the SRDF.
    #> action_topic   string    Action of MoveIt that took the goal.
    #> joint_values   float[]   Positions of the joints in the pose.
    #> joint_names    string[]  Names of the joints, in the order of their positions.

    <= reached                  The arm reached the pose.
    <= planning_failed          MoveIt is not available, refused the goal, or found no plan.
    <= control_failed           The arm did not follow its plan.
    <= param_error              No SRDF arrived, or it does not name the pose.
    """

    # Seconds to wait for the SRDF, which MoveIt publishes once and keeps for whoever comes later.
    SRDF_TIMEOUT = 5.0

    # Seconds to wait for the end of the goal before this one, which takes a moment to cancel.
    PREVIOUS_GOAL_TIMEOUT = 5.0

    # Seconds that MoveIt may plan, and distance to the pose at which a joint has arrived, in radians or meters.
    PLANNING_TIME = 5.0
    JOINT_TOLERANCE = 0.001

    def __init__(self, config_name, move_group='', action_topic='/move_group', robot_name='', srdf_topic='/robot_description_semantic', speed_scaling=1.0):
        super().__init__(outcomes=['reached', 'planning_failed', 'control_failed', 'param_error'],
                         output_keys=['config_name', 'move_group', 'robot_name', 'action_topic', 'joint_values', 'joint_names'])
        self._config_name = config_name
        self._move_group = move_group
        self._action_topic = action_topic
        self._robot_name = robot_name
        self._srdf_topic = srdf_topic
        # MoveIt takes 0 and any value out of range as the top speed, so refuse them.
        if not 0.0 < speed_scaling <= 1.0:
            raise ValueError("The 'speed_scaling' of '%s' is %s, which is not above 0 and up to 1." % (config_name, speed_scaling))
        self._speed_scaling = float(speed_scaling)
        self._enter_time = 0.0
        self._is_sent = False
        self._client = ProxyActionClient({self._action_topic: MoveGroup})
        self._subscriber = ProxySubscriberCached({self._srdf_topic: String}, qos=QOS_LATCH, inst_id=id(self))

    def on_enter(self, userdata):
        self._enter_time = time.monotonic()
        self._is_sent = False

    def execute(self, userdata):
        if not self._is_sent:
            return self._send_goal(userdata)
        if self._client.is_active(self._action_topic):
            return None
        result = self._client.get_result(self._action_topic)
        error_code = result.error_code.val if result is not None else None
        if self._client.get_status(self._action_topic) == GoalStatus.STATUS_SUCCEEDED and error_code == MoveItErrorCodes.SUCCESS:
            return 'reached'
        Logger.logwarn("MoveIt did not bring '%s' to '%s': %s, with the error code %s" % (self._move_group, self._config_name, self._client.get_status_string(self._action_topic), error_code))
        return 'control_failed' if error_code == MoveItErrorCodes.CONTROL_FAILED else 'planning_failed'

    def _send_goal(self, userdata):
        """Send the pose to MoveIt once the SRDF is there, and return the outcome of the state when that fails."""
        if self._client.is_active(self._action_topic) and time.monotonic() - self._enter_time < self.PREVIOUS_GOAL_TIMEOUT:
            return None
        srdf = self._subscriber.get_last_msg(self._srdf_topic)
        if srdf is None:
            if time.monotonic() - self._enter_time < self.SRDF_TIMEOUT:
                return None
            Logger.logwarn("No SRDF arrived on '%s' in %d seconds." % (self._srdf_topic, self.SRDF_TIMEOUT))
            return 'param_error'
        try:
            robot_name, move_group, joints = self._find_pose(srdf.data)
        except (ElementTree.ParseError, KeyError, LookupError, ValueError) as error:
            Logger.logwarn("The SRDF of '%s' does not give the pose '%s': %s" % (self._srdf_topic, self._config_name, error))
            return 'param_error'

        self._move_group = move_group
        userdata.config_name = self._config_name
        userdata.move_group = move_group
        userdata.robot_name = robot_name
        userdata.action_topic = self._action_topic
        userdata.joint_names = list(joints)
        userdata.joint_values = list(joints.values())

        goal = MoveGroup.Goal()
        goal.request.group_name = move_group
        goal.request.allowed_planning_time = self.PLANNING_TIME
        goal.request.num_planning_attempts = 1
        # Move by default at the limits of the joints that MoveIt knows, as the state of ROS 1 does.
        goal.request.max_velocity_scaling_factor = self._speed_scaling
        goal.request.max_acceleration_scaling_factor = self._speed_scaling
        goal.request.goal_constraints.append(Constraints(joint_constraints=[
            JointConstraint(joint_name=name, position=position, tolerance_above=self.JOINT_TOLERANCE, tolerance_below=self.JOINT_TOLERANCE, weight=1.0)
            for name, position in joints.items()]))
        # Plan from where the arm is, in the scene that MoveIt knows.
        goal.request.start_state.is_diff = True
        goal.planning_options.planning_scene_diff.is_diff = True
        goal.planning_options.planning_scene_diff.robot_state.is_diff = True
        try:
            self._client.send_goal(self._action_topic, goal)
        except Exception as error:  # pylint: disable=broad-except
            Logger.logwarn("Could not send the pose '%s' to '%s': %s" % (self._config_name, self._action_topic, error))
            return 'planning_failed'
        self._is_sent = True
        return None

    def _find_pose(self, srdf):
        """Return the robot, the group, and the positions of the joints of the pose in the SRDF, or raise an error."""
        robot = ElementTree.fromstring(srdf)
        if self._robot_name not in ('', robot.attrib['name']):
            raise LookupError("it describes the robot '%s'" % robot.attrib['name'])
        for pose in robot.iter('group_state'):
            if pose.attrib['name'] == self._config_name and self._move_group in ('', pose.attrib['group']):
                return robot.attrib['name'], pose.attrib['group'], {joint.attrib['name']: float(joint.attrib['value']) for joint in pose.iter('joint')}
        raise LookupError("no group '%s' has it" % self._move_group if self._move_group else 'no group has it')

    def on_exit(self, userdata):
        self._cancel_goal()

    def on_pause(self):
        self._cancel_goal()

    def on_resume(self, userdata):
        self.on_enter(userdata)

    def on_stop(self):
        self._cancel_goal()

    def _cancel_goal(self):
        """Stop the arm when the state ends before the arm arrives."""
        if self._is_sent and self._client.is_active(self._action_topic):
            self._client.cancel(self._action_topic)
        self._is_sent = False
