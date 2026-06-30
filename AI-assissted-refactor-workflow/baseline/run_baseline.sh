#!/bin/bash

ACCEL_SIM=/accel-sim/accel-sim-framework/gpu-simulator/bin/release/accel-sim.out

GPGPUSIM_CONFIG=/accel-sim/accel-sim-framework/gpu-simulator/gpgpu-sim/configs/tested-cfgs/SM86_RTX3070/gpgpusim.config
TRACE_CONFIG=/accel-sim/accel-sim-framework/gpu-simulator/configs/tested-cfgs/SM86_RTX3070/trace.config

OUTDIR=results
mkdir -p $OUTDIR

run_trace() {
    TRACE_PATH=$1
    OUTPUT_NAME=$2

    echo "========================================"
    echo "Running trace:"
    echo "$TRACE_PATH"
    echo "Output: $OUTDIR/$OUTPUT_NAME"
    echo "========================================"

    $ACCEL_SIM \
        -trace $TRACE_PATH \
        -config $GPGPUSIM_CONFIG \
        -config $TRACE_CONFIG \
        > $OUTDIR/$OUTPUT_NAME 2>&1

    echo "Finished: $OUTPUT_NAME"
    echo
}

run_trace \
/accel-sim/accel-sim-framework/hw_run/rodinia-3.1/9.1/nn-rodinia-3.1/__data_filelist_4__r_5__lat_30__lng_90/traces/kernelslist.g \
nn.txt

run_trace \
/accel-sim/accel-sim-framework/hw_run/rodinia-3.1/9.1/bfs-rodinia-3.1/__data_graph65536_txt/traces/kernelslist.g \
bfs65536.txt

run_trace \
/accel-sim/accel-sim-framework/hw_run/rodinia-3.1/9.1/hotspot-rodinia-3.1/1024_2_2___data_temp_1024___data_power_1024_output_out/traces/kernelslist.g \
hotspot1024.txt

run_trace \
/accel-sim/accel-sim-framework/hw_run/rodinia-3.1/9.1/backprop-rodinia-3.1/65536/traces/kernelslist.g \
backprop.txt

run_trace \
/accel-sim/accel-sim-framework/hw_run/rodinia-3.1/9.1/pathfinder-rodinia-3.1/100000_100_20___result_txt/traces/kernelslist.g \
pathfinder.txt