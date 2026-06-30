#!/usr/bin/env python3
import collections
import os
import re
import select
import subprocess
import sys
import time


def drain_until_prompt(proc, timeout=10.0):
    deadline = time.time() + timeout
    chunks = []
    while time.time() < deadline:
        ready, _, _ = select.select([proc.stdout], [], [], 0.1)
        if not ready:
            if proc.poll() is not None:
                break
            continue
        data = os.read(proc.stdout.fileno(), 65536).decode("utf-8", "replace")
        if not data:
            break
        chunks.append(data)
        if "(gdb)" in data:
            break
    return "".join(chunks)


def send(proc, command, timeout=10.0):
    proc.stdin.write(command + "\n")
    proc.stdin.flush()
    return drain_until_prompt(proc, timeout)


def summarize(raw_path, summary_path):
    frame_re = re.compile(
        r"^#\d+\s+(?:0x[0-9a-fA-F]+\s+in\s+)?(.+?)(?:\s+at\s+(.+?)(?::\d+)?|\s+from\s+.+)?$"
    )
    counts = collections.Counter()
    files = collections.Counter()
    samples = 0
    with open(raw_path, "r", errors="replace") as f:
        for line in f:
            if line.startswith("===== SAMPLE"):
                samples += 1
                continue
            m = frame_re.match(line.strip())
            if not m:
                continue
            func = m.group(1).strip()
            src = (m.group(2) or "").strip()
            if func:
                counts[func] += 1
            if src and not src.startswith("/lib/") and not src.startswith("/usr/"):
                files[src] += 1

    with open(summary_path, "w") as out:
        out.write(f"samples_with_headers={samples}\n")
        out.write("\nTop functions by stack-frame sample count:\n")
        for name, count in counts.most_common(50):
            out.write(f"{count:5d}  {name}\n")
        out.write("\nTop source files by stack-frame sample count:\n")
        for name, count in files.most_common(50):
            out.write(f"{count:5d}  {name}\n")


def main():
    if len(sys.argv) != 8:
        raise SystemExit(
            "usage: gdb_async_sample.py BIN RUN_DIR OUT_DIR PROFILE_STDOUT PROFILE_STDERR RAW_STACKS SUMMARY"
        )
    binary, run_dir, out_dir, profile_stdout, profile_stderr, raw_stacks, summary = sys.argv[1:]
    interval = float(os.environ.get("SAMPLE_INTERVAL", "0.2"))
    max_samples = int(os.environ.get("MAX_SAMPLES", "120"))
    log_path = os.path.join(out_dir, "nn_gdb_async_log.txt")
    time_path = os.path.join(out_dir, "nn_gdb_async_time.txt")

    proc = subprocess.Popen(
        ["gdb", "-q", "--nx", "--args", binary, "-config", "./gpgpusim.config", "-trace", "./traces/kernelslist.g"],
        cwd=run_dir,
        stdin=subprocess.PIPE,
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=True,
        bufsize=1,
    )
    start = time.time()
    with open(log_path, "w", errors="replace") as log, open(raw_stacks, "w", errors="replace") as raw:
        log.write(drain_until_prompt(proc, 20.0))
        for command in [
            "set pagination off",
            "set confirm off",
            "set target-async on",
            "set print thread-events off",
            f"run > {profile_stdout} 2> {profile_stderr} &",
        ]:
            log.write(send(proc, command, 20.0))

        samples = 0
        while proc.poll() is None and samples < max_samples:
            time.sleep(interval)
            samples += 1
            raw.write(f"===== SAMPLE {samples} {time.strftime('%Y-%m-%dT%H:%M:%SZ', time.gmtime())} =====\n")
            raw.write(send(proc, "interrupt", 10.0))
            bt = send(proc, "thread apply all bt", 20.0)
            raw.write(bt)
            log.write(send(proc, "continue&", 10.0))

        if proc.poll() is None:
            log.write(send(proc, "interrupt", 10.0))
            log.write(send(proc, "continue", 300.0))
        proc.wait(timeout=30)

    elapsed = time.time() - start
    with open(time_path, "w") as f:
        f.write(f"elapsed_sec={elapsed:.6f}\n")
        f.write(f"samples_attempted={samples}\n")
        f.write(f"gdb_exit_status={proc.returncode}\n")
    summarize(raw_stacks, summary)


if __name__ == "__main__":
    main()
