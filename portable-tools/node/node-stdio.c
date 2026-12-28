#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <stdio.h>
#include <stdlib.h>
#include <wchar.h>

typedef struct {
    HANDLE src;
    HANDLE dst;
} Relay;

static DWORD WINAPI relay_thread(LPVOID param)
{
    Relay *relay = (Relay *)param;
    char buf[65536];
    DWORD count, written, offset;

    while (ReadFile(relay->src, buf, sizeof(buf), &count, NULL) && count > 0) {
        offset = 0;
        while (offset < count) {
            if (!WriteFile(relay->dst, buf + offset, count - offset, &written, NULL) ||
                written == 0) {
                CloseHandle(relay->src);
                CloseHandle(relay->dst);
                free(relay);
                return 0;
            }
            offset += written;
        }
    }

    CloseHandle(relay->src);
    CloseHandle(relay->dst);
    free(relay);
    return 0;
}

static BOOL start_relay(HANDLE src, HANDLE dst, HANDLE *thread_handle)
{
    Relay *relay = (Relay *)malloc(sizeof(*relay));
    HANDLE thread;

    if (!relay) {
        CloseHandle(src);
        CloseHandle(dst);
        return FALSE;
    }
    relay->src = src;
    relay->dst = dst;
    thread = CreateThread(NULL, 0, relay_thread, relay, 0, NULL);
    if (!thread) {
        free(relay);
        CloseHandle(src);
        CloseHandle(dst);
        return FALSE;
    }
    if (thread_handle)
        *thread_handle = thread;
    else
        CloseHandle(thread);
    return TRUE;
}

static BOOL is_console(HANDLE handle)
{
    DWORD mode;

    return handle && handle != INVALID_HANDLE_VALUE && GetConsoleMode(handle, &mode);
}

static HANDLE duplicate_inheritable(HANDLE handle)
{
    HANDLE duplicate = NULL;

    if (!handle || handle == INVALID_HANDLE_VALUE)
        return handle;
    if (!DuplicateHandle(GetCurrentProcess(), handle, GetCurrentProcess(),
                         &duplicate, 0, TRUE, DUPLICATE_SAME_ACCESS))
        return handle;
    return duplicate;
}

static BOOL make_pipe(HANDLE *read_end, HANDLE *write_end, BOOL child_reads)
{
    SECURITY_ATTRIBUTES sa = { sizeof(sa), NULL, TRUE };

    if (!CreatePipe(read_end, write_end, &sa, 0))
        return FALSE;
    if (child_reads)
        SetHandleInformation(*write_end, HANDLE_FLAG_INHERIT, 0);
    else
        SetHandleInformation(*read_end, HANDLE_FLAG_INHERIT, 0);
    return TRUE;
}

