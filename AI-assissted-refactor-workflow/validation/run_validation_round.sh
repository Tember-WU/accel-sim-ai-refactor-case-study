#!/usr/bin/env bash
set -euo pipefail

if [ $# -ne 1 ]; then
  echo "Usage: $0 <output-dir>"
  echo
  echo "Example:"
  echo "  $0 AI-assissted-refactor-workflow/round1_results"
  exit 1
fi

OUTDIR="$1"

REPO_ROOT="/accel-sim/accel-sim-framework"
BASELINE_DIR="AI-assissted-refactor-workflow/baseline/results"

ACCEL_SIM="$REPO_ROOT/gpu-simulator/bin/release/accel-sim.out"
VALIDATION_GPGPUSIM_CONFIG="$REPO_ROOT/gpu-simulator/gpgpu-sim/configs/tested-cfgs/SM86_RTX3070/gpgpusim.config"
VALIDATION_TRACE_CONFIG="$REPO_ROOT/gpu-simulator/configs/tested-cfgs/SM86_RTX3070/trace.config"

cd "$REPO_ROOT"

SETUP_ENV="$REPO_ROOT/gpu-simulator/setup_environment.sh"
if [ ! -f "$SETUP_ENV" ]; then
  echo "ERROR: Accel-Sim setup environment does not exist: $SETUP_ENV"
  exit 7
fi

echo "Sourcing Accel-Sim environment: $SETUP_ENV"
set +u
source "$SETUP_ENV" release
set -u

case "$OUTDIR" in
  "$BASELINE_DIR"|"$REPO_ROOT/$BASELINE_DIR")
    echo "ERROR: Refusing to write to baseline results directory: $OUTDIR"
    exit 2
    ;;
esac

if [ -e "$OUTDIR" ] && [ ! -d "$OUTDIR" ]; then
  echo "ERROR: Output path exists but is not a directory: $OUTDIR"
  exit 3
fi

if [ -d "$OUTDIR" ] && [ "$(find "$OUTDIR" -mindepth 1 -maxdepth 1 | wc -l)" -ne 0 ]; then
  echo "ERROR: Output directory already exists and is not empty: $OUTDIR"
  echo "Refusing to overwrite existing files."
  exit 4
fi

mkdir -p "$OUTDIR"

echo "Validation output directory: $OUTDIR"
echo "Accel-Sim binary: $ACCEL_SIM"
echo "GPGPU-Sim config: $VALIDATION_GPGPUSIM_CONFIG"
echo "Trace config: $VALIDATION_TRACE_CONFIG"

for required in "$ACCEL_SIM" "$VALIDATION_GPGPUSIM_CONFIG" "$VALIDATION_TRACE_CONFIG"; do
  if [ ! -e "$required" ]; then
    echo "ERROR: Required file does not exist: $required"
    exit 5
  fi
done

run_trace() {
  local trace_path="$1"
  local output_name="$2"

  if [ ! -e "$trace_path" ]; then
    echo "ERROR: Trace path does not exist: $trace_path"
    exit 6
  fi

  echo "========================================"
  echo "Running trace:"
  echo "$trace_path"
  echo "Output: $OUTDIR/$output_name"
  echo "========================================"

  "$ACCEL_SIM" \
    -trace "$trace_path" \
    -config "$VALIDATION_GPGPUSIM_CONFIG" \
    -config "$VALIDATION_TRACE_CONFIG" \
    > "$OUTDIR/$output_name" 2>&1

  echo "Finished: $output_name"
}

run_trace \
  "$REPO_ROOT/hw_run/rodinia-3.1/9.1/nn-rodinia-3.1/__data_filelist_4__r_5__lat_30__lng_90/traces/kernelslist.g" \
  "nn.txt"

run_trace \
  "$REPO_ROOT/hw_run/rodinia-3.1/9.1/bfs-rodinia-3.1/__data_graph65536_txt/traces/kernelslist.g" \
  "bfs65536.txt"

run_trace \
  "$REPO_ROOT/hw_run/rodinia-3.1/9.1/hotspot-rodinia-3.1/1024_2_2___data_temp_1024___data_power_1024_output_out/traces/kernelslist.g" \
  "hotspot1024.txt"

run_trace \
  "$REPO_ROOT/hw_run/rodinia-3.1/9.1/backprop-rodinia-3.1/65536/traces/kernelslist.g" \
  "backprop.txt"

run_trace \
  "$REPO_ROOT/hw_run/rodinia-3.1/9.1/pathfinder-rodinia-3.1/100000_100_20___result_txt/traces/kernelslist.g" \
  "pathfinder.txt"

echo "========================================"
echo "Validation completed successfully."
echo "Outputs written to: $OUTDIR"
echo "========================================"
