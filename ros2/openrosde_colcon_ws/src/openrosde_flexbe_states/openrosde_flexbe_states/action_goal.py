"""Goal that a state sends to an action server, follows, and cancels when the state ends before the goal does."""

import time

from action_msgs.msg import GoalStatus
from action_msgs.srv import CancelGoal
from flexbe_core import Logger
from flexbe_core.core.ros_state import RosState
from rclpy.action import ActionClient
from rclpy.clock import Clock, ClockType

STATUS_NAMES = {
    GoalStatus.STATUS_UNKNOWN: 'UNKNOWN',
    GoalStatus.STATUS_ACCEPTED: 'ACCEPTED',
    GoalStatus.STATUS_EXECUTING: 'EXECUTING',
    GoalStatus.STATUS_CANCELING: 'CANCELING',
    GoalStatus.STATUS_SUCCEEDED: 'SUCCEEDED',
    GoalStatus.STATUS_CANCELED: 'CANCELED',
    GoalStatus.STATUS_ABORTED: 'ABORTED',
}


class SentGoal:
    """One goal on its way, from its request to its result, whatever becomes of the state that sent it."""

    def __init__(self, node, client, topic, goal):
        self._node = node
        self._client = client
        self._handle = None
        self._is_cancel_wanted = False
        self._is_refusal_told = False
        self.topic = topic
        self.status = GoalStatus.STATUS_UNKNOWN
        self.result = None
        self.has_ended = False
        self.is_given_up = False
        self.is_lost = False
        self.cancel_time = 0.0
        self._servers = self._find_servers()
        client.send_goal_async(goal).add_done_callback(self._read_answer)

    def _find_servers(self):
        """Return the identifiers of the servers of the action, which a server that starts again does not keep."""
        return {tuple(server.endpoint_gid) for server in self._node.get_publishers_info_by_topic(self.topic + '/_action/status')}

    def has_server(self):
        """Return whether the server that took the goal is still there."""
        return not self._servers.isdisjoint(self._find_servers())

    def _read_answer(self, future):
        """Read whether the server accepted the goal, and wait for its result then."""
        try:
            handle = future.result()
        except Exception as error:  # pylint: disable=broad-except
            Logger.localwarn("The goal of '%s' got no answer: %s", self.topic, error)
            handle = None
        if handle is None or not handle.accepted:
            self._end(GoalStatus.STATUS_ABORTED)
            return
        self.status = GoalStatus.STATUS_ACCEPTED
        self._handle = handle
        self.request_result()
        if self._is_cancel_wanted:
            self.request_cancel()

    def request_result(self):
        """Ask the server for the result of the goal, once it has accepted the goal."""
        if self._handle is not None:
            self._handle.get_result_async().add_done_callback(self._read_result)

    def _read_result(self, future):
        """Read the result of the goal, which the server gives once for each time that it was asked."""
        if self.has_ended:
            return
        try:
            response = future.result()
        except Exception as error:  # pylint: disable=broad-except
            Logger.localwarn("The goal of '%s' gave no result: %s", self.topic, error)
            self._end(GoalStatus.STATUS_ABORTED)
            return
        self.result = response.result
        self._end(response.status)

    def _end(self, status):
        self.status = status
        self.has_ended = True

    def needs_cancel(self):
        """Return whether the state wants the goal to end and its server has not agreed yet."""
        return self._is_cancel_wanted and not self.has_ended

    def request_cancel(self):
        """Ask the server to cancel the goal, at once or when it has accepted the goal."""
        self._is_cancel_wanted = True
        if self._handle is not None and self._client.server_is_ready():
            self._handle.cancel_goal_async().add_done_callback(self._read_cancel)

    def _read_cancel(self, future):
        """Read whether the server cancels the goal."""
        try:
            response = future.result()
        except Exception as error:  # pylint: disable=broad-except
            Logger.localwarn("The cancel of the goal of '%s' got no answer: %s", self.topic, error)
            return
        # A server written in Python refuses with no error code and no goal in its answer.
        if response.return_code == CancelGoal.Response.ERROR_REJECTED or response.return_code == CancelGoal.Response.ERROR_NONE and not response.goals_canceling:
            if not self._is_refusal_told:
                Logger.logerr("The server of '%s' refuses to cancel its goal, so the robot may still move, and the cancel is sent again until it agrees.", self.topic)
            self._is_refusal_told = True
            return
        self._is_cancel_wanted = False
        # A server that started again does not know the goal any more.
        if response.return_code == CancelGoal.Response.ERROR_UNKNOWN_GOAL_ID:
            self._end(GoalStatus.STATUS_ABORTED)