int wmain(void)
{
    HANDLE parent_in = GetStdHandle(STD_INPUT_HANDLE);
    HANDLE parent_out = GetStdHandle(STD_OUTPUT_HANDLE);
    HANDLE parent_err = GetStdHandle(STD_ERROR_HANDLE);
    HANDLE child_in_read = NULL, child_in_write = NULL;
    HANDLE child_out_read = NULL, child_out_write = NULL;
    HANDLE child_err_read = NULL, child_err_write = NULL;
    HANDLE std_in = parent_in, std_out = parent_out, std_err = parent_err;
    HANDLE close_after_start[3] = { NULL, NULL, NULL };
    int close_count = 0;
    int wrap_in = 0, wrap_out = 0, wrap_err = 0;
    wchar_t module[32768];
    wchar_t real_exe[32768];
    wchar_t *slash, *child_cmd;
    const wchar_t *rest;
    size_t need;
    HANDLE stdout_thread = NULL, stderr_thread = NULL;
    DWORD len, exit_code = 1;
    STARTUPINFOW si;
    PROCESS_INFORMATION pi;

    len = GetModuleFileNameW(NULL, module, (DWORD)(sizeof(module) / sizeof(module[0])));
    if (len == 0 || len >= sizeof(module) / sizeof(module[0])) {
        fputs("node-stdio: cannot locate launcher\n", stderr);
        return 1;
    }
    slash = wcsrchr(module, L'\\');
    if (!slash)
        slash = wcsrchr(module, L'/');
    if (!slash) {
        fputs("node-stdio: cannot locate launcher directory\n", stderr);
        return 1;
    }
    *(slash + 1) = L'\0';
    if (swprintf(real_exe, sizeof(real_exe) / sizeof(real_exe[0]),
                 L"%lsnode-real.exe", module) < 0) {
        fputs("node-stdio: real executable path is too long\n", stderr);
        return 1;
    }

    rest = GetCommandLineW();
    if (*rest == L'"') {
        rest++;
        while (*rest && *rest != L'"')
            rest++;
        if (*rest == L'"')
            rest++;
    } else {
        while (*rest && *rest != L' ' && *rest != L'\t')
            rest++;
    }
    while (*rest == L' ' || *rest == L'\t')
        rest++;
    need = wcslen(real_exe) + wcslen(rest) + 8;
    child_cmd = (wchar_t *)malloc(need * sizeof(wchar_t));
    if (!child_cmd) {
        fputs("node-stdio: out of memory\n", stderr);
        return 1;
    }
    swprintf(child_cmd, need, L"\"%ls\" %ls", real_exe, rest);

    if (!is_console(parent_in) && parent_in && parent_in != INVALID_HANDLE_VALUE) {
        if (make_pipe(&child_in_read, &child_in_write, TRUE)) {
            std_in = child_in_read;
            wrap_in = 1;
        }
    }
    if (!is_console(parent_out) && parent_out && parent_out != INVALID_HANDLE_VALUE) {
        if (make_pipe(&child_out_read, &child_out_write, FALSE)) {
            std_out = child_out_write;
            wrap_out = 1;
        }
    }
    if (!is_console(parent_err) && parent_err && parent_err != INVALID_HANDLE_VALUE) {
        if (make_pipe(&child_err_read, &child_err_write, FALSE)) {
            std_err = child_err_write;
            wrap_err = 1;
        }
    }

    if (!wrap_in && std_in && std_in != INVALID_HANDLE_VALUE) {
        HANDLE dup = duplicate_inheritable(std_in);
        if (dup != std_in)
            close_after_start[close_count++] = dup;
        std_in = dup;
    }
    if (!wrap_out && std_out && std_out != INVALID_HANDLE_VALUE) {
        HANDLE dup = duplicate_inheritable(std_out);
        if (dup != std_out)
            close_after_start[close_count++] = dup;
        std_out = dup;
    }
    if (!wrap_err && std_err && std_err != INVALID_HANDLE_VALUE) {
        HANDLE dup = duplicate_inheritable(std_err);
        if (dup != std_err)
            close_after_start[close_count++] = dup;
        std_err = dup;
    }

    ZeroMemory(&si, sizeof(si));
    si.cb = sizeof(si);
    si.dwFlags = STARTF_USESTDHANDLES;
    si.hStdInput = std_in;
    si.hStdOutput = std_out;
    si.hStdError = std_err;
    ZeroMemory(&pi, sizeof(pi));

    if (!CreateProcessW(real_exe, child_cmd, NULL, NULL, TRUE, 0, NULL, NULL,
                        &si, &pi)) {
        fprintf(stderr, "node-stdio: failed to start node (error %lu)\n",
                (unsigned long)GetLastError());
        free(child_cmd);
        return 1;
    }
    free(child_cmd);

    while (close_count > 0)
        CloseHandle(close_after_start[--close_count]);
    if (wrap_in) {
        CloseHandle(child_in_read);
        start_relay(parent_in, child_in_write, NULL);
    }
    if (wrap_out) {
        CloseHandle(child_out_write);
        start_relay(child_out_read, parent_out, &stdout_thread);
    }
    if (wrap_err) {
        CloseHandle(child_err_write);
        start_relay(child_err_read, parent_err, &stderr_thread);
    }

    WaitForSingleObject(pi.hProcess, INFINITE);
    GetExitCodeProcess(pi.hProcess, &exit_code);
    CloseHandle(pi.hThread);
    CloseHandle(pi.hProcess);

    if (stdout_thread) {
        WaitForSingleObject(stdout_thread, INFINITE);
        CloseHandle(stdout_thread);
    }
    if (stderr_thread) {
        WaitForSingleObject(stderr_thread, INFINITE);
        CloseHandle(stderr_thread);
    }
    ExitProcess(exit_code);
}
