# A project's own dmgbuild settings, for a disk image that ship's built-in layout (the
# release matrix's dmg fields: window-size, app-position, background, icon, ...) doesn't
# cover. Give it as dmg.settings; ship runs dmgbuild with -D app=<the .app>, -D version, and
# -D background and -D icon when set, plus dmg.defines, then signs and notarizes the image.
# Most projects need no settings file of their own.
#
# The window: the app on the left, an Applications link on the right, over a background
# image with an arrow between them. The background is 660x400 points; give a 2x file as
# background@2x.png beside it (dmgbuild combines them), or a .tiff holding both.
import os.path

app = defines.get("app", "{{APP_NAME}}.app")  # noqa: F821 (dmgbuild provides defines)
app_name = os.path.basename(app)

format = "UDZO"
filesystem = "HFS+"
files = [app]
symlinks = {"Applications": "/Applications"}

# Delete this line to use a plain white window.
background = defines.get("background", "background.png")  # noqa: F821

window_rect = ((200, 120), (660, 400))
icon_size = 128
text_size = 13
icon_locations = {
    app_name: (165, 200),
    "Applications": (495, 200),
}

show_status_bar = False
show_tab_view = False
show_toolbar = False
show_pathbar = False
show_sidebar = False
default_view = "icon-view"
hide_extensions = [app_name]
