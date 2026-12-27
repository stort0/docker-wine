# Shared Dockerfile for the VS 2022 and VS 2026 MSVC images.
# Select the toolchain with build args (see ../build-docker-images.sh):
#   VS 2022: PACKAGES_DIR=vagrant/packages-vs2022 VS_DIR=VS2022 VC_ZIP=VC2022.zip X64_BAT=x64-vs2022.bat CONAN_MSVC_VERSION=194 VS_MAJOR=17 VS_VERSION=17.14.47
#   VS 2026: PACKAGES_DIR=vagrant/packages-vs2026 VS_DIR=VS2026 VC_ZIP=VC2026.zip X64_BAT=x64-vs2026.bat CONAN_MSVC_VERSION=195 VS_MAJOR=18 VS_VERSION=18.13.2
ARG PACKAGES_DIR=vagrant/packages-vs2026
ARG VS_DIR=VS2026
ARG VC_ZIP=VC2026.zip

FROM stort0/docker-wine:base AS sources

ARG PACKAGES_DIR
ARG VS_DIR
ARG VC_ZIP

USER root

COPY ${PACKAGES_DIR}/ /home/wine/
ADD https://github.com/git-for-windows/git/releases/download/v2.53.0.windows.3/MinGit-2.53.0.3-busybox-64-bit.zip Git.zip

RUN echo "Extracting Visual C++ compiler" \
    && mkdir -p Tools/${VS_DIR} \
    && unzip -d Tools/${VS_DIR}/ -q ${VC_ZIP}; \
    echo "Extracting Windows SDK" \
    && mkdir -p Tools/SDK \
    && unzip -d Tools/SDK/ -q SDK.zip; \
    echo "Removing arm libraries from SDK" \
    && (find ./Tools/SDK -type d -name 'arm*' -exec rm -rf "{}" \;  || echo "Done") \
    && echo "Removing old SDK versions" \
    && (find ./Tools/SDK -type d -name '10.0.1[4-6]???.0' -exec rm -rf "{}" \;  || echo "Done") \
    && echo "Extracting CMake" \
    && unzip -d Tools/ -q CMake.zip; \
    echo "Extracting Conan" \
    && unzip -d Tools/ -q Conan.zip; \
    echo "Extracting Ninja" \
    && unzip -d Tools/Ninja -q Ninja.zip; \
    echo "Extracting Wix Toolset" \
    && unzip -d Tools/Wix -q WIX.zip; \
    echo "Extracting Git" \
    && unzip -d Tools/Git -q Git.zip; 

FROM stort0/docker-wine:base

ARG VS_DIR=VS2026
ARG X64_BAT=x64-vs2026.bat
ARG CONAN_MSVC_VERSION=195
ARG VS_MAJOR=18
ARG VS_VERSION=18.13.2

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
COPY --chown=root:root msvc-cpp/patch-wine-cmd.py /tmp/patch-wine-cmd.py
RUN /usr/bin/python3 /tmp/patch-wine-cmd.py && rm -f /tmp/patch-wine-cmd.py
COPY --chown=wine:root msvc-cpp/msvc-run.bat /home/wine/.wine/drive_c/msvc-run.bat
COPY --chown=wine:root msvc-cpp/vswhere.c /home/wine/.wine/drive_c/vswhere.c
RUN chmod 755 /usr/local/bin/wine-run \
    && ln -sf /usr/local/bin/wine64-entrypoint /usr/local/bin/cmd \
    && for t in cmake ctest cpack ninja conan cl link lib nmake ml64 rc dumpbin editbin git candle light heat insignia; do \
         ln -sf wine-run "/usr/local/bin/${t}"; \
       done \
    && mkdir -p "/home/wine/.wine/drive_c/Program Files (x86)/Microsoft Visual Studio/Installer" \
    && printf '[\n  {\n    "instanceId": "00000000-0000-0000-0000-000000000000",\n    "installationPath": "C:\\\\Tools\\\\%s",\n    "installationVersion": "%s",\n    "displayName": "Visual Studio Community %s",\n    "productId": "Microsoft.VisualStudio.Product.Community"\n  }\n]\n' \
         "${VS_DIR}" "${VS_VERSION}" "${VS_MAJOR}" \
         > "/home/wine/.wine/drive_c/Program Files (x86)/Microsoft Visual Studio/Installer/vswhere.json" \
    && chown -R wine:root "/home/wine/.wine/drive_c/Program Files (x86)"

USER wine

RUN set -e \
    && export XDG_RUNTIME_DIR=/tmp/runtime-wine \
    && mkdir -p "$XDG_RUNTIME_DIR" \
    && chmod 700 "$XDG_RUNTIME_DIR" \
    && wine64 reg add 'HKLM\SOFTWARE\Microsoft\Microsoft SDKs\Windows\v10.0' /v InstallationFolder /t REG_SZ /d 'C:\Tools\SDK\10\' /f >/dev/null \
    && wine64 reg add 'HKLM\SOFTWARE\WOW6432Node\Microsoft\Microsoft SDKs\Windows\v10.0' /v InstallationFolder /t REG_SZ /d 'C:\Tools\SDK\10\' /f >/dev/null \
    && wine64 reg add 'HKLM\SOFTWARE\Microsoft\Windows Kits\Installed Roots' /v KitsRoot10 /t REG_SZ /d 'C:\Tools\SDK\10\' /f >/dev/null \
    && wine64 reg add 'HKLM\SOFTWARE\WOW6432Node\Microsoft\Windows Kits\Installed Roots' /v KitsRoot10 /t REG_SZ /d 'C:\Tools\SDK\10\' /f >/dev/null \
    && wine64 reg add 'HKLM\SOFTWARE\Microsoft\VisualStudio\SxS\VS7' /v "${VS_MAJOR}.0" /t REG_SZ /d "C:\\Tools\\${VS_DIR}\\" /f >/dev/null \
    && wine64 reg add 'HKLM\SOFTWARE\WOW6432Node\Microsoft\VisualStudio\SxS\VS7' /v "${VS_MAJOR}.0" /t REG_SZ /d "C:\\Tools\\${VS_DIR}\\" /f >/dev/null \
    && wineserver -w \
    && wine64 cmd /c 'C:\x64.bat >nul 2>&1 && cl /nologo /O2 /Fe:C:\vswhere.exe /Fo:C:\vswhere.obj C:\vswhere.c' \
    && mv /home/wine/.wine/drive_c/vswhere.exe "/home/wine/.wine/drive_c/Program Files (x86)/Microsoft Visual Studio/Installer/vswhere.exe" \
    && rm -f /home/wine/.wine/drive_c/vswhere.c /home/wine/.wine/drive_c/vswhere.obj \
    && (wine64 cmd /c 'taskkill /F /IM vctip.exe' >/dev/null 2>&1 || true)

ENTRYPOINT [ "/usr/local/bin/wine64-entrypoint" ]
