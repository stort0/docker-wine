#define _CRT_SECURE_NO_WARNINGS
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <shellapi.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

extern long unix_fork(void);
extern int unix_execve(const char *path, char *const argv[], char *const envp[]);
extern long unix_wait4(long pid, int *status, int options, void *rusage);
extern void unix_exit_group(int code);
extern int unix_dup2(int oldfd, int newfd);
extern int unix_close(int fd);
extern int unix_pipe(int fds[2]);
extern long unix_read(int fd, void *buf, unsigned long count);
extern long unix_write(int fd, const void *buf, unsigned long count);

typedef struct PumpArgs {
    int unix_fd;
    HANDLE win_handle;
} PumpArgs;

static DWORD WINAPI output_pump(LPVOID param)
{
    PumpArgs *a = (PumpArgs *)param;
    char buf[8192];
    for (;;) {
        long n = unix_read(a->unix_fd, buf, sizeof(buf));
        if (n == -4) continue;
        if (n <= 0) break;
        long off = 0;
        while (off < n) {
            DWORD written = 0;
            if (!WriteFile(a->win_handle, buf + off, (DWORD)(n - off), &written, NULL) || written == 0)
                goto done;
            off += written;
        }
    }
done:
    unix_close(a->unix_fd);
    LocalFree(a);
    return 0;
}

static DWORD WINAPI input_pump(LPVOID param)
{
    PumpArgs *a = (PumpArgs *)param;
    char buf[8192];
    for (;;) {
        DWORD got = 0;
        if (!ReadFile(a->win_handle, buf, sizeof(buf), &got, NULL) || got == 0) break;
        long off = 0;
        while (off < (long)got) {
            long n = unix_write(a->unix_fd, buf + off, got - (DWORD)off);
            if (n == -4) continue;
            if (n <= 0) goto done;
            off += n;
        }
    }
done:
    unix_close(a->unix_fd);
    LocalFree(a);
    return 0;
}

typedef LONG (*wine_server_handle_to_fd_fn)(HANDLE, unsigned int, int *, unsigned int *);

static int std_handle_to_unix_fd(DWORD which)
{
    HANDLE h = GetStdHandle(which);
    if (!h || h == INVALID_HANDLE_VALUE) return -1;
    HMODULE nt = GetModuleHandleW(L"ntdll.dll");
    if (!nt) return -1;
    wine_server_handle_to_fd_fn fn =
        (wine_server_handle_to_fd_fn)GetProcAddress(nt, "wine_server_handle_to_fd");
    if (!fn) return -1;
    int fd = -1;
    unsigned int options = 0;
    LONG status = fn(h, 0, &fd, &options);
    if (status != 0 || fd < 0) return -1;
    return fd;
}

static char *wide_to_utf8(const wchar_t *w)
{
    int n = WideCharToMultiByte(CP_UTF8, 0, w, -1, NULL, 0, NULL, NULL);
    if (n <= 0) return NULL;
    char *s = (char *)LocalAlloc(LMEM_FIXED, (SIZE_T)n);
    if (!s) return NULL;
    WideCharToMultiByte(CP_UTF8, 0, w, -1, s, n, NULL, NULL);
    return s;
}

static void fail(const char *msg)
{
    DWORD written = 0;
    WriteFile(GetStdHandle(STD_ERROR_HANDLE), msg, (DWORD)strlen(msg), &written, NULL);
}

static int is_windows_only_var(const char *entry)
{
    static const char *const skip[] = {
        "PATH", "PATHEXT", "COMSPEC", "TEMP", "TMP",
        "APPDATA", "LOCALAPPDATA", "USERPROFILE", "HOMEDRIVE", "HOMEPATH",
        "SystemRoot", "SYSTEMROOT", "windir", "WINDIR",
        "ProgramFiles", "ProgramFiles(x86)", "ProgramW6432",
        "CommonProgramFiles", "CommonProgramFiles(x86)", "CommonProgramW6432",
        "ProgramData", "ALLUSERSPROFILE", "PUBLIC", "USERDOMAIN",
        "LOGONSERVER", "SESSIONNAME", "COMPUTERNAME",
        "PROCESSOR_ARCHITECTURE", "PROCESSOR_IDENTIFIER",
        NULL
    };
    const char *eq = strchr(entry, '=');
    size_t n = eq ? (size_t)(eq - entry) : strlen(entry);
    for (int i = 0; skip[i]; i++) {
        if (strlen(skip[i]) == n && _strnicmp(entry, skip[i], n) == 0) return 1;
    }
    return 0;
}

