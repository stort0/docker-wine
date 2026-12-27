; Helpers for running a Linux executable from a Windows PE process under Wine.
; Windows x64 ABI args: rcx, rdx, r8, r9.

.code

; Wine 12 uses PR_SET_SYSCALL_USER_DISPATCH on Linux and keeps a per-thread
; selector byte in the TEB at gs:[0x340] (1 blocks Linux syscalls from PE code,
; 0 allows them). Temporarily clear it around each raw Linux syscall helper.
syscall_linux MACRO
    mov byte ptr gs:[340h], 0
    syscall
    mov byte ptr gs:[340h], 1
ENDM

unix_fork PROC
    push rdi
    push rsi
    mov eax, 57
    syscall_linux
    pop rsi
    pop rdi
    ret
unix_fork ENDP

unix_execve PROC
    push rdi
    push rsi
    mov rdi, rcx
    mov rsi, rdx
    mov rdx, r8
    mov eax, 59
    syscall_linux
    pop rsi
    pop rdi
    ret
unix_execve ENDP

unix_wait4 PROC
    push rdi
    push rsi
    mov rdi, rcx
    mov rsi, rdx
    mov rdx, r8
    mov r10, r9
    mov eax, 61
    syscall_linux
    pop rsi
    pop rdi
    ret
unix_wait4 ENDP

unix_exit_group PROC
    mov rdi, rcx
    mov eax, 231
    syscall_linux
    ret
unix_exit_group ENDP

unix_dup2 PROC
    push rdi
    push rsi
    mov rdi, rcx
    mov rsi, rdx
    mov eax, 33
    syscall_linux
    pop rsi
    pop rdi
    ret
unix_dup2 ENDP

unix_close PROC
    push rdi
    push rsi
    mov rdi, rcx
    mov eax, 3
    syscall_linux
    pop rsi
    pop rdi
    ret
unix_close ENDP


unix_pipe PROC
    push rdi
    push rsi
    mov rdi, rcx
    mov eax, 22
    syscall_linux
    pop rsi
    pop rdi
    ret
unix_pipe ENDP

unix_read PROC
    push rdi
    push rsi
    mov rdi, rcx
    mov rsi, rdx
    mov rdx, r8
    mov eax, 0
    syscall_linux
    pop rsi
    pop rdi
    ret
unix_read ENDP

unix_write PROC
    push rdi
    push rsi
    mov rdi, rcx
    mov rsi, rdx
    mov rdx, r8
    mov eax, 1
    syscall_linux
    pop rsi
    pop rdi
    ret
unix_write ENDP

END
