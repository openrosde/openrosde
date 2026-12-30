#!/usr/bin/env python3
"""Cancel the goals of a client of 'rosbridge' that goes silent while its robot moves.

'rosbridge' keeps a goal running when the client that sent it disconnects, so a robot would drive on to its target after its application crashed or lost the network.
Such a client publishes 'true' on '/goal_watchdog/heartbeat' several times per second from just before it sends a goal, and 'false' once the goal has ended.
When 'true' is the last message and nothing follows it for 'timeout' seconds, this node cancels every goal of the actions of 'actions', whoever sent them.
It cancels them again until the server of each action has taken a cancel, however long the network of the robot is gone too, or until the next heartbeat comes.
It only ever cancels, so it cannot move a robot, and it does nothing for a client that never publishes the heartbeat.
It watches one client at a time, since the heartbeat of a second one would hide that the first went silent.

Usage: ros2 launch openrosde_launch goal_watchdog_default.launch.xml [actions:="['/navigate_to_pose']"] [timeout:=1.0]
"""
import functools
import time

import rclpy
from action_msgs.srv import CancelGoal
from rclpy.executors import ExternalShutdownException
from rclpy.node import Node
from std_msgs.msg import Bool

# Time between two looks at the heartbeat, and time during which a lost client has its goals canceled again at each look, for a goal that was still on its way, in seconds.
PERIOD = 0.1
CANCEL_SECONDS = 2.0

# Time between two cancels after that, for a server that has not taken one yet, in seconds.
CANCEL_PERIOD = 1.0


class GoalWatchdog(Node):
    """Watches the heartbeat of one client, on the clock of the machine, since a simulated clock may stop."""

    def __init__(self):
        super().__init__("goal_watchdog")
        self.timeout = self.declare_parameter("timeout", 1.0).value
        actions = self.declare_parameter("actions", ["/navigate_to_pose"]).value
        self.clients_of_actions = {action: self.create_client(CancelGoal, f"{action}/_action/cancel_goal") for action in actions}
        self.last_beat = None
        self.lost_time = None
        self.request_time = None
        self.canceled_actions = set()
        self.create_subscription(Bool, "~/heartbeat", self.receive_heartbeat, 10)
        self.create_timer(PERIOD, self.look, clock=rclpy.clock.Clock(clock_type=rclpy.clock.ClockType.STEADY_TIME))
        self.get_logger().info(f"Watching the client that drives {', '.join(actions)}, with a timeout of {self.timeout} s.")

    def receive_heartbeat(self, message):
        self.last_beat = time.monotonic() if message.data else None
        self.lost_time = None

    def look(self):
        now = time.monotonic()
        if self.count_publishers("~/heartbeat") > 1:
            self.get_logger().error("Several nodes publish the heartbeat, so one that goes silent may go unnoticed.", throttle_duration_sec=5.0)
        if self.last_beat is not None and now - self.last_beat > self.timeout:
            self.last_beat = None
            self.lost_time = now
            self.canceled_actions = set()
            self.get_logger().warning(f"The client went silent for {self.timeout} s while its robot moved, so every goal is canceled.")
        if self.lost_time is None:
            return
        actions = set(self.clients_of_actions)
        if now - self.lost_time > CANCEL_SECONDS:
            actions -= self.canceled_actions
            if not actions:
                self.lost_time = None
                return
            if now - self.request_time < CANCEL_PERIOD:
                return
        self.request_time = now
        for action in sorted(actions):
            client = self.clients_of_actions[action]
            if client.service_is_ready():
                # A request without an identifier and without a time cancels every goal of the action.
                client.call_async(CancelGoal.Request()).add_done_callback(functools.partial(self.read_answer, action))
            else:
                self.get_logger().error(f"The action '{action}' is not there, so its goals cannot be canceled yet.", throttle_duration_sec=1.0)

    def read_answer(self, action, future):
        """Read whether the server of an action takes the cancel, as it also does when it has no goal."""
        # A server written in Python answers in the same way when it refuses, so only one written in C++ tells that it does.
        if future.result().return_code != CancelGoal.Response.ERROR_REJECTED:
            self.canceled_actions.add(action)
            return
        self.canceled_actions.discard(action)
        self.get_logger().error(f"The action '{action}' refuses to cancel its goals, so the robot may still move.", throttle_duration_sec=1.0)


def main():
    rclpy.init()
    try:
        rclpy.spin(GoalWatchdog())
    except (KeyboardInterrupt, ExternalShutdownException):
        pass
    rclpy.try_shutdown()


if __name__ == "__main__":
    main()
