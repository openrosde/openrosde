#!/usr/bin/env python3

"""Check that the FlexBE state 'SrdfStateToMoveit' says 'reached' only for an arm that stands at its pose.

It stands in for MoveIt with an arm of one joint that exists in this script alone, and that treats a second goal as MoveIt does: it refuses that goal, and calls the running one a success at once, while the arm moves on.
Nothing moves.

Usage: python3 ./ci/check-moveit-state.py
"""

import os
import threading
import time
from types import SimpleNamespace

import rclpy
from flexbe_core.core.ros_state import RosState
from flexbe_core.proxy import ProxyPublisher, ProxySubscriberCached
from moveit_msgs.action import MoveGroup
from moveit_msgs.msg import Constraints, JointConstraint, MoveItErrorCodes
from openrosde_flexbe_states.srdf_state_to_moveit import SrdfStateToMoveit
from rclpy.action import ActionClient, ActionServer
from rclpy.callback_groups import ReentrantCallbackGroup
from rclpy.executors import MultiThreadedExecutor
from rclpy.qos import DurabilityPolicy, QoSProfile
from sensor_msgs.msg import JointState
from std_msgs.msg import String

ACTION = "/openrosde_ci/move_group"
SRDF_TOPIC = "/openrosde_ci/robot_description_semantic"
SrdfStateToMoveit.JOINT_TOPIC = "/openrosde_ci/joint_states"
SrdfStateToMoveit.STOP_TOPIC = "/openrosde_ci/trajectory_execution_event"

# Pose of the joint by name, in radians, and its speed, in radians per second.
POSES = {"far": 2.0, "home": 0.0}
SPEED = 1.0
SRDF = '<robot name="ci">%s</robot>' % "".join('<group_state name="%s" group="arm"><joint name="joint" value="%s"/></group_state>' % pose for pose in POSES.items())

# Seconds between two steps of the arm and of the states, and seconds after which a trial has failed.
PERIOD = 0.05
TIME_LIMIT = 15.0


class SimulatedArm:
    """Arm of one joint behind an action of MoveIt."""

    def __init__(self, node):
        self.position = 0.0
        self.target = None
        self.is_mixed_up = False
        group = ReentrantCallbackGroup()
        self.publisher = node.create_publisher(JointState, SrdfStateToMoveit.JOINT_TOPIC, 10)
        node.create_timer(PERIOD, self.move, callback_group=group)
        node.create_subscription(String, SrdfStateToMoveit.STOP_TOPIC, self.stop, 10, callback_group=group)
        self.server = ActionServer(node, MoveGroup, ACTION, self.run_goal, callback_group=group)

    def move(self):
        if self.target is not None:
            distance = self.target - self.position
            self.position += max(-SPEED * PERIOD, min(SPEED * PERIOD, distance))
            if self.position == self.target:
                self.target = None
        self.publisher.publish(JointState(name=["joint"], position=[self.position]))
        # A gripper publishes its fingers in messages of their own on the same topic.
        self.publisher.publish(JointState(name=["finger"], position=[0.0]))

    def stop(self, _message):
        self.target = None

    def run_goal(self, goal):
        if self.target is not None:
            self.is_mixed_up = True
            goal.abort()
            return self.create_result(MoveItErrorCodes.CONTROL_FAILED)
        self.is_mixed_up = False
        self.target = goal.request.request.goal_constraints[0].joint_constraints[0].position
        while self.target is not None and not self.is_mixed_up:
            time.sleep(PERIOD)
        # The state may read its result only after the last position.
        time.sleep(2 * PERIOD)
        goal.succeed()
        return self.create_result(MoveItErrorCodes.SUCCESS)

    @staticmethod
    def create_result(error_code):
        result = MoveGroup.Result()
        result.error_code.val = error_code
        return result


def run_states(arm, *states):
    """Run states side by side, as a concurrency container does, and return the outcome of each with the position of the arm at that time."""
    outcomes = {}
    userdata = SimpleNamespace()
    for state in states:
        state.on_enter(userdata)
    end = time.monotonic() + TIME_LIMIT
    while len(outcomes) < len(states) and time.monotonic() < end:
        for state in states:
            if state not in outcomes:
                # Call the method of the class, since the one of the object also reports each outcome to the FlexBE WebUI.
                outcome = SrdfStateToMoveit.execute(state, userdata)
                if outcome is not None:
                    outcomes[state] = (outcome, round(arm.position, 2))
                    state.on_exit(userdata)
        time.sleep(PERIOD)
    return [outcomes.get(state, ("no outcome", round(arm.position, 2))) for state in states]


def main():
    rclpy.init()
    node = rclpy.create_node("openrosde_ci_moveit_state")
    executor = MultiThreadedExecutor(num_threads=8)
    executor.add_node(node)
    RosState.initialize_ros(node)
    ProxyPublisher.initialize(node)
    ProxySubscriberCached.initialize(node)
    arm = SimulatedArm(node)
    srdf_publisher = node.create_publisher(String, SRDF_TOPIC, QoSProfile(depth=1, durability=DurabilityPolicy.TRANSIENT_LOCAL))
    srdf_publisher.publish(String(data=SRDF))
    threading.Thread(target=executor.spin, daemon=True).start()
    failures = 0

    def report(is_right, text, result):
        nonlocal failures
        print("  %s  %s: %s" % ("ok  " if is_right else "FAIL", text, result), flush=True)
        failures += not is_right

    def create_state(pose):
        return SrdfStateToMoveit(pose, action_topic=ACTION, srdf_topic=SRDF_TOPIC)

    far, home = create_state("far"), create_state("home")
    result = run_states(arm, far)
    report(result == [("reached", POSES["far"])], "reaches a pose", result)

    arm.position = 1.0
    result = run_states(arm, far, home)
    report(result == [("reached", POSES["far"]), ("reached", POSES["home"])], "reaches the poses of two states in parallel, one after the other", result)

    # Another program knows nothing of the states, so its goal comes during the motion.
    client = ActionClient(node, MoveGroup, ACTION)
    client.wait_for_server(TIME_LIMIT)
    foreign_goal = MoveGroup.Goal()
    foreign_goal.request.goal_constraints.append(Constraints(joint_constraints=[JointConstraint(joint_name="joint", position=0.5)]))
    threading.Timer(1.0, client.send_goal_async, [foreign_goal]).start()
    result = run_states(arm, far)
    time.sleep(0.5)
    position = arm.position
    time.sleep(0.5)
    report(result[0][0] == "control_failed" and arm.position == position != POSES["far"], "says that a pose is not reached when another goal comes, and stops the arm", result)

    result = run_states(arm, home)
    report(result == [("reached", POSES["home"])], "reaches the next pose after that", result)

    print("The check of the MoveIt state passed." if not failures else "The check of the MoveIt state failed %d times." % failures, flush=True)
    # The threads of the executor still run, and nothing is left to save.
    os._exit(1 if failures else 0)


if __name__ == "__main__":
    main()
