#!/usr/bin/env python3

# This script lists the nodes that the ROS 1 master knows, one line '<process-id> <node>' for each node of this Docker container, or '- <node>' for a node of another container or another computer.
# It is run by 'kill-ros-nodes.bash', leaves out a node of this computer that no longer answers, and prints nothing when no master answers.
#
# Usage: python3 list-container-nodes.py

import os
import socket
from urllib.parse import urlparse
from xmlrpc.client import ServerProxy

import rosgraph
import rosgraph.network

CALLER_ID = "/openrosde_list_container_nodes"


def find_container_process_id(node_uri):
    """Return the process ID of a node of this container, '-' for a node of another one or of another computer, or None for a node that is gone."""
    # The container shares the network of its host, so a node on another address runs on another computer, whose process IDs mean nothing here.
    if not rosgraph.network.is_local_address(urlparse(node_uri).hostname):
        return "-"
    try:
        process_id = int(ServerProxy(node_uri).getPid(CALLER_ID)[2])
    except Exception:  # The node was stopped without a word to the master, which still lists it.
        return None
    try:
        is_container_process = os.readlink(f"/proc/{process_id}/ns/mnt") == os.readlink("/proc/self/ns/mnt")
    except OSError:  # The process belongs to a container whose processes this one cannot read.
        is_container_process = False
    return str(process_id) if is_container_process else "-"


def main():
    # Give up after a few seconds on a master or a node that does not answer, such as one whose computer was turned off.
    socket.setdefaulttimeout(3)
    master = rosgraph.Master(CALLER_ID)
    try:
        system_state = master.getSystemState()
    except Exception:  # No master answers, so no node is known.
        return
    node_names = {node for topics in system_state for _, nodes in topics for node in nodes}
    for node_name in sorted(node_names):
        try:
            process_id = find_container_process_id(master.lookupNode(node_name))
        except rosgraph.MasterException:  # The node left between the two calls.
            continue
        if process_id is not None:
            print(process_id, node_name)


if __name__ == "__main__":
    main()
