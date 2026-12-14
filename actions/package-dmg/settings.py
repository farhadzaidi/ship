# ship's dmgbuild settings for a "drag to Applications" disk image: the app and a link to
# /Applications, side by side in a window with no toolbar or sidebar, over an optional
# background. package-dmg passes everything as dmgbuild defines (-D name=value):
#
#   app                     the .app (required)
#   background, icon        the window's background image and the volume's icon (optional)
#   window_size             the window's content size in points, WIDTHxHEIGHT; the 28-point
#                           title bar is added on top. Size the background to it.
#   icon_size, text_size    in points
#   app_position, applications_position   each icon's centre, X,Y in points
#   hide_extension          true hides ".app" under the app's icon
#   format, filesystem      dmgbuild's, UDZO and HFS+ by default
import os.path

defines = defines  # noqa: F821 (dmgbuild provides defines)


def pair(text, name):
    try:
        x, y = (int(round(float(part))) for part in text.replace("x", ",").split(","))
    except ValueError:
        raise ValueError(f"{name} is '{text}'; give two numbers, such as 640x360 or 170,165")
    return x, y


app = defines["app"]
app_name = os.path.basename(app)

format = defines.get("format") or "UDZO"
filesystem = defines.get("filesystem") or "HFS+"
files = [app]
symlinks = {"Applications": "/Applications"}

if defines.get("icon"):
    icon = defines["icon"]
if defines.get("background"):
    background = defines["background"]

width, height = pair(defines.get("window_size") or "640x360", "window-size")
window_rect = ((200, 120), (width, height + 28))
default_view = "icon-view"
show_toolbar = False
show_sidebar = False
show_status_bar = False
show_tab_view = False
show_pathbar = False

icon_size = int(defines.get("icon_size") or 128)
text_size = int(defines.get("text_size") or 13)
icon_locations = {
    app_name: pair(defines.get("app_position") or f"{width * 0.265},{height * 0.46}", "app-position"),
    "Applications": pair(defines.get("applications_position") or f"{width * 0.735},{height * 0.46}",
                         "applications-position"),
}
if (defines.get("hide_extension") or "false").lower() == "true":
    hide_extensions = [app_name]
