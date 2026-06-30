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
    return table.get(key, f"({key})")


def main():
    if len(sys.argv) != 4:
        raise SystemExit("usage: parse_callgrind_calls.py CALLGRIND_OUT TOP_TXT TOP_CSV")

    in_path, top_txt, top_csv = sys.argv[1:]
    funcs = {}
    files = {}
    total = 0
    current_callee = None
    current_callee_file = "???"
    edge_cost = collections.Counter()
    file_cost = collections.Counter()

    with open(in_path, "r", errors="replace") as f:
        for raw in f:
            line = raw.strip()
            if line.startswith("summary:"):
                total = int(line.split(":", 1)[1].strip())
            elif line.startswith("cfi="):
                current_callee_file = resolve(line.split("=", 1)[1], files)
            elif line.startswith("cfn="):
                current_callee = resolve(line.split("=", 1)[1], funcs)
            elif line.startswith("calls="):
                continue
            elif current_callee and re.match(r"^(?:\*|\+|-|\d)", line):
                parts = line.split()
                if len(parts) >= 2 and parts[-1].isdigit():
                    cost = int(parts[-1])
                    edge_cost[(current_callee_file, current_callee)] += cost
                    file_cost[current_callee_file] += cost
                    current_callee = None

    with open(top_txt, "w", errors="replace") as out:
        out.write(f"program_total_ir={total}\n\n")
        out.write("Top callees by summed call-edge Ir:\n")
        for (file_name, func_name), cost in edge_cost.most_common(60):
            pct = (100.0 * cost / total) if total else 0.0
            out.write(f"{cost:15d}  {pct:6.2f}%  {func_name}  [{file_name}]\n")
        out.write("\nTop callee files by summed call-edge Ir:\n")
        for file_name, cost in file_cost.most_common(60):
            pct = (100.0 * cost / total) if total else 0.0
            out.write(f"{cost:15d}  {pct:6.2f}%  {file_name}\n")

    with open(top_csv, "w", errors="replace") as out:
        out.write("rank,edge_ir,percent,function,file\n")
        for rank, ((file_name, func_name), cost) in enumerate(edge_cost.most_common(300), 1):
            pct = (100.0 * cost / total) if total else 0.0
            safe_func = '"' + func_name.replace('"', '""') + '"'
            safe_file = '"' + file_name.replace('"', '""') + '"'
            out.write(f"{rank},{cost},{pct:.6f},{safe_func},{safe_file}\n")


if __name__ == "__main__":
    main()
