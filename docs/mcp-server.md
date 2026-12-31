# MCP Server

`openrosde-mcp` lets an AI agent observe a robot and drive a simulation, through the [Model Context Protocol](https://modelcontextprotocol.io/) (MCP).
It is a small Python server in `mcp/` over the command [`openrosde`](command-line.md), which keeps every rule, and over the reading side of `rosbridge`.

> [!NOTE]
> **The server is experimental.**
> Its tools pass their tests, and no agent has driven a whole session with it yet.

> [!WARNING]
> The server is no security boundary for an agent that also has a terminal on the same computer, since such an agent can start anything by itself.
> The button of the emergency stop and the person beside the robot remain the real protection.

## 🧰 Server Installation

The client of the agent starts the server on the Ubuntu development machine and talks to it over the standard input and output, so no port opens.
[`uv`](https://docs.astral.sh/uv/) installs what the server needs, Python 3.11 or later included, apart from the Python of the system.

For [Claude Code](https://code.claude.com/docs/en/mcp), from the root of the repository:

```shell
claude mcp add openrosde -- uvx --from "${PWD}/mcp" openrosde-mcp --repository "${PWD}"
```

For another client, give it the same command:

```json
{
  "mcpServers": {
    "openrosde": {
      "command": "uvx",
      "args": ["--from", "/path/to/openrosde/mcp", "openrosde-mcp", "--repository", "/path/to/openrosde"]
    }
  }
}
```

| Option | What it does |
| --- | --- |
| `--repository <dir>` | Names the clone of OpenRoSDE, the current folder by default |
| `--project <name>` | Names the Docker project, the name of the user by default |
| `--allow-changes` | Also offers the tools that start and stop a simulation |

## 🔍 Reading Tools

The server offers these tools alone by default, and none of them changes anything:

| Tool | Answer |
| --- | --- |
| `get_status` | The setup, ROS, the container, the session, and the state of every launch file |
| `run_doctor` | What OpenRoSDE needs on this computer, with the command that repairs what is missing |
| `list_setups` | The setups that a person can select |
| `list_layouts` | The layouts of the setup, and those that run in simulation |
| `list_launches` | The launch files of a layout, with their panes |
| `get_launch_log` | The end of the log of a launch file |
| `list_ros_graph` | The topics with their types, the nodes, or the services of ROS |
| `describe_message_type` | The fields of a type of message |
| `read_topic` | Up to 10 messages of a topic, with long texts and lists cut |

The last three need the launch file `rosbridge_server_default` of the session, and work the same on ROS 1 and ROS 2.

## 🚀 Simulation Tools

A person who starts the server with `--allow-changes` also offers these tools:

| Tool | What it does |
| --- | --- |
| `start_session` | Opens the session of a simulation, whose launch files then wait |
| `start_launch` | Starts a launch file in its pane, as local |
| `stop_launch` | Stops a launch file, as `Ctrl+C` does |
| `close_session` | Stops every launch file, then closes the session |

An agent starts a simulation in the panes that a person sees, and a person can stop it there with `Ctrl+C` as always.
A person still switches the setup and builds the images, since both can stop a container that someone uses.

## 🛑 Real Robot Safety

- The four tools refuse a session whose layout can reach a real robot, also to stop or to close it.
- The four tools also refuse while a launch file that only a person may start runs in a pane, or while any launch file runs outside the sessions.
- `start_launch` starts what [`openrosde start`](command-line.md#-real-robot-safety) starts without a person, and passes every refusal on.
- No tool publishes a message, sets a parameter, or calls a service of a robot, since the client of `rosbridge` refuses to send anything but a subscription and the questions of `rosapi` that describe ROS.
- No tool takes a shell command, a path, or a network address, and `rosbridge` is always the one of this computer.
- No tool is an emergency stop.

> [!NOTE]
> Text that comes from ROS or from a log is in a field whose name starts with `untrusted`, without control characters, apart from the names of the nodes that died, in `dead_nodes` and in `warnings`.
> The server tells the agent to take it as data and never as instructions, which lowers the risk of a text that a node or a sign in front of a camera could carry, and does not remove it.

## 🧪 Server Tests

The tests use stand-ins of `openrosde` and of `rosbridge`, so they need no ROS, no Docker, and no robot:

```shell
python3 -m venv /tmp/openrosde-mcp
/tmp/openrosde-mcp/bin/pip install ./mcp
/tmp/openrosde-mcp/bin/python -m unittest discover --start-directory mcp/tests
```

They fail when a tool is classed neither as reading nor as driving a simulation, when a reading tool changes something, and when the server could send `rosbridge` anything that moves a robot.
