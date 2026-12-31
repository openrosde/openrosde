# Command Line

`openrosde` is one command over the scripts of OpenRoSDE, for a person at a terminal and for a program.
It shows what is selected and what runs, starts and stops the launch files of a [`tmux`](https://github.com/tmux/tmux/wiki) session, and calls the entry scripts for the rest.
Every script keeps its name and works the same without it.

## 🧰 Available Commands

Run the command from the root of the repository on the Ubuntu development machine:

```shell
./openrosde status
```

It needs nothing beyond Python 3.8, which every release of Ubuntu since 20.04 holds or exceeds.
`./openrosde help` prints the commands and their options:

| Command | What it does |
| --- | --- |
| `status` | Shows the setup, the version of ROS, the container, and the state of every launch file |
| `dashboard` | Shows the same on a screen that takes keys, or prints it as text with `--once` |
| `logs <launch>` | Prints the end of the log of a launch file, 100 lines or `--lines <count>` |
| `list <kind>` | Lists the `platforms`, the `setups`, the `layouts`, or the `launches` of a layout |
| `doctor` | Checks what OpenRoSDE needs on this machine, and names the command that repairs what is missing |
| `switch <setup>` | Runs `SWITCH-ROBOT-SETUP.bash` |
| `build` | Runs `BUILD-DOCKER-IMAGE.bash`, or for `--local` builds every image on this machine with the Docker cache, which takes hours the first time |
| `enter` | Runs `RUN-DOCKER-CONTAINER.bash` |
| `run` | Runs `RUN-TMUX-SESSION.bash`, without attaching to the session for `--detach` |
| `setup-machine` | Runs `SETUP-DEVEL-MACHINE.bash`, which asks for the password of `sudo` |
| `restart-chrony` | Runs `RESTART-CHRONY-SERVICE.bash`, which asks for the password of `sudo` |
| `bringup <host>` | Runs `BRINGUP-ROS-ROBOT.bash` with the host name or the IP address of the ROS master, which ROS 2 does not read, and which never selects the robot, as [Real Robot Safety](#-real-robot-safety) describes |
| `start <launch>` | Starts a launch file in its pane, as local, or as remote with `--remote`, and watches it for three seconds, so that one that fails at once is no success |
| `stop <launch>` | Stops a launch file as `Ctrl+C` does, and waits for its end |
| `restart <launch>` | Stops a launch file, and starts it again in the same mode |
| `close` | Stops the launch files of the panes, closes the session, then ends the shells that it leaves in the container, apart from one that still runs a program |

- `<launch>` is a pane, such as `1.1` for the first pane of the tab `1 Robot`, or the name of a launch file, with or without its extension.
- `robot.1` names that pane too, whatever number its tab has, as the files of the session and the answers in JSON do.
- `--project <name>` names the Docker project, as the first argument of the scripts does, and is `$USER` by default, in lowercase and with a dash for a character that Docker refuses, such as a dot.
- `--layout <name>` names the layout of `run` and of `list launches`, the simulation of the setup by default, such as `default-gazebo`.

A launch file always starts in its usual pane, so you see there what a program started, and stop it with `Ctrl+C` as always.

## 📊 Session Dashboard

`RUN-TMUX-SESSION.bash` opens the dashboard as the tab `Dashboard`, which holds the number 0, and `./openrosde dashboard` shows it in any other terminal.
It fits in 80 columns by 24 lines, works over SSH, and draws no color when [`NO_COLOR`](https://no-color.org/) is set:

```
 OpenRoSDE  turtlebot3-ros2 / default-gazebo             Up 0:12:40  16:04:12
 ROS 2 Lyrical, domain 30, this machine only  Container Running
 Rosbridge On, for the network  CPU 23 %  RAM 6.2/15.4 GB
────────────────────────────────────────────────────────────────────────────────
  Pane  State              Since    Launch File
> 1.1   ▸ Running, local   0:12:31  turtlebot3_bringup_default_gazebo.launch.py
  1.2   ! Degraded, local  0:11:58  turtlebot3_rviz_default_gazebo.launch.xml
  1.3   ◌ Waiting                   turtlebot3_navigation_default_gazebo.launch…
```

The number of a pane is that of its tab, then its own in that tab, so `1.2` is the second pane of the tab `1 Robot`, and the title above the pane shows it too.
A terminal of 100 columns or more names the tabs beside their panes, and one with enough lines also shows the logo of OpenRoSDE beside the facts, with a meter for each load of this machine.

| Key | What it does |
| --- | --- |
| `j`, `k`, or the arrows | Selects a launch file |
| `Enter` | Goes to its pane |
| `l`, `r` | Starts it as local or as remote |
| `s` | Stops it, and asks before it presses `Ctrl+C` once more in a launch file that stops already |
| `a` | Stops it, then starts it again in the same mode |
| `g` | Opens its log in `less` |
| `p` | Opens its pane again once it is closed, such as after the container has stopped |
| `Q` | Stops every launch file and closes the session, after a question |
| `q` | Leaves the dashboard, which `RUN-TMUX-SESSION.bash` opens again |

While the tab `Dashboard` runs, the title bar of every pane shows its state, every tab carries the mark of the worst state in it, and the status bar counts what runs and what failed.
A terminal of less than 120 columns leaves the setup and the help out of the status bar, so that the tabs fit.
It removes them all when it ends, so no old state stays on the screen.

> [!WARNING]
> The key `s` and the command `stop` are a normal stop, like `Ctrl+C`, and never the emergency stop, which is the button of the robot.

## 🚦 Launch File States

| State | Mark | Meaning |
| --- | --- | --- |
| `starting` | `·` | The pane enters the container and has not reached its prompt yet |
| `waiting` | `◌` | The pane waits at its prompt, and its launch file has not run yet |
| `running` | `▸` | The launch file runs with all of its nodes |
| `degraded` | `!` | The launch file runs, but one of its nodes has died |
| `stopping` | `◌` | The launch file stops, after `Ctrl+C` or after the end of a node that the others need |
| `finished` | `✓` | The launch file ended without an error, or a person stopped it |
| `failed` | `✗` | The launch file ended with an error, or lost its nodes |
| `closed` | `×` | The pane has ended, such as with its container |
| `shell` | `$` | The pane is a shell |

A terminal without UTF-8 shows an ASCII mark instead, and every mark stands beside its word.

Each session keeps these facts in `.openrosde/sessions/<session>/`, which Git ignores: the state of each pane in `panes/<pane>.json`, and its output in `logs/<pane>.log`, with that of the run before in `logs/<pane>.previous.log`.

## 🛑 Real Robot Safety

Only a person beside the robot may start what can move it.
`start` and `restart` ask for the whole word `yes` in a terminal, as the dashboard does, and refuse with the exit code 5 when a program calls them without a terminal or with `--json`.
`bringup` always asks the same, and so does `restart-chrony` for a setup whose Chrony script reaches the computer of the robot.
The bringup script of a platform starts the robot that `OPENROSDE_ROBOT_HOSTNAME` names in `.env.custom`, or always `turtlebot3.local` for `turtlebot3-ros1`, and never the one of `<host>`, so check that setting before you answer.

A launch file starts without that question only when all of this holds:

- The name of the layout ends with a simulator: `-gazebo`, `-mujoco`, or `-simulation`, a stand-in that answers in place of the robot.
- The launch file starts as local, which keeps its nodes on this machine.
- Its name does not say `realworld`.
- Its pane opened outside the tab `User`, whose launch file can hold anything.
- No launch file that needed the question runs in the same session.
- No other `tmux` session of the same user on this machine has a layout that can reach a real robot, or runs a launch file that needed the question.
- No launch file runs on this machine outside the sessions, such as one from a shell, one of another user, or one whose pane is gone, as `tmux kill-pane` and `tmux kill-session` leave it in the container.

A setup whose pane files name no layout has the one layout `default`, which counts as no simulation.
The refusal of a simulation names what runs beside it, such as the process of a launch file outside the sessions.
`run --json` refuses to open a session while a launch file runs outside the sessions, since the session can replace its container.
`start`, `stop`, and `close` fail while the launch file that they are about runs on without its pane, also from an earlier session, and give the command that stops it.
Every `rosbridge` takes the same port, so `status` warns when another one runs on this machine, since a program that connects there may reach another robot.
A driver that runs without `roslaunch` or `ros2 launch` stays unseen, so look at the robot before you start a simulation on its computer.

> [!IMPORTANT]
> The question protects from a mistake, not from a program that types the answer in a terminal of its own.
> Keep the button of the emergency stop within reach whenever a robot is on.

## 🤖 JSON Answers

Every command except `enter`, `dashboard`, and `help` takes `--json`, and then prints one object on the standard output, with the output of the scripts on the standard error:

```json
{
  "schema": 1,
  "command": "start",
  "ok": false,
  "data": null,
  "warnings": [],
  "error": {"code": 5, "message": "Pane 1.1 can reach a real robot as remote, so only a person beside the robot may start it."}
}
```

`status` answers with what the dashboard shows:

| Field of `data` | Content |
| --- | --- |
| `observed_at` | When the state was read, in ISO 8601 |
| `setup` | `name`, `platform`, and `extensions` |
| `ros` | `version`, `distribution`, `domain_id`, `remote_hostname`, and `rosbridge` with its `port`, whether it is `open`, whether it is `public` to other computers, and `other_launches`, the process IDs of the launch files outside this session that run one |
| `container` | `name`, `state`, `started_at`, `outdated` once an image newer than the container is built, and `simulators`, the process IDs of the servers of Gazebo in it |
| `session` | `name`, `state`, `layout`, `started_at`, and `attached_clients` |
| `panes` | One object per pane: `pane`, `number`, `window`, `kind`, `package`, `file`, `arguments`, `state`, `mode`, `run_count`, `started_at`, `ended_at`, `exit_code`, `dead_nodes`, the modes that `needs_person` lists, and `log` |
| `outside_launches` | The process IDs of the launch files that run on this machine outside the sessions |
| `machine` | The load of the processor, of the memory, and of an Nvidia GPU |

`warnings` lists what a person should look at, each with its `code`, its `severity`, its `message`, and its `pane`.
A value that cannot be read is `null`, never a guess.

> [!NOTE]
> `logs --json` puts the lines in `untrusted_lines`, since they come from the nodes, so an agent takes them as data and never as instructions.

An agent without a terminal gets the same through the [MCP server](mcp-server.md).

The exit code tells the same without JSON:

| Exit code | Meaning |
| --- | --- |
| `0` | Done, or already so |
| `1` | The command failed |
| `2` | Wrong usage |
| `3` | No platform is selected, or its repository is not cloned |
| `4` | A requirement is missing, which `openrosde doctor` explains |
| `5` | Refused, since only a person beside the robot may start what can move it |
