#!/bin/bash
# Fails if a text of the interface has no Spanish translation, an English
# plural is missing, or a text was left out of the translations.
set -euo pipefail
cd "$(dirname "$0")/.."
work="$(mktemp -d)"; trap 'rm -rf "$work"' EXIT
mkdir "$work/i18n"; cp -r qml Makefile "$work"; cp i18n/ozyp_en.ts i18n/ozyp_es.ts "$work/i18n"
make -s -C "$work" translations >/dev/null
fails=0
for l in en es; do
    if grep -B4 'type="unfinished"' "$work/i18n/ozyp_$l.ts"; then
        echo "FAIL  ozyp_$l.ts: texts to translate (above); run \"make translations\""; fails=1
    fi
done
if grep -nP '^[^/]*"[^"]*[áéíóúñ¿¡«]' qml/*.qml; then echo "FAIL  the texts in qml/ are English"; fails=1; fi
[ "$fails" = 0 ] && echo "Translations complete"
exit "$fails"
