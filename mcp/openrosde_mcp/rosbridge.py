"""Read ROS through the 'rosbridge' of this computer, the same way on ROS 1 and ROS 2.

This client can subscribe to a topic and call the few services of 'rosapi' that describe the graph, and it refuses to send anything else, so no tool of the server can publish a message or call a service that moves a robot.
"""

import asyncio
import json
import re

from websockets.asyncio.client import connect
from websockets.exceptions import WebSocketException

ALLOWED_OPERATIONS = ("subscribe", "unsubscribe", "call_service")
ALLOWED_SERVICES = ("/rosapi/topics", "/rosapi/nodes", "/rosapi/services", "/rosapi/message_details")
CONTROL_PATTERN = re.compile(r"\x1b(?:\[[0-?]*[ -/]*[@-~]|\][^\x07\x1b]*(?:\x07|\x1b\\)|[@-_])|[\x00-\x08\x0b-\x1f\x7f-\x9f]")
LONGEST_TEXT = 1000
LONGEST_LIST = 50


class RosbridgeError(Exception):
    """A question that 'rosbridge' did not answer."""


def shorten(value):
    """Return a value from ROS without control characters, and with its long texts and lists cut, such as the pixels of an image."""
    if isinstance(value, str):
        text = CONTROL_PATTERN.sub("", value[: 2 * LONGEST_TEXT])
        return text if len(value) <= LONGEST_TEXT else f"{text[:LONGEST_TEXT]}... (cut from {len(value)} characters)"
    if isinstance(value, dict):
        return {shorten(key): shorten(item) for key, item in value.items()}
    if isinstance(value, list):
        return [shorten(item) for item in value[:LONGEST_LIST]] + ([f"... (cut from {len(value)} items)"] if len(value) > LONGEST_LIST else [])
    return value


class Rosbridge:
    """The 'rosbridge' of this computer, whose address no tool can change."""

    def __init__(self, port=9090):
        self.address = f"ws://127.0.0.1:{port}"

    async def send(self, socket, operation, **fields):
        """Send one of the allowed operations, and refuse any other."""
        if operation not in ALLOWED_OPERATIONS or (operation == "call_service" and fields["service"] not in ALLOWED_SERVICES):
            raise RosbridgeError(f"This server never sends '{operation}' with {fields}.")
        await socket.send(json.dumps({"op": operation, **fields}))

    async def exchange(self, function, timeout):
        """Run a function with a connection, and turn every failure of the connection into one message."""
        try:
            async with asyncio.timeout(timeout + 5), connect(self.address, proxy=None, max_size=100_000_000, open_timeout=5, close_timeout=1) as socket:
                return await function(socket)
        except (OSError, TimeoutError, WebSocketException) as error:
            raise RosbridgeError("'rosbridge' does not answer on port 9090 of this computer, so start the launch file 'rosbridge_server_default' of the session first.") from error

    async def ask(self, socket, service, arguments):
        """Return the answer of a service of 'rosapi' over an open connection."""
        await self.send(socket, "call_service", id="openrosde-mcp", service=service, args=arguments)
        while True:
            answer = json.loads(await socket.recv())
            if answer.get("op") == "service_response":
                if not answer.get("result", True):
                    raise RosbridgeError(f"'{service}' failed: {shorten(str(answer.get('values')))}")
                return answer["values"]

    async def call(self, service, **arguments):
        """Return the answer of a service of 'rosapi'."""
        return await self.exchange(lambda socket: self.ask(socket, service, arguments), 10)

    async def read(self, topic, count, timeout):
        """Return up to a number of messages of a topic, those that arrive before the timeout."""

        async def listen(socket):
            # Look for the topic first, since 'rosbridge' of ROS 2 tells nobody that it does not exist.
            if topic not in (await self.ask(socket, "/rosapi/topics", {}))["topics"]:
                raise RosbridgeError(f"ROS has no topic '{topic}' now.")
            messages = []
            await self.send(socket, "subscribe", id="openrosde-mcp", topic=topic, queue_length=1)
            try:
                async with asyncio.timeout(timeout):
                    while len(messages) < count:
                        answer = json.loads(await socket.recv())
                        if answer.get("op") == "publish" and answer.get("topic") == topic:
                            messages.append(shorten(answer["msg"]))
                        elif answer.get("op") == "status" and answer.get("level") == "error":
                            raise RosbridgeError(f"'rosbridge' refused '{topic}': {shorten(str(answer.get('msg')))}")
            except TimeoutError:
                pass
            await self.send(socket, "unsubscribe", id="openrosde-mcp", topic=topic)
            return messages

        return await self.exchange(listen, timeout)
