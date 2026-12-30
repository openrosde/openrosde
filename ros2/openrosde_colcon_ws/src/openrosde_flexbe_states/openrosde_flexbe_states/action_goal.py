"""Goal that a state sends to an action server, follows, and cancels when the state ends before the goal does."""

import time

from action_msgs.msg import GoalStatus
from flexbe_core import Logger
from flexbe_core.proxy import ProxyActionClient


class ActionGoal:
    """
    Goal of one state, sent to an action server through the client that FlexBE shares between the states.

    FlexBE waits for ever for the end of a goal whose server is gone, and refuses every later goal of that action until it starts again itself, even once the server is back.
    This class gives such a goal up instead, so that the state fails and the next goal goes through.
    """

    # Seconds to wait for the end of the goal before this one, which takes a moment to cancel.
    PREVIOUS_GOAL_TIMEOUT = 5.0

    # Seconds without the server after which a goal counts as lost.
    LOST_SERVER_TIMEOUT = 2.0

    # Seconds to wait for the server before the goal is sent, which a new client takes a moment to find.
    SERVER_TIMEOUT = 1.0

    def __init__(self, topic, action_type):
        self._topic = topic
        self._action_type = action_type
        self._start_time = 0.0
        self._server_time = 0.0
        self.is_sent = False
        self._client = ProxyActionClient({topic: action_type})

    def start(self):
        """Forget what the state did before, when it starts or resumes."""
        self._start_time = self._server_time = time.monotonic()
        self.is_sent = False

    def is_ready(self):
        """Return whether the state may send its goal, once the goal before it has ended or was given up."""
        if not self.is_running():
            return True
        if time.monotonic() - self._start_time < self.PREVIOUS_GOAL_TIMEOUT:
            return False
        Logger.logwarn("The goal before this one never ended on '%s', so it is given up." % self._topic)
        self._give_up()
        return True

    def send(self, goal):
        """Send the goal, or raise an error when the server is not available."""
        self._client.send_goal(self._topic, goal, wait_duration=self.SERVER_TIMEOUT)
        self._server_time = time.monotonic()
        self.is_sent = True

    def is_running(self):
        """Return whether the goal still runs, and give it up once its server is gone."""
        if not self._client.is_active(self._topic):
            return False
        if self._client.is_available(self._topic):
            self._server_time = time.monotonic()
        elif time.monotonic() - self._server_time > self.LOST_SERVER_TIMEOUT:
            Logger.logwarn("The server of '%s' is gone, so nothing tells whether the robot still moves." % self._topic)
            self._give_up()
            return False
        return True

    def has_succeeded(self):
        """Return whether the server reached the goal, which no result tells when the server refused it."""
        return self._client.get_status(self._topic) == GoalStatus.STATUS_SUCCEEDED

    def get_result(self):
        """Return the result of the goal, or None when it ended without one."""
        return self._client.get_result(self._topic)

    def get_status_string(self):
        """Return how the goal ended, for a message."""
        return self._client.get_status_string(self._topic)

    def cancel(self):
        """Cancel the goal when the state ends before the goal does, so that the robot stops."""
        if self.is_sent and self._client.is_active(self._topic):
            self._client.cancel(self._topic)
        self.is_sent = False

    def _give_up(self):
        """Replace the client, the one way that FlexBE has to forget a goal that has not ended."""
        while self._client.is_active(self._topic):
            self._client.remove_client(self._topic)
        self._client.setup_client(self._topic, self._action_type)
