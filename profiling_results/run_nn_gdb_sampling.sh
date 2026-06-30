#!/usr/bin/env bash
set -euo pipefail

ROOT=/accel-sim/accel-sim-framework
RUN_DIR="$ROOT/sim_run_12.8/nn-rodinia-2.0-ft/__data_filelist_4_3_30_90___data_filelist_4_3_30_90_result_txt/QV100-SASS"
BUILD_DIR="$ROOT/sim_run_12.8/gpgpu-sim-builds/accelsim-commit-3016c65_modified_105.0_26-05-16-02-41-49gpgpu-sim_git-commit-6c3cf4f_modified_561.0"
BIN="$BUILD_DIR/accel-sim.out"
OUT_DIR="$ROOT/profiling_results"
SAMPLE_INTERVAL="${SAMPLE_INTERVAL:-0.05}"

BASELINE_STDOUT="$OUT_DIR/nn_baseline_stdout.txt"
BASELINE_STDERR="$OUT_DIR/nn_baseline_stderr.txt"
BASELINE_TIME="$OUT_DIR/nn_baseline_time.txt"
PROFILE_STDOUT="$OUT_DIR/nn_profile_stdout.txt"
PROFILE_STDERR="$OUT_DIR/nn_profile_stderr.txt"
PROFILE_TIME="$OUT_DIR/nn_profile_time.txt"
RAW_STACKS="$OUT_DIR/nn_gdb_raw_stacks.txt"
SAMPLE_LOG="$OUT_DIR/nn_gdb_sampling_log.txt"
SUMMARY="$OUT_DIR/nn_gdb_sampling_summary.txt"
META="$OUT_DIR/nn_profile_metadata.txt"

cd "$RUN_DIR"
export GPGPUSIM_ROOT="$ROOT/gpu-simulator/gpgpu-sim"
export OPENCL_REMOTE_GPU_HOST="${OPENCL_REMOTE_GPU_HOST:-REPLACE_REMOTE_HOST}"
set +u
source "$GPGPUSIM_ROOT/setup_environment"
set -u
export LD_LIBRARY_PATH="$BUILD_DIR:${LD_LIBRARY_PATH:-}"
export OPENCL_CURRENT_TEST_PATH="$RUN_DIR"
export CUDA_LAUNCH_BLOCKING=1
export -n PTX_SIM_USE_PTX_FILE 2>/dev/null || true

{
  echo "benchmark=nn-rodinia-2.0-ft"
  echo "config=QV100-SASS"
  echo "run_dir=$RUN_DIR"
  echo "binary=$BIN"
  echo "sample_interval_sec=$SAMPLE_INTERVAL"
  echo "timestamp_utc=$(date -u '+%Y-%m-%dT%H:%M:%SZ')"
  echo "ldd=$(ldd --version | head -1)"
  echo "gdb=$(gdb --version | head -1)"
} > "$META"

start_ns=$(date +%s%N)
"$BIN" -config ./gpgpusim.config -trace ./traces/kernelslist.g > "$BASELINE_STDOUT" 2> "$BASELINE_STDERR"
status=$?
end_ns=$(date +%s%N)
python3 - "$start_ns" "$end_ns" "$status" > "$BASELINE_TIME" <<'PY'
import sys
start, end, status = map(int, sys.argv[1:])
print(f"exit_status={status}")
print(f"elapsed_sec={(end - start) / 1_000_000_000:.6f}")
PY

python3 "$OUT_DIR/gdb_async_sample.py" \
  "$BIN" \
  "$RUN_DIR" \
  "$OUT_DIR" \
  "$PROFILE_STDOUT" \
  "$PROFILE_STDERR" \
  "$RAW_STACKS" \
  "$SUMMARY"

cp "$OUT_DIR/nn_gdb_async_time.txt" "$PROFILE_TIME"
