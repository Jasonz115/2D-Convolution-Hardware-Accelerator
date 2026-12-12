# 2D Convolution Hardware Accelerator

## Project Overview

Designed, implemented, and verified a parameterized 2D convolution hardware accelerator using SystemVerilog as part of ESE 507: Digital Systems at Stony Brook University.

The project progressively develops a hardware accelerator from a basic multiply-accumulate (MAC) unit into a parallelized convolution architecture, emphasizing throughput, latency, and hardware efficiency.

## Key Features

- Parameterized input dimensions, kernel size, and data width
- Pipelined multiply-accumulate datapath
- AXI-Stream input and output interfaces
- Fixed-point arithmetic with configurable shifting and saturation
- Finite state machine (FSM) control
- Parallel multiplication and pipelined adder tree
- RTL synthesis and power, performance, and area (PPA) analysis

## Project Structure

| Directory | Description |
|---|---|
| [Part 1](./part1) | Unpipelined and pipelined MAC units |
| [Part 2](./part2) | Input memory and AXI-Stream interface |
| [Part 3](./part3) | Integrated 2D convolution accelerator |
| [Part 4](./part4) | Parallelized convolution accelerator |

## Part 1 – Multiply-Accumulate Unit

- Implemented unpipelined and pipelined MAC architectures.
- Synchronized arithmetic operations using pipeline registers.
- Implemented arithmetic shifting and signed output saturation.
- Evaluated timing performance through RTL synthesis.

## Part 2 – Input Memory and Control

- Developed AXI-Stream-compatible input memory modules.
- Implemented FSM-based control for loading input matrices, weights, and bias.
- Optimized memory addressing using sequential address counters.
- Verified functionality under varying input-valid probabilities.

## Part 3 – Integrated Convolution Accelerator

- Integrated input memory, pipelined MAC, control logic, and output FIFO.
- Supported configurable convolution stride and kernel dimensions.
- Verified functional correctness across 10,000 convolution tests with zero errors.
- Evaluated throughput, latency, energy consumption, and area-delay product.

## Part 4 – Performance Optimization

- Parallelized kernel multiplication to reduce computation latency.
- Implemented a pipelined adder tree for product accumulation.
- Reduced dependence on sequential kernel traversal.
- Evaluated architectural trade-offs between computation speed and hardware resource utilization.

## Tools and Technologies

- **Hardware Description Language:** SystemVerilog
- **Simulation and Verification:** Siemens QuestaSim
- **RTL Synthesis:** Synopsys Design Compiler
- **Communication Protocol:** AXI-Stream
- **Version Control:** Git and GitHub

## Contributors

- Jason Zheng
- Andy Zhou

Developed as a collaborative graduate-level engineering project at Stony Brook University.
