// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit). See LICENSE.
`timescale 1ns/1ps
// Functional monitor-load profile, not an analogue RAMDAC model.
// RGB bits indicate terminated monitor channels (111=color,010=mono,000=none).
// Nominal six-bit thresholds: a terminated channel crosses near half-scale;
// an unterminated output has twice the voltage and crosses near quarter-scale.
// DAC entry 0 is the blank-screen firmware test path. No physical threshold,
// settling time, comparator tolerance or arbitrary active-pixel sense claim.
module palim_pvga1a_monitor_sense #(parameter [2:0] MONITOR_LOAD=3'b111)(
 input wire [17:0] dac_zero,output wire [7:0] status
);
 wire high_red=dac_zero[17:12]>=(MONITOR_LOAD[2]?6'd32:6'd16);
 wire high_green=dac_zero[11:6]>=(MONITOR_LOAD[1]?6'd32:6'd16);
 wire high_blue=dac_zero[5:0]>=(MONITOR_LOAD[0]?6'd32:6'd16);
 assign status=(high_red || high_green || high_blue)?8'h00:8'h10;
endmodule
