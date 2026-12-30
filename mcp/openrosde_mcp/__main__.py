"""Start the MCP server of OpenRoSDE on the standard input and output, for the client that starts it."""

import argparse
import getpass
import sys
from pathlib import Path

from .command import Command
from .rosbridge import Rosbridge
from .server import create_server


def main():
    parser = argparse.ArgumentParser(prog="openrosde-mcp", description="MCP server of OpenRoSDE.", allow_abbrev=False)
    parser.add_argument("--repository", type=Path, default=Path.cwd(), help="Clone of OpenRoSDE to work with, the current folder by default.")
    parser.add_argument("--project", default=getpass.getuser(), help="Docker project, the name of the user by default.")
    parser.add_argument("--allow-changes", action="store_true", help="Also offer the tools that start and stop a simulation on this computer.")
    options = parser.parse_args()
    if not (options.repository / "openrosde").is_file():
        print(f"Error: '{options.repository}' is no clone of OpenRoSDE, so give one with '--repository'.", file=sys.stderr)
        return 2
    create_server(Command(options.repository.resolve(), options.project), Rosbridge(), options.allow_changes).run("stdio")
    return 0


if __name__ == "__main__":
    sys.exit(main())
