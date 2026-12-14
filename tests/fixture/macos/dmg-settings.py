# A project's own dmgbuild settings, as package-dmg's settings input takes them: package-dmg
# passes app, version, and the project's defines.
import os.path

app = defines["app"]  # noqa: F821
files = [app]
symlinks = {"Applications": "/Applications"}
format = "UDZO"
window_rect = ((100, 100), (500, 300))
icon_size = 96
icon_locations = {os.path.basename(app): (120, 140), "Applications": (380, 140)}
# A define of the project's own, checked by the fixture's verification.
if defines.get("label"):  # noqa: F821
    files.append(defines["label"])  # noqa: F821
