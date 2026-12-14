# Phase 8: Download site (optional)

Ask first: does the user want one? A domain or the free `owner.github.io/app` address? Brand
colors, font, and what the hero should show. The kind of app shapes the page; see
[by kind of app](#by-kind-of-app) before proposing anything.

## Hosting: GitHub Pages

Free, no domain needed. Turn it on once, set to deploy from Actions:

```sh
gh api -X POST repos/owner/app/pages -f build_type=workflow
```

The site lives in `site/`. The caller workflow (`$SHIP_ROOT/templates/workflows/pages.yml`)
runs on pushes to the default branch that touch `site/**`, and on demand:

```yaml
jobs:
  pages:
    uses: {{SHIP_REPO}}/.github/workflows/pages.yml@{{SHIP_SHA}} # {{SHIP_VERSION}}
    permissions: { contents: read, pages: write, id-token: write }
    with:
      path: site
```

The page finds the latest release by itself, so a release needs no site change.

Once the user wants one, its address is the app's homepage everywhere from the start,
not only once it's live: the repository's website in its
[About box](repo-files.md#the-repositorys-about-box), and `{{HOMEPAGE}}` in the Homebrew
template, the Linux packages, and the Windows installer. Files filled in before the site
was planned still name the repository: search the packaging files and templates for its
URL and switch each homepage before the first release. The README's install section leads
with it too ([docs.md](docs.md#readme-for-users)).

## Template

`$SHIP_ROOT/templates/site/` is a starting point. Its placeholders are listed at the top of
`index.html`. Layout:

- **Header**: icon + name; links to Releases and source.
- **Hero**: name, one-line tagline, the download card, and a themed visual on the other
  side (replace the placeholder with something that shows what the app does; animated is
  fine if it respects `prefers-reduced-motion` and pauses off screen).
- **Download card**: tabs for macOS / Windows / Linux, preselected from the visitor's OS
  (and architecture where the browser reveals it, such as Windows on Arm). Every tab
  follows one pattern, so they read alike (a command-line tool's card leads with its
  install command instead; see [by kind of app](#by-kind-of-app)):
  - **One main button** for the recommended file, with a line under its label saying what
    it's for (`Universal · macOS 14+`), then a few secondary buttons for the other files.
  - **Labelled command blocks** with copy buttons for what's specific to that platform
    (Homebrew on macOS), and **at most one short note** (the Accessibility step, the
    SmartScreen step for unsigned Windows builds).
  - **Several equal formats, one button.** Where no file is the obvious one, as Linux's
    .deb, .rpm, and .tar.gz, don't stack equal buttons: a small switch picks the kind, the
    main button follows it, and a "Then install it" block gives the command for that file
    (`sudo apt install ~/Downloads/<file>`), its name filled in from the release. Start the
    switch from what the browser reveals (Fedora's and Ubuntu's Firefox name the
    distribution), else the most common kind.
  - **What every tab shares, shown once.** An install script that's the same everywhere
    goes below the panels, set off by a rule ("Or install in one line"), with a small label
    for the shell it's in; switching tabs changes only the command's spelling (PowerShell
    on Windows), not the section.
  - Commands keep one size and style throughout, and a long one scrolls sideways inside
    its block; nothing pushes past the card.
  - **Keep it simple**: few labels and notes, quiet secondary links, no boxes inside boxes.
- **Minimal text.** A small features row at most. **No version number** on the page.
- **Links** start at `releases/latest` and are replaced from the GitHub API
  (`/repos/owner/app/releases/latest`), matching asset names by pattern. Any file not found,
  or no network, keeps the releases-page link.
- Self-hosted fonts (no third-party requests), light and dark themes from CSS variables.

## The icon

Every program gets one, a command-line tool too: it shows in the README's header, the
page's header, the favicon, and the repository's pages. Offer several options, each
rendered from 16 to 512 px on light and dark, in a mock README header and a browser tab,
and let the user pick.

## Design process

Every app is different: start from this process and the user's answers, not from another
project's page.

**The visual level fits the kind of app.** The page looks like what it offers: a visual
app can carry a richer page, a tool people use as text reads best as text. Decoration
earns its place by showing something; within that, the user's brand and taste decide.

1. **Offer several directions before building**: two or three distinct takes on layout,
   tone, and what the hero shows, suited to the kind of app (below), each a quick sketch
   or rough mockup. Let the user pick or mix.
2. **Mock up the chosen one** from the template with the project's name and real file
   names, in a scratch folder, not `site/`. **Offer several palettes** rather than one
   guessed color: a set of CSS custom properties per palette, light and dark, with a live
   switcher on the mockup.
3. **Look at it before showing it**: screenshot the download card in a headless browser
   (Playwright's container works) for each tab, at desktop and phone widths, with the
   GitHub API answered by a fake release so the file names and links fill in. Read the
   screenshots, fix what's off, and only then open it for the user and collect feedback.
   An agent in a sandbox may be unable to start a browser; then whoever runs the agents
   takes the screenshots.
4. Revise in rounds until the user approves. Small changes per round.
5. Only then commit `site/` and the pages workflow; the user pushes.

Check: tabs work by keyboard, copy buttons work, links resolve against a real release, the
page works at phone width with no sideways scroll, and a one-line install command doesn't
wrap.

## By kind of app

Short carve-outs from the rules above; most apps fit one, some mix both.

- **A desktop app**: the hero shows the app itself, a screenshot of the main screen or a
  short demo (from the screenshots script, [docs.md](docs.md#readme-for-users)), and a
  small features row may follow.
- **A command-line tool**: a calmer, text-led page, so it doesn't read as a desktop app's.
  Directions to offer suit a terminal tool (terminal-first, docs-style, status-first).
  - **The download card leads with the install command**, per tab: the shell one-liner
    (PowerShell on Windows) as the main action, the package manager second (Homebrew on
    macOS), then the archives as full-size secondary buttons, one per architecture. No
    file button as the main action, and no small text links.
  - **The graphic is the main command's real output**, in the program's exact format, with
    realistic data (several items in different states), fitted without clipping.
  - **A command reference** lives on the site, generated from the program's own help with
    a test that fails when they differ, so it can't drift; the README's Quick start links
    to it. A small tool lists every command on the home page, grouped, with its syntax and
    a few words; a larger one gets a page or pages of its own.