class ActionGoal:
    """
    Goal of one state, sent to an action server.

    The client of FlexBE follows one goal of each action for the whole behavior, waits for ever for the end of a goal whose server is gone, and refuses every later one then.
    This class follows the goal of its own state alone, so that two states in parallel never mix theirs, and gives it up once its server is gone.
    A canceled goal is canceled again until its server agrees, also after the state has ended, such as when the connection to the robot comes back.
    """

    # Seconds to wait for the end of a canceled goal of the same action before the next one, which takes a moment, from its cancel or from the start of the state, whichever comes last.
    PREVIOUS_GOAL_TIMEOUT = 5.0

    # Seconds without the server after which a goal counts as lost.
    LOST_SERVER_TIMEOUT = 2.0

    # Seconds to wait for the server before the goal is sent, which a new client takes a moment to find.
    SERVER_TIMEOUT = 1.0

    # Seconds between two requests to cancel the same goal.
    CANCEL_PERIOD = 1.0

    # What the states share: one client for each action, the goals that they canceled, and the timer that cancels them again.
    _clients = {}
    _canceled_goals = []
    _cancel_timer = None

    def __init__(self, topic, action_type):
        self._topic = topic
        self._start_time = 0.0
        self._server_time = 0.0
        self._is_server_missed = False
        self._goal = None
        self.is_sent = False
        self._node = RosState._node  # pylint: disable=protected-access
        if (topic, action_type) not in self._clients:
            self._clients[topic, action_type] = ActionClient(self._node, action_type, topic)
        self._client = self._clients[topic, action_type]

    def start(self):
        """Forget what the state did before, when it starts or resumes."""
        self._start_time = time.monotonic()
        self._goal = None
        self.is_sent = False

    def is_ready(self):
        """Return whether the state may send its goal, once every canceled goal of the same action has ended."""
        self._take_lost_goals_back()
        canceled_goals = [goal for goal in list(self._canceled_goals) if goal.topic == self._topic and not goal.has_ended and not goal.is_given_up]
        if not canceled_goals:
            return True
        if time.monotonic() - max(self._start_time, *(goal.cancel_time for goal in canceled_goals)) < self.PREVIOUS_GOAL_TIMEOUT:
            return False
        Logger.logwarn("The canceled goal before this one never ended on '%s', so the next one does not wait for it any more.", self._topic)
        for goal in canceled_goals:
            goal.is_given_up = True
        return True

    def _take_lost_goals_back(self):
        """Wait again for each canceled goal that was lost with its server once that server is back, since the robot may still follow it, and return whether there is one."""
        lost_goals = [goal for goal in list(self._canceled_goals) if goal.topic == self._topic and goal.is_lost and not goal.has_ended and goal.has_server()]
        for goal in lost_goals:
            goal.is_lost = goal.is_given_up = False
            goal.cancel_time = time.monotonic()
            goal.request_result()
        return bool(lost_goals)

    def send(self, goal):
        """Send the goal, or raise an error when the server is not available."""
        if not self._client.wait_for_server(self.SERVER_TIMEOUT):
            raise RuntimeError('no server offers this action')
        # The server may have come back during the wait.
        if self._take_lost_goals_back():
            raise RuntimeError('the server is back with a goal that has to be canceled first')
        self._goal = SentGoal(self._node, self._client, self._topic, goal)
        self._server_time = time.monotonic()
        self._is_server_missed = False
        self.is_sent = True

    def is_running(self):
        """Return whether the goal still runs, and give it up once its server is gone."""
        if self._goal is None or self._goal.has_ended or self._goal.is_given_up:
            return False
        if self._goal.has_server():
            self._server_time = time.monotonic()
            # A result that the server sent while it was out of sight never arrives, so ask for it again.
            if self._is_server_missed and self._client.server_is_ready():
                self._is_server_missed = False
                self._goal.request_result()
        elif time.monotonic() - self._server_time > self.LOST_SERVER_TIMEOUT:
            Logger.logwarn("The server of '%s' is gone, so nothing tells whether the robot still moves.", self._topic)
            self._goal.is_lost = self._goal.is_given_up = True
            return False
        else:
            self._is_server_missed = True
        return True

    def has_succeeded(self):
        """Return whether the server reached the goal, which no result tells when the server refused it."""
        return self._goal is not None and self._goal.has_ended and self._goal.status == GoalStatus.STATUS_SUCCEEDED

    def get_result(self):
        """Return the result of the goal, or None when it ended without one."""
        return self._goal.result if self._goal is not None else None

    def get_status_string(self):
        """Return how the goal ended, for a message."""
        if self._goal is None:
            return 'NOT SENT'
        return 'LOST' if self._goal.is_given_up else STATUS_NAMES.get(self._goal.status, 'UNKNOWN')

    def cancel(self):
        """Cancel the goal when the state ends before the goal does, so that the robot stops."""
        if self.is_sent and not self._goal.has_ended:
            self._goal.cancel_time = time.monotonic()
            self._canceled_goals.append(self._goal)
            self._goal.request_cancel()
            if ActionGoal._cancel_timer is None:
                # The clock of a simulation can stand still.
                ActionGoal._cancel_timer = self._node.create_timer(self.CANCEL_PERIOD, self._cancel_again, clock=Clock(clock_type=ClockType.STEADY_TIME))
        self.is_sent = False

    @classmethod
    def _cancel_again(cls):
        """Cancel every goal again whose server has not agreed yet, and forget those that nobody waits for any more."""
        for goal in list(cls._canceled_goals):
            if goal.needs_cancel():
                goal.request_cancel()
            elif goal.has_ended or goal.is_given_up:
                cls._canceled_goals.remove(goal)
