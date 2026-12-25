# syntax=docker/dockerfile:1.7
# Pinned SpinalLean + EDA toolchain image for Argus, Pollux, and CI.
#
# Contains:
#   - Debian 13 (trixie) + Python 3.13.9, gcc/g++ 14.2.0, make, perl, tar, ccache, zstd
#   - Temurin JDK 21.0.13.1+2 (/opt/jdk)
#   - sbt-launch 1.10.7 (/opt/bin/sbt-launch.jar) + warm sbt/Coursier cache (/opt/sbt, /opt/cache/coursier)
#   - OSS CAD Suite 2026-05-01 (/opt/oss-cad-suite: Yosys, Verilator, Icarus Verilog)
#   - Lean 4.36.0 (/opt/lean/lean-4.36.0-linux, verified by verify_lean.py during build)

FROM docker.io/library/python:3.13.9-trixie@sha256:5af92a47f819b7a6ec0bb3806862fe2cef7ea345e463be1a56c2830152cbac65

SHELL ["/bin/bash", "-euo", "pipefail", "-c"]

LABEL org.opencontainers.image.source="https://github.com/riscPrint/SpinalLean"
LABEL org.opencontainers.image.description="Pinned SpinalLean + EDA toolchain (Lean 4.36.0, OSS CAD Suite 2026-05-01, Temurin JDK 21, sbt 1.10.7)"

ARG JDK_URL="https://github.com/adoptium/temurin21-binaries/releases/download/jdk-21.0.13.1%2B2/OpenJDK21U-jdk_x64_linux_hotspot_21.0.13.1_2.tar.gz"
ARG JDK_SHA256="bb8a93f9ae6e7a693b2b721e85dbeff26ae1a77447985a8d7afcdd9c7cf6222e"
ARG SBT_URL="https://repo1.maven.org/maven2/org/scala-sbt/sbt-launch/1.10.7/sbt-launch-1.10.7.jar"
ARG SBT_SHA256="3cca02818047327a83efde776103a1ef92f76f72c062badbbb062499a3270c07"
ARG SUITE_URL="https://github.com/YosysHQ/oss-cad-suite-build/releases/download/2026-05-01/oss-cad-suite-linux-x64-20260501.tgz"
ARG SUITE_SHA256="1beaa8967fa156d5fbc9911bd7a09822365fc6f2384b27bdbbc739010bdd2e7e"
ARG LEAN_VERSION="4.36.0"
ARG LEAN_URL="https://github.com/leanprover/lean4/releases/download/v4.36.0/lean-4.36.0-linux.tar.zst"
ARG LEAN_SHA256="2b7ab1ed8b92d2e6abfaf41344823b510064dbc9c0260cac73eb496ab2dea6eb"

