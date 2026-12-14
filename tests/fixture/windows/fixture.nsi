; The fixture's setup program, as a project keeps one. package-nsis defines VERSION, VERSION_NUMBERS, ARCH,
; and OUTFILE; the release workflow's matrix entry defines BINDIR. A per-user install into
; %LOCALAPPDATA%\Programs\ShipFixtureSetup.
Unicode true
RequestExecutionLevel user
SetCompressor /SOLID lzma
!include "MUI2.nsh"

Name "Ship Fixture"
OutFile "${OUTFILE}"
InstallDir "$LOCALAPPDATA\Programs\ShipFixtureSetup"
BrandingText "Ship Fixture ${VERSION} (${ARCH})"
VIProductVersion "${VERSION_NUMBERS}.0"
VIAddVersionKey "ProductName" "Ship Fixture"
VIAddVersionKey "ProductVersion" "${VERSION}"
VIAddVersionKey "FileVersion" "${VERSION}"
VIAddVersionKey "FileDescription" "Ship Fixture setup"

!insertmacro MUI_PAGE_INSTFILES
!insertmacro MUI_LANGUAGE "English"

Section "Fixture"
    SetOutPath "$INSTDIR"
    File "${BINDIR}\ship-fixture.exe"
    WriteUninstaller "$INSTDIR\uninstall.exe"
SectionEnd

Section "Uninstall"
    Delete "$INSTDIR\ship-fixture.exe"
    Delete "$INSTDIR\uninstall.exe"
    RMDir "$INSTDIR"
SectionEnd
