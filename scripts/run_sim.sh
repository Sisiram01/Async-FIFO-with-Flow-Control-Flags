#!/usr/bin/env bash
set -e
TOP_TB="cdc_fifo_tb"
WORK_DIR="build/xsim_cli"
mkdir -p "$WORK_DIR"
cd "$WORK_DIR"
echo ">> Compiling with xvlog..."
xvlog --sv ../../rtl/*.sv ../../sim/cdc_fifo_tb.sv
echo ">> Elaborating with xelab..."
xelab ${TOP_TB} -debug typical -s ${TOP_TB}_sim
echo ">> Running with xsim..."
xsim ${TOP_TB}_sim -runall
