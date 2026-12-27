; Scanman's hooks into Tauri's NSIS installer.

; The finish page's "Run Scanman" hands the start to a new Explorer process and returns at
; once. Starting scanman.exe from the installer itself (Tauri's nsis_tauri_utils::RunAsUser,
; or Exec) blocks the installer's window until Windows has let the program start, which the
; first time includes the virus scanner going through the whole 60 MB program, so the
; installer showed "Not Responding" on Finish. Scanman installs for the current user only, so
; the installer isn't elevated and Explorer starts it as that user. (The function is defined
; here, not at the top of this file, because MAINBINARYNAME is only defined after the hooks
; are included.)
!macro NSIS_HOOK_PREFINISHPAGE
  !undef MUI_FINISHPAGE_RUN_FUNCTION
  !define MUI_FINISHPAGE_RUN_FUNCTION ScanmanRunMainBinary
  Function ScanmanRunMainBinary
    Exec '"$WINDIR\explorer.exe" "$INSTDIR\${MAINBINARYNAME}.exe"'
  FunctionEnd
!macroend

; An update from inside Scanman (src/updates.rs) runs this installer with only a progress bar
; and /LAUNCH (tauri.windows.conf.json): the new version is started the same way, through
; Explorer, not with Tauri's /R, which would start it with RunAsUser and block.
!macro NSIS_HOOK_POSTINSTALL
  Push $0
  ClearErrors
  ${GetOptions} $CMDLINE "/LAUNCH" $0
  ${IfNot} ${Errors}
    Exec '"$WINDIR\explorer.exe" "$INSTDIR\${MAINBINARYNAME}.exe"'
  ${EndIf}
  ClearErrors
  Pop $0
!macroend