RUN apt-get update \
 && apt-get install -y --no-install-recommends ccache lld zstd \
 && rm -rf /var/lib/apt/lists/* \
 && mkdir -p /opt/bin /opt/lean /opt/sbt /opt/cache/coursier /opt/cache/verilator-fast

# 1. Temurin JDK 21 + sbt-launch 1.10.7
RUN set -euo pipefail \
 && curl -fsSL --proto '=https' --retry 3 -o /tmp/jdk.tar.gz "${JDK_URL}" \
 && echo "${JDK_SHA256}  /tmp/jdk.tar.gz" | sha256sum --check --strict - \
 && tar -xzf /tmp/jdk.tar.gz -C /opt --no-same-owner \
 && mv /opt/jdk-21* /opt/jdk \
 && rm -f /tmp/jdk.tar.gz \
 && curl -fsSL --proto '=https' --retry 3 -o /opt/bin/sbt-launch.jar "${SBT_URL}" \
 && echo "${SBT_SHA256}  /opt/bin/sbt-launch.jar" | sha256sum --check --strict -

# 2. OSS CAD Suite 2026-05-01 (Yosys, Verilator, Icarus Verilog)
RUN set -euo pipefail \
 && curl -fsSL --proto '=https' --retry 3 -o /tmp/oss-cad-suite.tgz "${SUITE_URL}" \
 && echo "${SUITE_SHA256}  /tmp/oss-cad-suite.tgz" | sha256sum --check --strict - \
 && tar -xzf /tmp/oss-cad-suite.tgz -C /opt --no-same-owner \
 && rm -f /tmp/oss-cad-suite.tgz \
 && /opt/oss-cad-suite/bin/yosys -V | grep -q '^Yosys 0.64+174 (git sha1 18b832247' \
 && /opt/oss-cad-suite/bin/verilator --version | grep -q '^Verilator 5.049 devel rev v5.048-26-g25d4827bd' \
 && /opt/oss-cad-suite/bin/iverilog -V | head -n1 | grep -q '^Icarus Verilog version 14.0 (devel) (s20251012-154-'

# 3. Lean 4.36.0 (verified against the archive by SpinalLean's verify_lean.py)
COPY SpinalLean/riscv/scripts/verify_lean.py /tmp/verify_lean.py
RUN set -euo pipefail \
 && curl -fsSL --proto '=https' --retry 3 -o "/tmp/lean-${LEAN_VERSION}-linux.tar.zst" "${LEAN_URL}" \
 && echo "${LEAN_SHA256}  /tmp/lean-${LEAN_VERSION}-linux.tar.zst" | sha256sum --check --strict - \
 && zstd -dc "/tmp/lean-${LEAN_VERSION}-linux.tar.zst" | tar -x -C /opt/lean --no-same-owner \
 && python3 -I /tmp/verify_lean.py "/tmp/lean-${LEAN_VERSION}-linux.tar.zst" "${LEAN_SHA256}" "/opt/lean/lean-${LEAN_VERSION}-linux" \
 && echo "${LEAN_SHA256}" > /opt/lean/VERIFIED_SHA256 \
 && rm -f "/tmp/lean-${LEAN_VERSION}-linux.tar.zst" /tmp/verify_lean.py

ENV JAVA_HOME="/opt/jdk"
ENV PATH="/opt/oss-cad-suite/bin:/opt/lean/lean-${LEAN_VERSION}-linux/bin:/opt/jdk/bin:/opt/bin:${PATH}"

# 3b. Pre-build Verilator static runtime (libverilated_vpi.a) + GCC precompiled header (vpch.hpp.gch)
RUN python3 - <<'PY'
import hashlib, os, subprocess
vroot = subprocess.check_output(["verilator", "-getenv", "VERILATOR_ROOT"], text=True).strip()
vver = subprocess.check_output(["verilator", "--version"], text=True).strip()
cxx = "g++"
cxx_ver = "\n".join(subprocess.check_output([cxx, "--version"], text=True).splitlines()[:2])
flags = ["-O0", "-pipe", "-std=gnu++17", "-faligned-new", "-Wno-attributes", "-Wno-deprecated-declarations"]
key = hashlib.sha256(f"{vver}\n{cxx_ver}\n{vroot}\n{' '.join(flags)}\nfast-v1".encode()).hexdigest()[:16]
d = f"/opt/cache/verilator-fast/{key}"
os.makedirs(d, exist_ok=True)
inc = [f"-I{vroot}/include", f"-I{vroot}/include/vltstd"]
objs = []
for name in ("verilated.cpp", "verilated_threads.cpp", "verilated_vpi.cpp"):
    o = f"/tmp/{name}.o"
    subprocess.run([cxx, "-c", *flags, *inc, f"{vroot}/include/{name}", "-o", o], check=True)
    objs.append(o)
subprocess.run(["ar", "rcs", f"{d}/libverilated_vpi.a", *objs], check=True)
for o in objs:
    os.remove(o)
pch_hdr = f"{d}/vpch.hpp"
open(pch_hdr, "w").write(
    '#include "verilated.h"\n#include "verilated_syms.h"\n#include "verilated_vpi.h"\n'
    '#include <cstdio>\n#include <cstdlib>\n#include <fstream>\n#include <memory>\n#include <string>\n#include <utility>\n'
)
subprocess.run([cxx, "-x", "c++-header", *flags, *inc, pch_hdr, "-o", f"{pch_hdr}.gch"], check=True)
print(f"Prebuilt verilator-fast cache at {d}")
PY

# 4. Pre-warm sbt 1.10.7 boot, Scala 2.12/2.13 compiler bridges, and Coursier dependencies
COPY scripts/sbt /tmp/warm/scripts/sbt
COPY SpinalLean/backend/build.sbt /tmp/warm/SpinalLean/backend/build.sbt
COPY SpinalLean/backend/project/build.properties /tmp/warm/SpinalLean/backend/project/build.properties
COPY SpinalLean/backend/project/spinal-axis.sbt /tmp/warm/SpinalLean/backend/project/spinal-axis.sbt
RUN set -euo pipefail \
 && mkdir -p /tmp/warm/SpinalLean/backend/src/main/scala \
 && echo 'object Warm' > /tmp/warm/SpinalLean/backend/src/main/scala/Warm.scala \
 && cd /tmp/warm/SpinalLean/backend \
 && COURSIER_CACHE=/opt/cache/coursier/v1 \
    RVW_SPINAL_SOURCE="" \
    java -Xmx3g -Xss8m \
      -Dsbt.global.base=/opt/sbt/global \
      -Dsbt.boot.directory=/opt/sbt/boot \
      -Dsbt.ivy.home=/opt/sbt/ivy2 \
      -Dsbt.coursier.home=/opt/cache/coursier \
      -Dsbt.server.autostart=false \
      -Dsbt.ci=true \
      -Dsbt.supershell=false \
      -Dsbt.color=false \
      -Dsbt.log.noformat=true \
      -jar /opt/bin/sbt-launch.jar \
      '++2.13.14!' 'Test / compile' \
 && rm -rf /tmp/warm \
 && chmod -R a+rX /opt

USER 65532:65532
WORKDIR /tmp
