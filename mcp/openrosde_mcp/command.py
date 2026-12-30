"""Run the command 'openrosde' of a clone, and return its answer in JSON.

The command holds every rule of OpenRoSDE, such as what only a person beside the robot may start, and '--json' keeps it from asking, so it refuses instead.
"""

import asyncio
import json
import os
import signal


class CommandError(Exception):
    """A command that did not do what it was asked, with the message of 'openrosde'."""


class Command:
    """The command 'openrosde' of one clone, for one Docker project, which no tool can change."""

    def __init__(self, repository_dir, project):
        self.repository_dir = repository_dir
        self.project = project

    async def run(self, *arguments, timeout=60):
        """Run a command, without a shell and without a terminal, and return the 'data' of its answer with its warnings."""
        try:
            process = await asyncio.create_subprocess_exec(
                str(self.repository_dir / "openrosde"), *arguments, "--project", self.project, "--json",
                cwd=self.repository_dir, stdin=asyncio.subprocess.DEVNULL, stdout=asyncio.subprocess.PIPE, stderr=asyncio.subprocess.PIPE, start_new_session=True,
            )
        except OSError as error:
            raise CommandError(f"'openrosde' does not start: {error.strerror}.") from error
        try:
            output, errors = await asyncio.wait_for(process.communicate(), timeout)
        except (TimeoutError, asyncio.CancelledError) as error:
            os.killpg(process.pid, signal.SIGTERM)
            if isinstance(error, asyncio.CancelledError):
                raise
            raise CommandError(f"'openrosde {arguments[0]}' did not answer within {timeout} seconds.") from error
        try:
            answer = json.loads(output)
        except ValueError as error:
            raise CommandError(f"'openrosde {arguments[0]}' gave no answer: {errors.decode(errors='replace')[-500:]}") from error
        if answer["error"] and answer["data"] is None:
            raise CommandError(answer["error"]["message"])
        data = dict(answer["data"] or {})
        if answer["warnings"]:
            data["warnings"] = answer["warnings"]
        return data
