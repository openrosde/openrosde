#! python3

################################################################################

import argparse
import subprocess
import sys
import ipaddress

parser = argparse.ArgumentParser(description="""Search an IP address of the current host for communicating with the given address.""")
parser.add_argument('address', nargs=1, help='an IP address')
args = parser.parse_args()
target = ipaddress.ip_address(args.address[0])

lines = subprocess.run(["ip", "route", "list", "scope", "link"], stdout = subprocess.PIPE, stderr = subprocess.PIPE)
lines = lines.stdout.decode("utf8").split('\n')

# Extract the network and the address that follows 'src' from each route that has one, with a metric or without, and leave out a default route, which names no network.
pairs = [(x[0],x[x.index('src') + 1]) for x in [v.split() for v in lines] if 'src' in x and x[0] != 'default']
found = False
for net, address in pairs:
    if target in ipaddress.ip_network(str(net)):
        print(address)
        found = True
        break

if not found:
    sys.exit(1)
