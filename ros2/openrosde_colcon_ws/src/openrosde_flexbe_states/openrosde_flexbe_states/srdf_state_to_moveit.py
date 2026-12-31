"""State that moves an arm to a pose that its SRDF names, with MoveIt."""

import math
import time
import xml.etree.ElementTree as ElementTree

from flexbe_core import EventState, Logger
from flexbe_core.proxy import ProxyPublisher, ProxySubscriberCached
from flexbe_core.proxy.qos import QOS_LATCH
from moveit_msgs.action import MoveGroup
from moveit_msgs.msg import Constraints, JointConstraint, MoveItErrorCodes
from sensor_msgs.msg import JointState
from std_msgs.msg import String

from openrosde_flexbe_states.action_goal import ActionGoal


class SrdfStateToMoveit(EventState):
    """
    Move an arm to a pose that its SRDF names, with the arguments, the outcomes, and the output keys of the state of the same name on ROS 1.

    MoveIt runs one motion at a time, so a state that starts during the motion of another waits for its end.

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
    <= control_failed           The arm did not follow its plan, or another goal of MoveIt came during its motion.
    <= param_error              No SRDF arrived, or it does not name the pose.
    """

    # Seconds to wait for the SRDF, which MoveIt publishes once and keeps for whoever comes later.
    SRDF_TIMEOUT = 5.0

    # Seconds that MoveIt may plan, and distance to the pose at which a joint has arrived, in radians or meters.
    PLANNING_TIME = 5.0
    JOINT_TOLERANCE = 0.001

    # Distance to the pose, in radians or meters, beyond which a joint has not arrived, whatever MoveIt says.
    ARRIVAL_TOLERANCE = 0.05

    # Topic of the positions of the joints, and topic on which MoveIt takes the word 'stop' for the motion that it runs.
    JOINT_TOPIC = '/joint_states'
    STOP_TOPIC = '/trajectory_execution_event'

    # State whose goal runs, for each action, since MoveIt takes a second goal badly: it calls the first one a success at once, while the arm moves on, and can crash at the end of that motion.
    _busy_states = {}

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
        self._outcome = None
        self._joints = {}
        self._positions = {}
        self._goal = ActionGoal(self._action_topic, MoveGroup)
        ProxySubscriberCached().subscribe(self.JOINT_TOPIC, JointState, callback=self._read_positions, inst_id=id(self))
        self._stop_publisher = ProxyPublisher({self.STOP_TOPIC: String})
        self._subscriber = ProxySubscriberCached({self._srdf_topic: String}, qos=QOS_LATCH, inst_id=id(self))

    def on_enter(self, userdata):
        self._enter_time = time.monotonic()
        self._outcome = None
        self._goal.start()

    def execute(self, userdata):
        """Return the outcome of the state, which stays the same until the state starts again, so that nothing moves the robot while an operator decides about it."""
        if self._outcome is None:
            self._outcome = self._follow_goal(userdata)
        return self._outcome

    def _follow_goal(self, userdata):
        """Send the pose, wait until MoveIt is done with it, and return the outcome then."""
        if not self._goal.is_sent:
            return self._send_goal(userdata)
        if self._goal.is_running():
            return None
        self._release_action()
        result = self._goal.get_result()
        error_code = result.error_code.val if result is not None else None
        if self._goal.has_succeeded() and error_code == MoveItErrorCodes.SUCCESS:
            missed_joints = self._find_missed_joints()
            if not missed_joints:
                return 'reached'
            Logger.logerr("MoveIt says that '%s' reached '%s', but on '%s' these joints are more than %s away from it: %s. Another program may have sent a goal to MoveIt too, or the arm does not hold its position, so MoveIt has to stop.",
                          self._move_group, self._config_name, self.JOINT_TOPIC, self.ARRIVAL_TOLERANCE, ', '.join(missed_joints))
            self._stop_publisher.publish(self.STOP_TOPIC, String(data='stop'))
            return 'control_failed'
        Logger.logwarn("MoveIt did not bring '%s' to '%s': %s, with the error code %s", self._move_group, self._config_name, self._goal.get_status_string(), error_code)
        return 'control_failed' if error_code == MoveItErrorCodes.CONTROL_FAILED else 'planning_failed'

    def _read_positions(self, joint_state):
        """Keep the position of each joint, since an arm and its gripper may each publish their own on the same topic."""
        self._positions.update(zip(joint_state.name, joint_state.position))

    def _find_missed_joints(self):
        """Return every joint that is not at the pose, with its distance to it, where a joint that turns without end may be some turns away."""
        distances = {name: abs(math.remainder(self._positions[name] - position, math.tau)) if name in self._positions else None for name, position in self._joints.items()}
        return ['%s by %.3f' % (name, distance) if distance is not None else '%s without a position' % name
                for name, distance in distances.items() if distance is None or distance > self.ARRIVAL_TOLERANCE]

    def _release_action(self):
        """Let the next state send its goal, for which 'ActionGoal' still waits until a canceled one has ended."""
        if self._busy_states.get(self._action_topic) is self:
            del self._busy_states[self._action_topic]

    def _send_goal(self, userdata):
        """Send the pose to MoveIt once the SRDF is there, and return the outcome of the state when that fails."""
        if self._busy_states.get(self._action_topic, self) is not self or not self._goal.is_ready():
            return None
        srdf = self._subscriber.get_last_msg(self._srdf_topic)
        if srdf is None:
            if time.monotonic() - self._enter_time < self.SRDF_TIMEOUT:
                return None
            Logger.logwarn("No SRDF arrived on '%s' in %d seconds.", self._srdf_topic, self.SRDF_TIMEOUT)
            return 'param_error'
        try:
            robot_name, move_group, joints = self._find_pose(srdf.data)
        except (ElementTree.ParseError, KeyError, LookupError, ValueError) as error:
            Logger.logwarn("The SRDF of '%s' does not give the pose '%s': %s", self._srdf_topic, self._config_name, error)
            return 'param_error'

        self._joints = joints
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
            self._goal.send(goal)
            self._busy_states[self._action_topic] = self
        except Exception as error:  # pylint: disable=broad-except
            Logger.logwarn("Could not send the pose '%s' to '%s': %s", self._config_name, self._action_topic, error)
            return 'planning_failed'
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
        self._goal.cancel()
        self._release_action()

    def on_pause(self):
        self._goal.cancel()
        self._release_action()

    def on_resume(self, userdata):
        if self._outcome is None:
            self.on_enter(userdata)

    def on_stop(self):
        self._goal.cancel()
        self._release_action()