static char *build_env_entry(const char *prefix, const char *value)
{
    size_t plen = strlen(prefix);
    size_t vlen = strlen(value);
    char *s = (char *)LocalAlloc(LMEM_FIXED, plen + vlen + 1);
    if (!s) return NULL;
    memcpy(s, prefix, plen);
    memcpy(s + plen, value, vlen + 1);
    return s;
}

static char **build_unix_env(void)
{
    wchar_t *block = GetEnvironmentStringsW();
    int count = 0;
    if (block) {
        for (wchar_t *p = block; *p; p += wcslen(p) + 1) count++;
    }

    /* Windows env entries + mapped WINE_HOST_* + HOME/PATH fallbacks. */
    char **envp = (char **)LocalAlloc(LMEM_ZEROINIT, (SIZE_T)(count * 2 + 8) * sizeof(char *));
    if (!envp) {
        if (block) FreeEnvironmentStringsW(block);
        return NULL;
    }

    int j = 0;
    int have_home = 0, have_path = 0;
    if (block) {
        for (wchar_t *p = block; *p; p += wcslen(p) + 1) {
            if (*p == L'=') continue;
            char *entry = wide_to_utf8(p);
            if (!entry) continue;

            const char *eq = strchr(entry, '=');
            const char *name = entry;
            size_t name_len = eq ? (size_t)(eq - entry) : strlen(entry);

            if (name_len > 10 && _strnicmp(entry, "WINE_HOST_", 10) == 0) {
                const char *suffix = entry + 10;
                const char *value = eq ? eq + 1 : "";
                if (_stricmp(suffix, "PWD") != 0) {
                    char *mapped = (char *)LocalAlloc(LMEM_FIXED, name_len - 10 + strlen(value) + 2);
                    if (mapped) {
                        memcpy(mapped, suffix, name_len - 10);
                        mapped[name_len - 10] = '=';
                        strcpy(mapped + name_len - 10 + 1, value);
                        envp[j++] = mapped;
                        if (_stricmp(suffix, "HOME") == 0) have_home = 1;
                        if (_stricmp(suffix, "PATH") == 0) have_path = 1;
                    }
                }
            } else if (!is_windows_only_var(entry)) {
                if (name_len == 4 && _strnicmp(name, "HOME", 4) == 0) have_home = 1;
                if (name_len == 4 && _strnicmp(name, "PATH", 4) == 0) {
                    have_path = 1;
                } else {
                    envp[j++] = entry;
                }
            }
        }
        FreeEnvironmentStringsW(block);
    }

    if (!have_home) envp[j++] = build_env_entry("HOME=", "/home/wine");
    if (!have_path) envp[j++] = build_env_entry("PATH=", "/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin");
    envp[j] = NULL;
    return envp;
}

