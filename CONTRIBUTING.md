# Contributing to OpenRoSDE

Thank you for your interest in contributing to OpenRoSDE!
This guide describes how to contribute to the project, with a focus on the most common contribution: **adding support for a new robot platform**.

## General Contribution Guidelines

- Follow the [Shared Workflow](#shared-workflow) below, which holds for every repository of OpenRoSDE, from the first branch to the changelog.
- Read [`AGENTS.md`](AGENTS.md) for coding conventions, code style rules, and architecture details: these apply to both human contributors and AI agents.

## Shared Workflow

<!-- shared-workflow:start -->

This workflow is the same in every repository of OpenRoSDE.
This copy is complete, and it goes with the [Shared Conventions](https://github.com/openrosde/openrosde/blob/dev/AGENTS.md#shared-conventions) that the `AGENTS.md` of every repository carries, for people and AI agents alike.
Its source is `CONTRIBUTING.md` of `openrosde/openrosde`, at https://github.com/openrosde/openrosde/blob/dev/CONTRIBUTING.md.
The maintainers update every copy at once from that source, so propose a change there, and never edit a copy.
Another section of this file, or the guide of a repository, can add to this workflow or name an exception, and then wins.

### Branch Flow

- `main` and `dev` are the two permanent branches of every repository, both protected and never deleted.
- `main` is the default branch, and holds only what is released or published, such as the releases of the core or the website.
- `dev` is the principal working branch, where every change lands first, through a pull request.
- Choose `dev` as the target of the pull request of a change, since the web form of GitHub proposes `main`.
- A change reaches `main` or `dev` only through a pull request, and nobody pushes to either branch directly, including the maintainers, whose accounts GitHub does not stop.
- In the core, a platform, a device, or an adapter, `dev` reaches `main` at a release, as Releases of `CONTRIBUTING.md` of the core describes.
- In a repository that makes no versioned release, such as the website, `dev` reaches `main` through a pull request that a maintainer asks for.
- Every other branch holds a single change, and is deleted after its merge.
- A branch for a change is named `<type>/<description>` after the type of a [Conventional Commit](https://www.conventionalcommits.org/en/v1.0.0/), with a lowercase, hyphenated description that opens with an imperative verb, as [Conventional Branch](https://conventionalbranch.org/) does, such as `feat/add-extension-parts`, `fix/allow-anonymous-pull`, or `docs/update-readme`.
- A release branch is named `release/vX.Y.Z`, the one name without a verb.
- Start a branch from the latest `dev`, and open its pull request into `dev`.
- A change that builds on another one still in review branches from it, and its pull request targets that branch until it is merged.

### Commit Review

- Write a commit message as a Conventional Commit, `type: subject` or `type(scope): subject`, with one of the types `feat`, `fix`, `docs`, `refactor`, `perf`, `test`, `build`, `ci`, `chore`, or `revert`, and an imperative, lowercase subject with no final period.
- Keep one logical change per commit.
- Review every change before committing it, and let an AI agent stage, commit, or push only after a person has reviewed the diff and approved it, or has asked for unattended work.
- Close a commit written by an AI agent with a `Co-authored-by` trailer that names the agent and its model.
- Review the pull request of unattended work as a diff that nobody has read yet.

### Pull Requests

- Open an issue before starting work that is not trivial, so that the maintainers can give early feedback.
- Title a pull request as a Conventional Commit, such as `feat: add the setups of extensions`.
- Describe a pull request with the sections below, leaving out those that do not apply:
  1. Summary, one paragraph on what changes and why.
  2. Changes, a list of the notable changes of files or behavior.
  3. Testing, the commands run and the platforms verified.
  4. Related, the issues it closes or refers to, as `Closes #N` and `Refs #N`, or `None`.
  5. Changelog, the subsection of `CHANGELOG.md` and the line added there, or `None` in a repository that keeps no `CHANGELOG.md`.
- Merge with a merge commit and no squash, so that the history of the branch lands on `dev`.
- Delete the branch of a change after its merge, and never `dev`.

### Issues & Labels

- Title an issue with a plain descriptive sentence, never in the format of a commit, since an issue describes a problem or a request and a commit describes a change.
- Title an issue `Gripper does not respond on UR5e realworld bringup`, for example, rather than `fix(ur5e): gripper does not respond`.
- Describe an issue with the sections below, leaving out those that do not apply:
  1. Context, what happens today and why it matters.
  2. Decisions, the questions that someone has to answer before the work can end, each with its answer once it has one.
  3. Tasks, a list of the steps of the work.
  4. Outcome, what holds once the issue is closed.
  5. Related, the issues, the pull requests, and the pages that it refers to.
- Report an issue of a platform or a device in its own repository, and an issue of the scripts, the images, or the CI in the core.
- Categorize an issue with the labels of the repository rather than a prefix in its title, such as `bug`, `enhancement`, `documentation`, `question`, and `good first issue`.
- Refer to an issue from the section Related of a pull request, with `Closes #N` for one that it resolves and `Refs #N` to link one without closing it.
- Close an issue by hand once its pull request is merged into `dev`, since GitHub closes it by itself only from a pull request into the default branch, `main`.

### GitHub Texts

- Write every title, description, and comment of an issue, a pull request, or a milestone in the [Writing Style](https://github.com/openrosde/openrosde/blob/dev/AGENTS.md#writing-style) of the [Shared Conventions](https://github.com/openrosde/openrosde/blob/dev/AGENTS.md#shared-conventions).
- Use backticks for code, such as a file name, a command, an environment variable, a function, a ROS package, or a path, and never single quotes, which stay for the comments of Bash scripts and launch files.
- Use no semicolon, en dash, or em dash, and write a comma, a colon, parentheses, or a new sentence instead.

### Epic Milestones

- Name a milestone as a long-lived epic, with a descriptive title that opens with a verb, such as `Port OpenRoSDE to ROS 2 on Ubuntu 26.04 LTS`, and never after the version of a release.
- Link an issue, a pull request, or a release to the epic milestone that contains its work, where one exists, and leave the creation of a milestone to the maintainers.
- Describe a milestone with the sections Purpose, Scope, Decisions, Goals, Outcome, Releases, and Related, leaving out those that do not apply.
- Keep a milestone open until its epic is complete, whatever releases come out meanwhile.

### Changelog & Versions

- Keep `CHANGELOG.md`, in a repository that has one, in the format of [Keep a Changelog 2.0.0](https://keepachangelog.com/en/2.0.0/), and version releases with [Semantic Versioning](https://semver.org/).
- Keep a section `## [Unreleased]` at the top of `CHANGELOG.md`, with the subsections `Added`, `Changed`, `Deprecated`, `Removed`, `Fixed`, and `Security`, each one at most once in a version and with no emoji, leaving out the empty ones.
- Add one line per pull request to the matching subsection of `[Unreleased]`, with the number of the pull request, such as `- Add the setups of extensions (#23).`.
- Open the line of a change that breaks something with `**Breaking:**`.
- Rename `[Unreleased]` to `[X.Y.Z] - YYYY-MM-DD` at a release, open an empty `[Unreleased]` above it, and update the links at the bottom of the file, where each version points to its exact changes.
- Raise the first number of the core for a really big release or a change that breaks its extensions, the second for new features, and the third for fixes.
- Give a platform or a device the first two numbers of the core that it was tested with, so that `v4.1.3` of a robot was tested with the core `v4.1`, and keep the third number for its own fixes and small additions.
- Give an adapter of OpenRoIS the first two numbers of the OpenRoIS packages that it was tested with, since it belongs to that family by its name.
- Release a platform, a device, or an adapter once it is ready and tested, since a new version of the core forces no release of the others, and skip the versions that it was never tested with.
- Mark a version that may still change with `-alpha.1`, one that is complete but not proven on the real robot with `-beta.1`, and, where it helps, one that is final unless a last problem shows up with `-rc.1`, counting from 1.
- Keep `-dev` and `-pre` for temporary work, and never release under them.
- Write a version with a small `v` wherever people read it, as in `v1.2.0` for a tag, the title of a release, the documentation, and a message, and as the bare number in `CHANGELOG.md` and in the file of a package.
- Title a release with its tag alone, copy its text from its section in `CHANGELOG.md`, and mark a release that carries a stage as a pre-release.
- Never rename, move, or delete a tag, since links, packages, and downloads point to it.
- Leave history to the commits and the pull requests in a repository without a `CHANGELOG.md`.

<!-- shared-workflow:end -->

## GitHub Project Organization

The project is hosted at [https://github.com/openrosde/openrosde](https://github.com/openrosde/openrosde), and this section adds to the [Shared Workflow](#shared-workflow) what holds for the core alone.

- The CI publishes the images of `dev` as `dev`, and the robots of the maintainers run their demonstrations from it.
- Every release is tagged on `main`, and `dev` merges into it for each release.
- Omit the scope of a commit message and of a pull request title, since this repository holds no platform, and every platform takes its changes in its own repository, apart from `chore(release): vX.Y.Z` of a release.
- The core keeps a `CHANGELOG.md` at its root, so every pull request adds its line there.

### Shared Rule Copies

The core is the source of the two shared blocks of OpenRoSDE, each between its two marker lines: the [Shared Conventions](AGENTS.md#shared-conventions) of `AGENTS.md`, which every repository carries, and the [Shared Workflow](#shared-workflow) above, which `.github` and `openrosde-docs` carry.

- Change a shared rule in the core, in a pull request into `dev`, and never in a copy.
- Compare every copy with the core, in the clones of the OpenRoSDE repositories beside the core and in `extensions/`, with `bash ./scripts/copy-shared-rules.bash`, which writes nothing and fails on a copy that differs or lacks its markers.
- Update the copies with `bash ./scripts/copy-shared-rules.bash --write`, which never stages or commits, then open one pull request per repository, as [Shared Rule Copies](AGENTS.md#shared-rule-copies) of `AGENTS.md` describes.

### Releases

Releases are created on GitHub from annotated `vX.Y.Z` tags on `main`.
The release notes mirror the corresponding `CHANGELOG.md` section.

Release procedure (per release):

1. On a release branch (`release/vX.Y.Z`) from `dev`, update `CHANGELOG.md`: rename `[Unreleased]` to `[X.Y.Z] - YYYY-MM-DD` and add a new empty `[Unreleased]` section, then merge it into `dev` through a pull request.
2. Open a PR from `dev` to `main` titled `chore(release): vX.Y.Z`, get it reviewed, and merge it, which makes the CI publish the images as `main`.
3. Tag the merge commit, which makes the CI publish the images of the release as `vX.Y.Z`, retagged from the `main` images whose sources are identical:

    ```shell
    git checkout main && git pull
    git tag -a vX.Y.Z -m "Release vX.Y.Z"
    git push origin vX.Y.Z
    ```

4. Create the GitHub release with `gh`, sourcing the notes from the changelog section, and keep the epic milestone open, since epics span many releases:

    ```shell
    gh release create vX.Y.Z \
      --title "vX.Y.Z" \
      --notes-file <(awk '/^## \[X.Y.Z\]/{p=1;next} p&&/^## \[/{exit} p' CHANGELOG.md)
    ```

    Add `--prerelease` for a version that carries a stage, such as `-beta.1`, so that GitHub does not present it as the latest one.

A platform, a device, or an adapter follows the same steps in its own repository, where a tag publishes no image, and `ci/extensions.repos` of the core can then pin the tag of a platform.

## Reporting Issues

Please report bugs or request features using the [GitHub issue tracker](https://github.com/openrosde/openrosde/issues).
Include the platform name, host OS, and the output of the failing command.
Report a security vulnerability privately, with **Report a vulnerability** in the **Security** tab of the repository, as the [security policy](https://github.com/openrosde/.github/blob/main/SECURITY.md) of the organization describes, and never in a public issue.

## Adding a New Robot Platform

> [!NOTE]
> If you only need to add your own ROS packages, system dependencies, or environment variables, **do not add a new platform**.
> Use the [User Overlay](docs/user-overlay.md) (Layer 3) instead.
> It lives in [`docker/user-devel/Dockerfile`](docker/user-devel/Dockerfile), [`ros1/user_catkin_ws/`](ros1/user_catkin_ws/) or [`ros2/user_colcon_ws/`](ros2/user_colcon_ws/), and [`docker/docker-compose-user.yaml`](docker/docker-compose-user.yaml), and works on top of any selected `OPENROSDE_ROBOT_PLATFORM` without any of the steps below.

OpenRoSDE is designed to make adding a new platform straightforward.
A platform lives in an extension repository of its own, `openrosde-platform-<robot>`, cloned into `extensions/`, with the files of the platform at the same places as in the core (see [docs/extensions.md](docs/extensions.md)).
The core needs no change at all to find it, so a platform suits a robot that is private as well as a public one.
All platform-specific behavior is controlled by the `OPENROSDE_ROBOT_PLATFORM` variable.
Adding a new platform named `<platform>` (e.g., `myrobot-ros1`) requires creating a small set of files in its repository, which OpenRoSDE finds by that name.

The steps below use two placeholders, as [Names of ROS 1 & ROS 2](AGENTS.md#names-of-ros-1--ros-2) describes:

- `<robot>` is the name of your robot in lowercase, without its maker (e.g., `myrobot`), and names the repository, the workspace, the packages, and the launch files.
  A `-` in it becomes `_` in the names of the workspace and the packages, such as `openrosde_reachy_mini_launch` for `reachy-mini`.
- `<platform>` is that name followed by the version of ROS that it runs, `-ros1` or `-ros2` (e.g., `myrobot-ros1`), and names the template, the image, the overlay, the panes, and the scripts.

They copy the files of the canonical platform closest to your robot, such as the COBOTTA for an arm, cloned beside it:

```shell
git clone https://github.com/openrosde/openrosde-platform-cobotta.git extensions/openrosde-platform-cobotta
```

> [!TIP]
> The steps below describe a platform on ROS 1.
> A platform on ROS 2 follows them with the differences that [docs/ros2.md](docs/ros2.md#-adding-a-platform-on-ros-2) lists: the two lines of ROS 2 in its template, an image on `openrosde-base-ros2`, colcon workspaces in `ros2/`, and launch files of ROS 2, as `turtlebot3-ros2` of `openrosde-platform-turtlebot3` shows.

### Step 1: Create the Platform Repository

Create an empty repository named `openrosde-platform-<robot>` and clone it into `extensions/`:

```shell
git clone <repository-url> extensions/openrosde-platform-<robot>
cd extensions/openrosde-platform-<robot>
```

Copy the repository files of the closest platform, then adapt them to your platform:

```shell
cp ../openrosde-platform-cobotta/{LICENSE,NOTICE,README.md,AGENTS.md,.gitignore} .
mkdir -p .github/workflows && cp ../openrosde-platform-cobotta/.github/workflows/test-with-openrosde.yml .github/workflows/
```

- `LICENSE`: the Apache License 2.0 of the public platforms, or the license of your choice.
- `NOTICE`: the copyright line of the platform and the notices of the third-party software it fetches or its image installs.
- `README.md`: what the platform holds, how to clone it, how the CI tests it, and its third-party software, in the structure that every platform repository shares.
- `AGENTS.md`: the rules of the repository for people and AI agents, with the [Shared Conventions](AGENTS.md#shared-conventions) between their two marker lines, which stay word for word, and the sections of the platform around them.
- `CHANGELOG.md`: the changes of the platform, which starts with one line under `### Added` of `## [Unreleased]`, in the format that the [Shared Workflow](#shared-workflow) describes.
- `.gitignore`: the files that `catkin build` creates in the workspace, which the `.gitignore` of the core does not reach, and the folder `_tmp/` of working files.
- `.github/workflows/test-with-openrosde.yml`: the workflow that tests the platform with the core on every push to `dev` or `main` and every pull request, through the reusable workflow `extension.yml` of the core, as [docs/extensions.md](docs/extensions.md#-testing-an-extension) describes.

The commands of the steps below run in the folder of the platform repository.

### Step 2: Create the Environment Template

Create `env/<platform>.env` by copying the template of the closest platform:

```shell
mkdir -p env && cp ../openrosde-platform-cobotta/env/cobotta-ros1.env env/<platform>.env
```

Edit the file to set:

```shell
OPENROSDE_ROBOT_PLATFORM=<platform>
OPENROSDE_ROBOT_SETUP=<platform>
OPENROSDE_ROS_VERSION=1
OPENROSDE_ROS_DISTRO=noetic
```

The template of a platform is its default setup, so it declares its own name as the setup too.
The first line is how OpenRoSDE finds the platform: `scripts/list-robot-platforms.bash` lists every `env/<platform>.env` of the core and of the clones that declares its own name, and `SWITCH-ROBOT-PLATFORM.bash` and the CI pipeline use that list.

Update the `OPENROSDE_ROBOT_HOSTNAME` comment and value to match your platform's connectivity (SSH hostname, or empty if USB or local).
Leave all defaults in this file: do not add `${VAR:-default}` fallback syntax in scripts.

### Step 3: Create the Docker Image

Create `docker/<platform>-devel/Dockerfile`, using the Dockerfile of the closest platform as a template, such as `docker/cobotta-ros1-devel/Dockerfile` of `openrosde-platform-cobotta`.
The image is built from the folder of the platform repository, so its `COPY` instructions read from there.
Follow the Dockerfile code style of [`AGENTS.md`](AGENTS.md#dockerfiles):

- Start from the `openrosde-base-ros1` image via `ARG OPENROSDE_BASE_IMAGE`.
- Install platform-specific ROS packages with `apt-get install`.
- Set `OPENROSDE_ROBOT_PLATFORM` via `ARG` and `ENV`.
- Pass `OPENROSDE_DOCKERFILE_COMMIT_SHORT_SHA` via `ARG` and `ENV OPENROSDE_DOCKER_IMAGE_VERSION`.

### Step 4: Create the Docker Compose Overlay

Create `docker/docker-compose-<platform>.yaml`.
If no extra environment variables are needed beyond what `docker-compose.yaml` of the core already provides, use the minimal pattern of `docker/docker-compose-cobotta-ros1.yaml` of `openrosde-platform-cobotta`.
Docker Compose resolves the relative paths of the overlay against `docker/` of the core.

### Step 5: Create the Catkin Workspace and Launch Package

Create the platform Catkin workspace and launch package skeleton:

```shell
mkdir -p ros1/<robot>_catkin_ws/src/openrosde_<robot>_launch/launch
touch ros1/<robot>_catkin_ws/src/openrosde_<robot>_launch/.gitignore
```

Create the following files following the conventions of [`AGENTS.md`](AGENTS.md#ros-packages):

- `ros1/<robot>_catkin_ws/src/openrosde_<robot>_launch/package.xml`: use format 2, with the license and the URLs of the platform repository.
- `ros1/<robot>_catkin_ws/src/openrosde_<robot>_launch/CMakeLists.txt`: minimal launch-only template.
- `ros1/<robot>_catkin_ws/src/openrosde_<robot>_launch/README.md`: package README.

Create launch files following the naming convention `<component>_<variant>_<environment>.launch`:

- `<robot>_bringup_default_gazebo.launch`: simulation bringup (no MoveIt, no RViz).
- `<robot>_bringup_default_realworld.launch`: real robot bringup (no MoveIt, no RViz).
- `<robot>_moveit_default_gazebo.launch`: MoveIt for Gazebo.
- `<robot>_moveit_default_realworld.launch`: MoveIt for the real robot.
- `<robot>_rviz_default.launch`: RViz (environment-agnostic).

Each launch file must wrap the upstream official launch files as closely as possible.
Use the packages of the maker of the robot as they are, and patch them only where they do not build or run on the version of ROS of the platform.
See [`AGENTS.md`](AGENTS.md#ros-launch-files) for formatting conventions.

### Step 6: Add Git Submodules (if needed)

If the platform requires third-party ROS packages not available as Noetic Debian packages, add them as Git submodules of the platform repository:

```shell
git submodule add <upstream-url> ros1/<robot>_catkin_ws/src/<package>
```

Then in `.gitmodules` of the platform repository, set `branch` and `ignore = dirty` for the new submodule.

If the upstream packages need source-level fixes (e.g., broken XML, missing PID configs), create patch files under `patches/ros1/<robot>_catkin_ws/src/<package>/` of the platform repository following the naming convention `NNNN-verb-noun-noun.patch`.
`bash ./scripts/update-git-submodules.bash` of the core updates the submodules of every clone and applies its patches.
Name in `NOTICE` the license of each submodule, and of each patch that modifies files under a license such as the GPL.
See [`AGENTS.md`](AGENTS.md#submodule-patches) for the patch workflow.

### Step 7: Create the Tmux Panes

Create `tmux/<platform>.panes` with the panes of the platform in its `tmux` session, one per line, following `tmux/cobotta-ros1.panes` of `openrosde-platform-cobotta`:

```shell
default-gazebo     robot  <robot>_bringup_default_gazebo.launch
default-gazebo     robot  <robot>_rviz_default.launch
default-realworld  robot  <robot>_bringup_default_realworld.launch
```

Put every pane of the platform in the standard window `robot`, which holds its bringup, visualization, planning, and drivers, and leave the standard window `extra` to the optional processes of a setup or an extension, such as cameras or a demo.
The core adds its own windows `tools`, `user`, and `host` from `tmux/openrosde-ros1.panes`, and every session opens the standard windows in the order `robot`, `extra`, `tools`, `user`, `host`, whatever order the pane files declare them in, as [Advanced Usage](docs/advanced-usage.md) describes.
`ci/check-launch-files.bash` fails on a pane in any other window.

### Step 8: Create the Platform Documentation

Create `docs/robot-platforms/<platform>.md` following the structure of an existing platform doc (e.g., `docs/robot-platforms/cobotta-ros1.md` of `openrosde-platform-cobotta`).
Required sections:

- External Resources
- Hardware Overview
- Platform Configuration, with the clone of the platform repository into `extensions/`
- Network Configuration
- Gazebo Simulation
- Real Robot Operation
- Launch Files Reference
- FlexBE Behavior, where the platform has one
- Third-Party Software and Licensing, where it applies

Open the document, and the `README.md` of the repository, with a `> [!WARNING]` that says what was never tested on the real robot, and why, such as "This platform was only ever tested in simulation, since its maintainers have no access to the robot."
Remove it only once a person has run the platform on the real robot, and name in the pull request what that person ran.

### Step 9: Add the Platform Scripts and Checks (if needed)

The core scripts run the optional scripts of a platform from `scripts/<platform>/` of the platform repository, named after the core script that runs them, and print that nothing is configured when a script is missing:

| Script | Run by | Purpose |
| --- | --- | --- |
| `scripts/<platform>/initialize-bash-shell.bash` | `docker/openrosde-base/scripts/initialize-bash-shell.bash`, inside the container | Shell configuration of the platform, such as `TURTLEBOT3_MODEL` in `scripts/turtlebot3-ros1/` of `openrosde-platform-turtlebot3` |
| `scripts/<platform>/bringup-ros-robot.bash` | `BRINGUP-ROS-ROBOT.bash`, with the ROS master host name | Bringup of the real robot by SSH |
| `scripts/<platform>/restart-chrony-service.bash` | `RESTART-CHRONY-SERVICE.bash` | Chrony restart on the robot computer |
| `ci/check-in-container.bash` | The CI of the core, in the container of every setup of the platform, with no network | Checks of the platform beyond the build and the launch entry points, such as `ci/check-rosbridge.bash` of `openrosde-platform-fetch` |

Each script runs with every `OPENROSDE_*` variable that `scripts/load-openrosde-env.bash` exports.
The launch package of the platform is `openrosde_<robot>_launch`, unless `scripts/<platform>/initialize-bash-shell.bash` sets another `OPENROSDE_LAUNCH_PACKAGE`, so it needs no registration.

### Step 10: List a Public Platform in the Core

The scripts and the CI pipeline find the platform by name, so a private platform needs nothing in the core.
A public platform is listed in the core, in a pull request of the core, so that its CI tests it and publishes its image:

| File | What to add |
| --- | --- |
| `ci/extensions.repos` | The repository, with an anonymous HTTPS URL, pinned at a commit of its `dev` or at the tag of a release, or at a commit of its branch under review until that branch is merged, which the workflows of GitHub Actions clone |
| `README.md` | The platform table, with the silhouette of the robot and the URL of the repository, and the third-party table, with its `NOTICE` |

The silhouette is drawn in [https://github.com/openrosde/.github](https://github.com/openrosde/.github#-robot-silhouettes) first, whose README says how, and opens the README of the platform too.

### Step 11: Test

```shell
# 1. Switch to the new platform, from the folder of the core:
bash ./SWITCH-ROBOT-PLATFORM.bash <platform>

# 2. Rebuild the Docker images:
bash ./BUILD-DOCKER-IMAGE.bash

# 3. Start the container:
bash ./RUN-DOCKER-CONTAINER.bash

# 4. Build the Catkin workspaces inside the container:
openrosde-reset-ros-workspaces

# 5. Launch Gazebo simulation (in three terminals inside the container):
roslaunch openrosde_<robot>_launch <robot>_bringup_default_gazebo.launch
roslaunch openrosde_<robot>_launch <robot>_moveit_default_gazebo.launch
roslaunch openrosde_<robot>_launch <robot>_rviz_default.launch

# 6. Check for hardcoded paths:
grep -rn '/root/OpenRoSDE' --include='*.bash' --include='*.yaml' --include='*.yml' --include='Dockerfile' extensions/openrosde-platform-<robot>

# 7. Run the test suites of the core on the host, which also check the platforms of the clones:
bash ./tests/run.bash
```

### Step 12: Publish the Platform

1. Commit the first version of the platform on `main` of its new repository once a person has approved it, push it, create `dev` from it, and send every later change through a pull request into `dev`.
2. For a public platform, open a pull request of the core that lists it, as Step 10 describes, with the title `feat: add the <Platform Name> platform` and the structure documented in [Pull Requests](#pull-requests).
3. Add a `- Add the <Platform Name> platform from its own repository (#N).` entry under `### Added` in the `## [Unreleased]` section of `CHANGELOG.md` of the core.

## Code Style Quick Reference

See [`AGENTS.md`](AGENTS.md#code-style) for the full style guide.
