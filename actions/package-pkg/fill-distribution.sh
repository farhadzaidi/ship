#!/bin/bash
# Fills the placeholders of a project's Distribution.xml: each value is XML-escaped and put
# in literally, so &, <, quotes, and backslashes in a title or path come through as written.
#
# Usage: fill-distribution.sh <template> <output>
# Env: PACKAGE_ID, VERSION, MINIMUM_SYSTEM_VERSION, HOST_ARCHITECTURES, COMPONENT, TITLE,
# INSTALL_LOCATION.
set -euo pipefail

[[ $# -eq 2 && -f "$1" ]] || { echo "::error::Usage: fill-distribution.sh <template> <output>"; exit 1; }

# awk's gsub treats & and \ in the replacement specially, so the replacing is done with
# index and substr instead.
awk '
    function xml(text) {
        gsub(/&/, "\\&amp;", text); gsub(/</, "\\&lt;", text); gsub(/>/, "\\&gt;", text)
        gsub(/"/, "\\&quot;", text); gsub(/'\''/, "\\&apos;", text)
        return text
    }
    function fill(line, placeholder, value,    out, at) {
        out = ""
        while ((at = index(line, placeholder)) > 0) {
            out = out substr(line, 1, at - 1) value
            line = substr(line, at + length(placeholder))
        }
        return out line
    }
    BEGIN {
        split("PACKAGE_ID VERSION MINIMUM_SYSTEM_VERSION HOST_ARCHITECTURES COMPONENT TITLE INSTALL_LOCATION", names, " ")
        for (i in names) values["@" names[i] "@"] = xml(ENVIRON[names[i]])
    }
    {
        for (placeholder in values) $0 = fill($0, placeholder, values[placeholder])
        print
    }' "$1" >"$2"
