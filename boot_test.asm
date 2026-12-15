; py65 harness of the start screen's report logic (run_boot_test.py): boot.asm without the
; hardware part. The speed measurement itself can only be tried on the machine.
TEST    = 1
TURBO   = $8f
        * = $c000
entry   jsr boot_report
done    nop
        .include "boot.asm"
