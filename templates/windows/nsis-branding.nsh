; Branding and a short page set for an NSIS 3 (Modern UI 2) setup program. Include it near
; the top of the project's .nsi, before any page. ROOT is the repository: in the release
; matrix, nsis.defines {"ROOT": "${GITHUB_WORKSPACE}"}. ship's package-nsis also defines
; VERSION, VERSION_NUMBERS, ARCH, and OUTFILE (use OutFile "${OUTFILE}"). VIProductVersion
; takes numbers only, so use VIProductVersion "${VERSION_NUMBERS}.0", which a pre-release
; such as 1.2.0-rc.1 leaves as 1.2.0.0.
;
;   !include "MUI2.nsh"
;   !include "packaging\windows\nsis-branding.nsh"
;
; Bitmaps (24-bit BMP):
;   welcome.bmp  164x314, the left side of the welcome and finish pages
;   header.bmp   150x57,  the top right of inner pages
; The icon is the app's .ico, for the setup program, the uninstaller, and Settings > Apps.
;
; Pages: welcome, progress, finish (with "Open {{APP_NAME}}"). No license, directory, or
; components page: a per-user install into %LOCALAPPDATA%\Programs\{{APP_NAME}} needs no
; choices. Fill {{APP_NAME}} and {{APP_EXE}}.

!define MUI_ICON "${ROOT}\assets\icon\app.ico"
!define MUI_UNICON "${ROOT}\assets\icon\app.ico"

!define MUI_WELCOMEFINISHPAGE_BITMAP "${ROOT}\packaging\windows\welcome.bmp"
!define MUI_UNWELCOMEFINISHPAGE_BITMAP "${ROOT}\packaging\windows\welcome.bmp"
!define MUI_HEADERIMAGE
!define MUI_HEADERIMAGE_RIGHT
!define MUI_HEADERIMAGE_BITMAP "${ROOT}\packaging\windows\header.bmp"
!define MUI_HEADERIMAGE_UNBITMAP "${ROOT}\packaging\windows\header.bmp"

!define MUI_WELCOMEPAGE_TITLE "{{APP_NAME}}"
!define MUI_WELCOMEPAGE_TEXT "This installs {{APP_NAME}} for you. It needs no administrator rights."
!define MUI_FINISHPAGE_TITLE "{{APP_NAME}} is installed"
!define MUI_FINISHPAGE_TEXT "Open it from the Start menu, or now:"
!define MUI_FINISHPAGE_RUN "$INSTDIR\{{APP_EXE}}"
!define MUI_FINISHPAGE_RUN_TEXT "Open {{APP_NAME}}"
!define MUI_FINISHPAGE_NOREBOOTSUPPORT

!insertmacro MUI_PAGE_WELCOME
!insertmacro MUI_PAGE_INSTFILES
!insertmacro MUI_PAGE_FINISH
!insertmacro MUI_UNPAGE_CONFIRM
!insertmacro MUI_UNPAGE_INSTFILES
!insertmacro MUI_LANGUAGE "English"
