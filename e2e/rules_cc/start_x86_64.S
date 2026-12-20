// Linux exit(0) without a C runtime.
.text
.globl _start
_start:
    xorl %edi, %edi
    movl $60, %eax
    syscall
.section .note.GNU-stack,"",@progbits
