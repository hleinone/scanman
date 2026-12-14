; Scanman's hooks into Tauri's NSIS installer.

; The finish page's "Run Scanman" starts the application with a plain Exec. Tauri's own way
; (nsis_tauri_utils::RunAsUser) asks Explorer to start it, so that an installer running as an
; administrator doesn't start the application as one; it left the installer "Not Responding"
; on Finish. Scanman installs for the current user only, so the installer is never elevated
; and Exec starts the application as that user. (The function is defined here, not at the
; top of this file, because MAINBINARYNAME is only defined after the hooks are included.)
!macro NSIS_HOOK_PREFINISHPAGE
  !undef MUI_FINISHPAGE_RUN_FUNCTION
  !define MUI_FINISHPAGE_RUN_FUNCTION ScanmanRunMainBinary
  Function ScanmanRunMainBinary
    Exec '"$INSTDIR\${MAINBINARYNAME}.exe"'
  FunctionEnd
!macroend