int main(void)
{
    int argc = 0;
    wchar_t **wargv = CommandLineToArgvW(GetCommandLineW(), &argc);
    if (!wargv || argc < 1) {
        fail("unix shim: failed to parse command line\n");
        return 127;
    }

    wchar_t module[MAX_PATH];
    DWORD len = GetModuleFileNameW(NULL, module, MAX_PATH);
    if (len == 0 || len >= MAX_PATH) {
        fail("unix shim: failed to get module path\n");
        return 127;
    }

    wchar_t *base = module;
    for (DWORD i = 0; i < len; i++) {
        if (module[i] == L'\\' || module[i] == L'/') base = module + i + 1;
    }
    size_t base_len = wcslen(base);
    if (base_len > 4 && _wcsicmp(base + base_len - 4, L".exe") == 0) {
        base[base_len - 4] = L'\0';
        base_len -= 4;
    }

    char *path = (char *)LocalAlloc(LMEM_FIXED, MAX_PATH * 4 + 64);
    if (!path) {
        fail("unix shim: out of memory\n");
        return 127;
    }
    strcpy(path, "/usr/local/bin/");
    int base_utf8_len = WideCharToMultiByte(CP_UTF8, 0, base, (int)base_len, NULL, 0, NULL, NULL);
    WideCharToMultiByte(CP_UTF8, 0, base, (int)base_len,
                        path + strlen(path), base_utf8_len, NULL, NULL);
    path[strlen("/usr/local/bin/") + base_utf8_len] = '\0';

    char **argv = (char **)LocalAlloc(LMEM_ZEROINIT, (SIZE_T)(argc + 1) * sizeof(char *));
    if (!argv) {
        fail("unix shim: out of memory\n");
        return 127;
    }
    for (int i = 0; i < argc; i++) {
        argv[i] = wide_to_utf8(wargv[i]);
        if (!argv[i]) {
            fail("unix shim: failed to convert arguments\n");
            return 127;
        }
    }

    char **envp = build_unix_env();
    if (!envp) {
        fail("unix shim: out of memory\n");
        return 127;
    }

    DWORD std_ids[3] = { STD_INPUT_HANDLE, STD_OUTPUT_HANDLE, STD_ERROR_HANDLE };
    HANDLE std_handles[3] = { NULL, NULL, NULL };
    int direct_fds[3] = { -1, -1, -1 };
    int child_fds[3] = { -1, -1, -1 };
    int parent_fds[3] = { -1, -1, -1 };
    int pipe_ends[3][2] = { { -1, -1 }, { -1, -1 }, { -1, -1 } };
    int pump_mode[3] = { 0, 0, 0 };

    for (int i = 0; i < 3; i++) {
        std_handles[i] = GetStdHandle(std_ids[i]);
        if (!std_handles[i] || std_handles[i] == INVALID_HANDLE_VALUE) continue;
        direct_fds[i] = std_handle_to_unix_fd(std_ids[i]);
        if (direct_fds[i] >= 0) {
            child_fds[i] = direct_fds[i];
            continue;
        }
        int p[2];
        if (unix_pipe(p) == 0) {
            pipe_ends[i][0] = p[0];
            pipe_ends[i][1] = p[1];
            if (i == 0) { /* child reads from p[0], parent writes to p[1] */
                child_fds[i] = p[0];
                parent_fds[i] = p[1];
                pump_mode[i] = 1;
            } else { /* child writes to p[1], parent reads from p[0] */
                child_fds[i] = p[1];
                parent_fds[i] = p[0];
                pump_mode[i] = 2;
            }
        }
    }

    long pid = unix_fork();
    if (pid == 0) {
        for (int i = 0; i < 3; i++) {
            if (child_fds[i] >= 0) unix_dup2(child_fds[i], i);
        }
        for (int i = 0; i < 3; i++) {
            if (direct_fds[i] > 2) unix_close(direct_fds[i]);
            if (pipe_ends[i][0] > 2) unix_close(pipe_ends[i][0]);
            if (pipe_ends[i][1] > 2) unix_close(pipe_ends[i][1]);
        }
        unix_execve(path, argv, envp);
        unix_exit_group(127);
    }

    for (int i = 0; i < 3; i++) {
        if (direct_fds[i] >= 0) unix_close(direct_fds[i]);
        if (pump_mode[i] == 1) { /* parent keeps p[1], closes p[0] */
            if (pipe_ends[i][0] >= 0) unix_close(pipe_ends[i][0]);
        } else if (pump_mode[i] == 2) { /* parent keeps p[0], closes p[1] */
            if (pipe_ends[i][1] >= 0) unix_close(pipe_ends[i][1]);
        } else {
            if (pipe_ends[i][0] >= 0) unix_close(pipe_ends[i][0]);
            if (pipe_ends[i][1] >= 0) unix_close(pipe_ends[i][1]);
        }
    }
    if (pid < 0) {
        fail("unix shim: fork failed\n");
        return 127;
    }

    HANDLE out_threads[3] = { NULL, NULL, NULL };
    for (int i = 0; i < 3; i++) {
        if (pump_mode[i] == 0) continue;
        PumpArgs *a = (PumpArgs *)LocalAlloc(LMEM_FIXED, sizeof(PumpArgs));
        if (!a) continue;
        a->unix_fd = parent_fds[i];
        a->win_handle = std_handles[i];
        HANDLE th = CreateThread(NULL, 0, pump_mode[i] == 1 ? input_pump : output_pump,
                                 a, 0, NULL);
        if (!th) {
            LocalFree(a);
            unix_close(parent_fds[i]);
            continue;
        }
        if (pump_mode[i] == 2) out_threads[i] = th;
        else CloseHandle(th); /* input pump may stay blocked; process exit stops it */
    }

    int status = 0;
    for (;;) {
        long r = unix_wait4(pid, &status, 0, NULL);
        if (r == -4) continue; /* EINTR */
        if (r < 0) {
            fail("unix shim: wait failed\n");
            return 127;
        }
        break;
    }

    for (int i = 1; i < 3; i++) {
        if (out_threads[i]) {
            WaitForSingleObject(out_threads[i], INFINITE);
            CloseHandle(out_threads[i]);
        }
    }

    if ((status & 0x7f) == 0) return (status >> 8) & 0xff;
    return 128 + (status & 0x7f);
}
