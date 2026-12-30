# openrosde_user_behaviors

The `openrosde_user_behaviors` directory contains the user-overlay FlexBE behavior packages on ROS 2.
Behaviors here are platform-agnostic: they run on top of any `OPENROSDE_ROBOT_PLATFORM`.

## Usage

Start the FlexBE behavior engine and WebUI:

```shell
ros2 launch openrosde_launch flexbe_webui_default.launch.xml
```

Then load and execute the `User Example Behavior`.

## Behaviors

| Behavior | Description |
| --- | --- |
| `User Example Behavior` | Logs a message and waits, demonstrating the user-overlay FlexBE setup. |

## External Resources

- FlexBE Behavior Engine: [https://github.com/FlexBE/flexbe_behavior_engine](https://github.com/FlexBE/flexbe_behavior_engine)
- FlexBE WebUI: [https://github.com/FlexBE/flexbe_webui](https://github.com/FlexBE/flexbe_webui)
