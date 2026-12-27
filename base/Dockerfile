FROM ubuntu:24.04

# UID/GID of the wine user. Defaults to the usual first Linux user, and
# build-docker-images.sh passes the invoking host user's IDs. Frees the base
# image's `ubuntu` user (1000:1000) so devcontainers can remap wine on hosts
# with any UID/GID.
ARG WINE_UID=1000
ARG WINE_GID=1000

ENV WINEARCH=win64 \
    WINEDEBUG=-all,err \
    DISPLAY=:0.0

RUN export DEBIAN_FRONTEND="noninteractive" \
    && echo "Configuring Ubuntu with required tools for Wine" \
    && apt-get update \
    && apt-get install -y \
        gnupg2 \
        ca-certificates \
        curl \
        p7zip \
        unzip \
        xz-utils \
        zenity \
        cabextract \
        binutils \
        winbind \
    && echo "Configuring WineHQ mirror" \
    && mkdir -pm755 /etc/apt/keyrings \
    && dpkg --add-architecture i386 \
    && curl -L https://dl.winehq.org/wine-builds/winehq.key -o /etc/apt/keyrings/winehq-archive.key \
    && curl -L https://dl.winehq.org/wine-builds/ubuntu/dists/noble/winehq-noble.sources -o /etc/apt/sources.list.d/winehq.sources \
    && apt-get update \
    && apt-get install -y --install-recommends winehq-devel \
    && echo "Download winetricks" \
    && curl -L https://raw.githubusercontent.com/Winetricks/winetricks/refs/heads/master/src/winetricks -o /usr/local/bin/winetricks \
    && chmod +rx /usr/local/bin/winetricks \
    && echo "Cleaning system" \
    && apt-get autoclean \
    && apt-get clean \
    && apt-get autoremove --purge \
    && rm -rf /var/cache/apt/* \
    && rm -rf /tmp/*  \
    && echo "Creating wine user" \
    && mkdir -p /home/wine \
    && (userdel ubuntu 2>/dev/null || true) \
    && rm -rf /home/ubuntu \
    && (groupdel ubuntu 2>/dev/null || true) \
    && groupadd --gid ${WINE_GID} wine \
    && useradd -M -d /home/wine --shell /bin/bash --uid ${WINE_UID} --gid ${WINE_GID} wine \
    && chown -R wine:wine /home/wine

USER wine

WORKDIR /home/wine

RUN echo "Initializing the wine environment for the current user" && \
    wine wineboot --init \
    && while pgrep wineserver > /dev/null; do sleep 1; done \
    && winetricks --unattended win10 \
    && echo "Installing .NET 4.8" \
    && winetricks --unattended dotnet48 \
    && echo "Deleting cache files" \
    && rm -rf /home/wine/.cache/* /tmp/* \
    && echo "Restoring Windows 10 prefix version" \
    && winetricks --unattended win10 \
    && wineserver -w

# Wine's unified binary is `wine`; provide `wine64` for the entrypoint/scripts
USER root
RUN ln -sf /opt/wine-devel/bin/wine /usr/bin/wine64
USER wine

ENTRYPOINT [ "/bin/bash", "-c", "wine64 cmd" ]