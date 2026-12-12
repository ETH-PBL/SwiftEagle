# SwiftEagle (IROS 2024) - RTL simulation demo of the FPGA programmable logic.
#
# The full flow (Vivado/Vitis 2023.2, Kria K26 SOM, custom baseboard) needs
# licensed vendor tools and the drone hardware. This image instead builds the
# open-source RTL with Verilator and runs testbenches for the DShot motor
# generator, the S-Bus RC receiver decoder and the event-camera (EVT 2.1)
# accumulation/video pipeline.
#
# Build:  docker build -t osrr/eth-pbl__swifteagle:demo .
# Run:    docker run --rm -e NVIDIA_VISIBLE_DEVICES=void osrr/eth-pbl__swifteagle:demo
# Keep the output images (PPM event frames, lint and simulation logs):
#         docker run --rm -e NVIDIA_VISIBLE_DEVICES=void -e OUT_DIR=/out \
#             -v "$PWD/out":/out osrr/eth-pbl__swifteagle:demo
# Verilator is built from source: Ubuntu's 5.020 rejects the simulation-only
# reset loop of column_memory.sv (BLKLOOPINIT, delayed assignment to an array
# inside a for loop), which newer releases support.
ARG VERILATOR_VERSION=v5.036
FROM ubuntu:24.04 AS verilator
ARG VERILATOR_VERSION
ENV DEBIAN_FRONTEND=noninteractive
RUN apt-get update \
    && apt-get install -y --no-install-recommends git ca-certificates g++ make autoconf \
       flex bison help2man perl python3 libfl-dev zlib1g-dev \
    && rm -rf /var/lib/apt/lists/*
RUN git clone --depth 1 -b "${VERILATOR_VERSION}" https://github.com/verilator/verilator.git /src/verilator \
    && cd /src/verilator && autoconf && ./configure --prefix=/opt/verilator \
    && make -j"$(nproc)" && make install

FROM ubuntu:24.04
ENV DEBIAN_FRONTEND=noninteractive
RUN apt-get update \
    && apt-get install -y --no-install-recommends g++ make perl python3 libfl2 zlib1g \
    && rm -rf /var/lib/apt/lists/*
COPY --from=verilator /opt/verilator /opt/verilator
ENV PATH=/opt/verilator/bin:$PATH

WORKDIR /opt/swifteagle
COPY ProgrammableLogic /opt/swifteagle/ProgrammableLogic
COPY docker /opt/swifteagle/docker
RUN docker/build_sims.sh /opt/swifteagle/ProgrammableLogic/sources/hdl \
        /opt/swifteagle/docker/tb /opt/swifteagle/sim \
    && find /opt/swifteagle/sim -name '*.o' -delete

USER ubuntu
CMD ["/opt/swifteagle/docker/run_demo.sh"]
