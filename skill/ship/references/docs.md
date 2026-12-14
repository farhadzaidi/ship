# Phase 9: Docs (optional)

Documentation people read before and after installing: the README for users, CONTRIBUTING
for developers, and `docs/` only when the project needs more. Ask whether the user wants
this phase. Default: yes when the README predates the release plan (its install steps and
file names are likely wrong); a light check when it's already current. Everything here is
guidance; the user's taste and the project's existing docs win.

## Plan, preview, then write

1. **Read what exists**, and the decisions so far (channels, file names, install commands).
2. **Propose a plan**: the outline of each file, what moves where, which screenshots or
   demo are needed. Get an OK before writing.
3. **Show a rendered preview** before committing, as GitHub will show it. Render through
   GitHub's Markdown API with GitHub's stylesheet and open the result locally (a scratch
   folder the repository ignores; the API sends the text to GitHub, as a push would):

   ```sh
   preview="$(git rev-parse --show-toplevel)/.preview"   # add it to .gitignore
   mkdir -p "$preview"
   {
     printf '<!doctype html><meta charset="utf-8"><base href="file://%s/">' "$(git rev-parse --show-toplevel)"
     printf '<link rel="stylesheet" href="https://cdn.jsdelivr.net/npm/github-markdown-css/github-markdown.min.css">'
     printf '<article class="markdown-body" style="max-width:880px;margin:2rem auto">'
     gh api -X POST /markdown -f mode=markdown -F text=@README.md
     printf '</article>'
   } >"$preview/README.html"
   open "$preview/README.html"        # xdg-open on Linux, start on Windows
   ```

   The `<base>` makes relative image paths resolve against the checkout. Use
   `mode=markdown`, as GitHub renders a file; `gfm` is comment mode, which turns every line
   break into a hard break, so a hard-wrapped README looks cut short. The API's HTML has
   no heading anchors, so links to `#a-section` don't jump in the preview, though they do on
   GitHub. Revise in small rounds until the user is happy.

## README: for users

Compact and at a glance: within a screen or two, someone knows what the app is, has seen
it, and knows where to get it. The README isn't the install manual. When there's a download
page, that's where people install, and the README points to it instead of repeating it.

Most projects land on roughly this shape. Adapt it to the kind of app (below): drop what
doesn't apply, and let the user's taste win.

1. **Header**: the icon ([a CLI gets one too](site.md#the-icon)), the name, a one-line
   tagline, then one row of distinct links (Install, which jumps to the install section,
   docs, report a bug). At most a couple of badges, only ones a user cares about (latest
   release, license). Name a thing one way throughout: the header link and the section it
   opens share a name.
2. **The main thing, shown**: a short, realistic demo animation (a few seconds, the core
   action, no captions drawn over it) or one screenshot, right under the header.
3. **What it does**: a sentence or two, then five to seven one-line bullets naming what it
   can do. Nobody reads a features essay; fold pitch lines ("works everywhere") into the
   list rather than a second one.
4. **Screenshots** of the main screens, each with a short caption and a rule between them
   so they don't run together. They need no heading of their own.
5. **Install**: where to get it and how to update. With a download page, lead with it
   ("picks the right file for your computer") and the releases page, and don't repeat the
   commands and requirements it carries. Without one, the install commands go here, each in
   a code block. Either way, an app that needs setup on some systems (a permission to
   grant, Gatekeeper or SmartScreen, a desktop's quirks) gets a small "notes for your
   system" heading and a collapsed `<details>` block per platform, one topic per bullet,
   ending with a link to that platform's docs.
6. **A reference people come back to**, if the app has one (shortcuts, commands): compact
   tables.
7. **Uninstall**: the program's own command (or in-app button) when it has one, since it
   removes the program however it was installed; otherwise the uninstall one-liners. Then
   one sentence on what it removes and keeps, and the flag that deletes the rest. Never a
   list of install methods.
8. **Contributing**, **Privacy**, and **License** as sections of their own, a sentence or
   two each with its link (`CONTRIBUTING.md`, `PRIVACY.md`, `LICENSE`), not a footer line
   of links.

Throughout: short bullets, one idea each; tables centered with `<div align="center">`
around them; leave out what the app itself tells people once it's open; link to deeper
docs rather than repeating them. No placeholders ("coming to the website"): link to what
exists, or leave it out.

**By kind of app**, short carve-outs from the shape above:

- **A desktop app** keeps the demo or screenshot and the screenshots; its reference is
  usually keyboard shortcuts.
- **A command-line tool** has no screenshot or demo. After Install, a **Quick start**: the
  main commands, each a short code block with a few words. It ships with a command
  reference, which lives on the site ([site.md](site.md#by-kind-of-app)): the README links
  to it rather than repeating it or pasting `--help`. With no site, the reference is the
  README's compact tables (item 6), or a `docs/` page for a larger tool.

**Screenshots and demos come from a script** in the repository (for example a
`tools/screenshots` script that launches the app with fixed sample data, captures, and
crops), so they're regenerated when the UI changes instead of going stale. Run it headless
or in a VM where it would otherwise take over the user's screen.

## CONTRIBUTING.md: for developers

Human-readable steps, each command in a code block:

- **Setup**: prerequisites with versions, how to get them, how to clone.
- **Build** and **run** locally.
- **Test**: the one command that runs what CI runs, and how to run a single test.
- **Release**: how a release is made (the release workflow, dry run first), who may run it.
- How to propose a change: branches, commit style, the CLA if there is one.

`$SHIP_ROOT/templates/repo/CONTRIBUTING.md` is a skeleton.

## docs/: only when the architecture warrants it

Many projects need none. When the project has real moving parts (several processes,
platform back ends, a plugin API), a few pages help:

- **Each page says who it's for first** (a user, a contributor, someone porting it).
- **Ideas before identifiers**: explain the design in words before naming types and files.
- **Diagrams as Mermaid** blocks, which GitHub renders, not ASCII art.
- **Commands in code blocks**, as everywhere.
- **Fewer, focused pages** over many thin ones; link between them and from the README.
