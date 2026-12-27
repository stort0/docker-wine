#include <windows.h>

typedef struct _MY_IO_STATUS_BLOCK {
    union { LONG Status; PVOID Pointer; };
    ULONG_PTR Information;
} MY_IO_STATUS_BLOCK;
typedef struct _MY_UNICODE_STRING {
    USHORT Length;
    USHORT MaximumLength;
    PWSTR Buffer;
} MY_UNICODE_STRING;
typedef struct _MY_OBJECT_ATTRIBUTES {
    ULONG Length;
    HANDLE RootDirectory;
    MY_UNICODE_STRING *ObjectName;
    ULONG Attributes;
    PVOID SecurityDescriptor;
    PVOID SecurityQualityOfService;
} MY_OBJECT_ATTRIBUTES;

__declspec(dllimport) LONG NTAPI NtLockFile(HANDLE, HANDLE, PVOID, PVOID, MY_IO_STATUS_BLOCK *,
    LARGE_INTEGER *, LARGE_INTEGER *, ULONG *, BOOLEAN, BOOLEAN);
__declspec(dllimport) LONG NTAPI NtUnlockFile(HANDLE, MY_IO_STATUS_BLOCK *, LARGE_INTEGER *,
    LARGE_INTEGER *, ULONG *);
__declspec(dllimport) LONG NTAPI NtQueryAttributesFile(MY_OBJECT_ATTRIBUTES *, PVOID);
__declspec(dllimport) LONG NTAPI NtOpenFile(HANDLE *, ULONG, MY_OBJECT_ATTRIBUTES *,
    MY_IO_STATUS_BLOCK *, ULONG, ULONG);
__declspec(dllimport) LONG NTAPI NtClose(HANDLE);

#define MY_STATUS_FILE_IS_A_DIRECTORY 0xC00000BAL
#define MY_FILE_READ_ATTRIBUTES 0x80UL
#define MY_SYNCHRONIZE 0x00100000UL
#define MY_FILE_SHARE_ALL 0x7UL
#define MY_FILE_SYNCHRONOUS_IO_NONALERT 0x20UL
#define MY_FILE_DIRECTORY_FILE 0x1UL

__declspec(dllexport) LONG NTAPI zighk_NtLockFile(HANDLE file, HANDLE event, PVOID apc,
    PVOID apc_ctx, MY_IO_STATUS_BLOCK *iosb, LARGE_INTEGER *offset, LARGE_INTEGER *count,
    ULONG *key, BOOLEAN fail_immediately, BOOLEAN exclusive)
{
    LONG status = NtLockFile(file, event, apc, apc_ctx, NULL, offset, count, NULL,
                             fail_immediately, exclusive);
    if (status == (LONG)0xC0000054L) /* STATUS_FILE_LOCK_CONFLICT */
        status = (LONG)0xC0000055L;    /* STATUS_LOCK_NOT_GRANTED */
    if (iosb) {
        iosb->Status = status;
        iosb->Information = 0;
    }
    return status;
}

__declspec(dllexport) LONG NTAPI zighk_NtUnlockFile(HANDLE file, MY_IO_STATUS_BLOCK *iosb,
    LARGE_INTEGER *offset, LARGE_INTEGER *count, ULONG key)
{
    (void)key;
    return NtUnlockFile(file, iosb, offset, count, NULL);
}

__declspec(dllexport) LONG NTAPI zighk_NtQueryAttributesFile(MY_OBJECT_ATTRIBUTES *attr, PVOID info)
{
    HANDLE handle;
    MY_IO_STATUS_BLOCK iosb;
    LONG status;
    if (!attr) return NtQueryAttributesFile(attr, info);
    /* Wine's NtQueryAttributesFile resolves RootDirectory-relative paths relative
       to the process cwd. NtOpenFile goes through the full path lookup and works. */
    status = NtOpenFile(&handle, MY_FILE_READ_ATTRIBUTES | MY_SYNCHRONIZE, attr, &iosb,
                        MY_FILE_SHARE_ALL, MY_FILE_SYNCHRONOUS_IO_NONALERT);
    if (status == MY_STATUS_FILE_IS_A_DIRECTORY) {
        status = NtOpenFile(&handle, MY_FILE_READ_ATTRIBUTES | MY_SYNCHRONIZE, attr, &iosb,
                            MY_FILE_SHARE_ALL,
                            MY_FILE_SYNCHRONOUS_IO_NONALERT | MY_FILE_DIRECTORY_FILE);
    }
    if (status == 0) NtClose(handle);
    return status;
}

BOOL WINAPI DllMain(HINSTANCE h, DWORD reason, LPVOID reserved)
{
    (void)h; (void)reason; (void)reserved;
    return TRUE;
}
