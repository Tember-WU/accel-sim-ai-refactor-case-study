#!/usr/bin/env python3
import collections
import re
import sys


def resolve(token, table):
    m = re.match(r"\((\d+)\)\s*(.*)", token)
    if not m:
        return token.strip()
    key, value = m.groups()
    if value:
        table[key] = value.strip()
    return table.get(key, value.strip())


def main():
    if len(sys.argv) != 4:
        raise SystemExit("usage: parse_callgrind_self.py CALLGRIND_OUT TOP_TXT TOP_CSV")

    in_path, top_txt, top_csv = sys.argv[1:]
    files = {}
    funcs = {}
    current_file = "???"
    current_func = "???"
    total = 0
    skip_next_call_cost = False
    func_cost = collections.Counter()
    file_cost = collections.Counter()

    with open(in_path, "r", errors="replace") as f:
        for raw in f:
            line = raw.strip()
            if line.startswith("summary:"):
                total = int(line.split(":", 1)[1].strip())
            elif line.startswith("fl="):
                current_file = resolve(line.split("=", 1)[1], files)
            elif line.startswith("fn="):
                current_func = resolve(line.split("=", 1)[1], funcs)
            elif line.startswith("calls="):
                skip_next_call_cost = True
            elif re.match(r"^(?:\*|\+|-|\d)", line):
                parts = line.split()
                if len(parts) < 2 or not parts[-1].isdigit():
                    continue
                cost = int(parts[-1])
                if skip_next_call_cost:
                    skip_next_call_cost = False
                    continue
                func_cost[(current_file, current_func)] += cost
                file_cost[current_file] += cost

    with open(top_txt, "w", errors="replace") as out:
        out.write(f"program_total_ir={total}\n\n")
        out.write("Top functions by self Ir:\n")
        for (file_name, func_name), cost in func_cost.most_common(50):
            pct = (100.0 * cost / total) if total else 0.0
            out.write(f"{cost:15d}  {pct:6.2f}%  {func_name}  [{file_name}]\n")
        out.write("\nTop files by self Ir:\n")
        for file_name, cost in file_cost.most_common(50):
            pct = (100.0 * cost / total) if total else 0.0
            out.write(f"{cost:15d}  {pct:6.2f}%  {file_name}\n")

    with open(top_csv, "w", errors="replace") as out:
        out.write("rank,self_ir,percent,function,file\n")
        for rank, ((file_name, func_name), cost) in enumerate(func_cost.most_common(200), 1):
            pct = (100.0 * cost / total) if total else 0.0
            safe_func = '"' + func_name.replace('"', '""') + '"'
            safe_file = '"' + file_name.replace('"', '""') + '"'
            out.write(f"{rank},{cost},{pct:.6f},{safe_func},{safe_file}\n")


if __name__ == "__main__":
    main()
