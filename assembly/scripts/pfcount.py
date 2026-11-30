#!/usr/bin/env python3
"""pfcount.py N exe args...  -> mean minor page faults per run (fallback when perf is missing).
posix_spawn (no fork) so the interpreter's own copy-on-write faults are not counted."""
import os, sys, resource
n = int(sys.argv[1]); exe = sys.argv[2]; args = sys.argv[3:]
acts = [(os.POSIX_SPAWN_OPEN, 1, '/dev/null', os.O_WRONLY, 0),
        (os.POSIX_SPAWN_OPEN, 2, '/dev/null', os.O_WRONLY, 0)]
tot = 0
for _ in range(n):
    b = resource.getrusage(resource.RUSAGE_CHILDREN).ru_minflt
    os.waitpid(os.posix_spawn(exe, [exe] + args, os.environ, file_actions=acts), 0)
    tot += resource.getrusage(resource.RUSAGE_CHILDREN).ru_minflt - b
print("%.2f" % (tot / n))
