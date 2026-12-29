Unicode true
!include "MUI2.nsh"
!include "LogicLib.nsh"
!define PRODUCT_NAME "Academiyat"
!define PRODUCT_VERSION "1.0.0"
Name "${PRODUCT_NAME} ${PRODUCT_VERSION}"
Caption "${PRODUCT_NAME} - Windows Setup"
OutFile "output\Academiyat-Setup-Windows-x64.exe"
InstallDir "$PROGRAMFILES64\Academiyat Installer"
RequestExecutionLevel admin
SetCompressor /SOLID lzma
ShowInstDetails show
ShowUnInstDetails show
!define MUI_ABORTWARNING
!define MUI_WELCOMEPAGE_TITLE "Welcome to Academiyat"
!define MUI_WELCOMEPAGE_TEXT "This installer deploys the Academiyat Windows and Web clients, the .NET API, PostgreSQL data service, and curriculum files. It also checks WSL 2 and installs Docker Desktop when needed. An Internet connection is required for runtime downloads."
!define MUI_FINISHPAGE_TITLE "Academiyat setup"
!define MUI_FINISHPAGE_TEXT "The application setup wizard has finished. If Windows requested a restart, restart first and then choose Academiyat - Complete Setup from the Start menu."
!insertmacro MUI_PAGE_WELCOME
!insertmacro MUI_PAGE_DIRECTORY
!insertmacro MUI_PAGE_INSTFILES
!insertmacro MUI_PAGE_FINISH
!insertmacro MUI_LANGUAGE "English"

Section "Install Academiyat" SEC_MAIN
  SetOutPath "$INSTDIR"
  File "academiyat-local-windows-web-stack.zip"
  File "setup-local.ps1"
  WriteUninstaller "$INSTDIR\Uninstall.exe"
  DetailPrint "Extracting the Academiyat payload and preparing dependencies..."
  ExecWait '"$SYSDIR\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File "$INSTDIR\setup-local.ps1" -PayloadPath "$INSTDIR\academiyat-local-windows-web-stack.zip"' $0
  ${If} $0 == 3010
    MessageBox MB_ICONINFORMATION|MB_OK "Windows features or Docker Desktop require a restart. Restart Windows, then run Academiyat - Complete Setup from the Start menu."
  ${ElseIf} $0 != 0
    MessageBox MB_ICONEXCLAMATION|MB_OK "Automatic setup did not finish (exit code $0). Diagnostic details were saved to %ProgramData%\\Academiyat\\setup.log. Open this log to identify the exact failed step, then run Academiyat - Complete Setup again."
  ${EndIf}
  CreateDirectory "$SMPROGRAMS\Academiyat"
  CreateShortCut "$SMPROGRAMS\Academiyat\Academiyat for Windows.lnk" "$COMMONPROGRAMDATA\Academiyat\windows\academiyat_app.exe"
  CreateShortCut "$SMPROGRAMS\Academiyat\Academiyat Web.lnk" "$SYSDIR\cmd.exe" '/c start "" "http://localhost:8081"'
  CreateShortCut "$SMPROGRAMS\Academiyat\Academiyat - Complete Setup.lnk" "$SYSDIR\WindowsPowerShell\v1.0\powershell.exe" '-NoProfile -ExecutionPolicy Bypass -File "$COMMONPROGRAMDATA\Academiyat\setup-local.ps1"'
  CreateShortCut "$SMPROGRAMS\Academiyat\Remove setup wrapper.lnk" "$INSTDIR\Uninstall.exe"
SectionEnd

Section "Uninstall"
  Delete "$SMPROGRAMS\Academiyat\Academiyat for Windows.lnk"
  Delete "$SMPROGRAMS\Academiyat\Academiyat Web.lnk"
  Delete "$SMPROGRAMS\Academiyat\Remove setup wrapper.lnk"
  ; Keep the application, its repair shortcut and user data in ProgramData.
  Delete "$INSTDIR\academiyat-local-windows-web-stack.zip"
  Delete "$INSTDIR\setup-local.ps1"
  Delete "$INSTDIR\Uninstall.exe"
  RMDir "$INSTDIR"
  ; Deliberately preserve %ProgramData%\Academiyat and Docker volumes: uninstalling
  ; the setup wrapper never destroys the user's database, uploaded media, or courses.
SectionEnd
