# Shared Dockerfile for the VS 2022 and VS 2026 MSVC images.
# Select the toolchain with build args (see ../build-docker-images.sh):
#   VS 2022: PACKAGES_DIR=vagrant/packages-vs2022 VS_DIR=VS2022 VC_ZIP=VC2022.zip X64_BAT=x64-vs2022.bat CONAN_MSVC_VERSION=194 VS_MAJOR=17 VS_VERSION=17.14.47 VSWHERE_JSON=vswhere-vs2022.json
#   VS 2026: PACKAGES_DIR=vagrant/packages-vs2026 VS_DIR=VS2026 VC_ZIP=VC2026.zip X64_BAT=x64-vs2026.bat CONAN_MSVC_VERSION=195 VS_MAJOR=18 VS_VERSION=18.13.2 VSWHERE_JSON=vswhere-vs2026.json
ARG PACKAGES_DIR=vagrant/packages-vs2026
ARG VS_DIR=VS2026
ARG VC_ZIP=VC2026.zip

FROM ubuntu:24.04 AS sources

ARG PACKAGES_DIR
ARG VS_DIR
ARG VC_ZIP

ENV DEBIAN_FRONTEND=noninteractive

RUN apt-get update \
    && apt-get install -y --no-install-recommends unzip \
    && rm -rf /var/lib/apt/lists/*

USER root
WORKDIR /home/wine

COPY ${PACKAGES_DIR}/ /home/wine/
ADD https://github.com/git-for-windows/git/releases/download/v2.53.0.windows.3/MinGit-2.53.0.3-busybox-64-bit.zip Git.zip
COPY --chown=root:root msvc-cpp/setup/prepare-sources.sh /tmp/prepare-sources.sh
RUN bash /tmp/prepare-sources.sh "${VS_DIR}" "${VC_ZIP}" \
    && rm -f /tmp/prepare-sources.sh

# Patch Wine's cmd.exe in a discarded stage so the final image needs no Python.
FROM ubuntu:24.04 AS cmd-patcher

ENV DEBIAN_FRONTEND=noninteractive

RUN apt-get update \
    && apt-get install -y --no-install-recommends python3 \
    && rm -rf /var/lib/apt/lists/*

COPY --from=stort0/docker-wine:base /opt/wine-devel/lib/wine/x86_64-windows/cmd.exe /tmp/cmd.exe
COPY --chown=root:root msvc-cpp/patch-wine-cmd.py /tmp/patch-wine-cmd.py
RUN python3 /tmp/patch-wine-cmd.py /tmp/cmd.exe \
    && rm -f /tmp/patch-wine-cmd.py

FROM stort0/docker-wine:base

ARG VS_DIR=VS2026
ARG X64_BAT=x64-vs2026.bat
ARG CONAN_MSVC_VERSION=195
ARG VS_MAJOR=18
ARG VS_VERSION=18.13.2
ARG VSWHERE_JSON=vswhere-vs2026.json

# Use the cmd.exe patched in the build stage to avoid extra prompt newlines.
COPY --from=cmd-patcher /tmp/cmd.exe /opt/wine-devel/lib/wine/x86_64-windows/cmd.exe

# Set batch script to set 64 Bit environment
COPY --chown=wine:root msvc-cpp/${X64_BAT} /home/wine/.wine/drive_c/x64.bat

# Set an application entrypoint that loads automatically the environment variables
COPY --chown=wine:root msvc-cpp/wine64-entrypoint /usr/local/bin/wine64-entrypoint

# Prepare Conan profile (compiler.version is set per build target below)
COPY --chown=wine:root msvc-cpp/.conan2 /home/wine/.wine/drive_c/users/wine/.conan2

WORKDIR /home/wine/.wine/drive_c

COPY --from=sources --chown=wine:root /home/wine/Tools /home/wine/.wine/drive_c/Tools

USER root

RUN echo "Fix Permissions" \
    && sed -i "s/^compiler.version=.*/compiler.version=${CONAN_MSVC_VERSION}/" /home/wine/.wine/drive_c/users/wine/.conan2/profiles/default \
    && chmod +x /usr/local/bin/wine64-entrypoint \
    && chown -R wine:root ./Tools Tools/${VS_DIR} Tools/SDK || echo "Done" \
    && chmod -R 775 ./Tools Tools/${VS_DIR} Tools/SDK || echo "Done" ;

RUN sed -i 's/manager/store/g' /home/wine/.wine/drive_c/Tools/Git/etc/gitconfig

# Linux-side wrappers so the Windows toolchain works from bash, docker exec and
# plain devcontainers (no custom terminal profile required).
COPY --chown=root:root msvc-cpp/wine-run /usr/local/bin/wine-run
COPY --chown=wine:root msvc-cpp/msvc-run.bat /home/wine/.wine/drive_c/msvc-run.bat
COPY --chown=wine:root msvc-cpp/vswhere.c /home/wine/.wine/drive_c/vswhere.c
COPY --chown=root:root msvc-cpp/setup/${VSWHERE_JSON} /tmp/vswhere.json
COPY --chown=root:root msvc-cpp/setup/install-linux-wrappers.sh /tmp/install-linux-wrappers.sh
RUN bash /tmp/install-linux-wrappers.sh \
    && rm -f /tmp/install-linux-wrappers.sh
COPY --chown=wine:root msvc-cpp/setup/initialize-wine-tools.sh /tmp/initialize-wine-tools.sh

USER wine

RUN bash /tmp/initialize-wine-tools.sh "${VS_MAJOR}" "${VS_DIR}" \
    && rm -f /tmp/initialize-wine-tools.sh

ENTRYPOINT [ "/usr/local/bin/wine64-entrypoint" ]
