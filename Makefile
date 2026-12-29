# Build and install ozyp.
#   make && sudo make install
PREFIX ?= /usr
LIBEXECDIR ?= $(PREFIX)/libexec
DATADIR ?= $(PREFIX)/share
CARGO ?= cargo
QMAKE ?= $(shell command -v qmake6 || command -v qmake-qt6 || echo qmake6)
QT_BINS = $(shell $(QMAKE) -query QT_HOST_BINS)
LUPDATE ?= $(QT_BINS)/lupdate
LRELEASE ?= $(QT_BINS)/lrelease
UPDATE ?= ../ocelado-packages/ocelado-release/ocelado-update

all:
	QMAKE=$(QMAKE) $(CARGO) build --release --workspace
	$(MAKE) qm

test:
	QMAKE=$(QMAKE) $(CARGO) test --workspace
	QMAKE=$(QMAKE) tests/translations.sh

# Real zypper and ocelado-update on throwaway snapshots; needs root
test-zypper:
	tests/zypper.sh $(UPDATE)

demo:
	tests/demo.sh $(UPDATE)

# Brings the texts to translate up to date. A new language starts with
# "make translations NEW=de"
translations:
	$(LUPDATE) qml -pluralonly -source-language en -target-language en -ts i18n/ozyp_en.ts
	for l in $(filter-out en,$(patsubst i18n/ozyp_%.ts,%,$(wildcard i18n/*.ts))) $(NEW); do \
		$(LUPDATE) qml -no-obsolete -source-language en -target-language $$l -ts i18n/ozyp_$$l.ts || exit 1; \
	done

# What the app loads
qm:
	mkdir -p target/translations
	for f in i18n/*.ts; do $(LRELEASE) -silent $$f -qm target/translations/$$(basename $$f .ts).qm || exit 1; done

install:
	install -Dm0755 target/release/ozyp $(DESTDIR)$(PREFIX)/bin/ozyp
	install -Dm0755 target/release/ozyp-query $(DESTDIR)$(LIBEXECDIR)/ozyp/ozyp-query
	install -Dm0755 target/release/ozyp-helper $(DESTDIR)$(LIBEXECDIR)/ozyp/ozyp-helper
	install -Dm0644 data/org.ocelado.ozyp.policy $(DESTDIR)$(DATADIR)/polkit-1/actions/org.ocelado.ozyp.policy
	install -Dm0644 data/ozyp.desktop $(DESTDIR)$(DATADIR)/applications/ozyp.desktop
	install -Dm0644 -t $(DESTDIR)$(DATADIR)/ozyp/translations target/translations/*.qm

.PHONY: all test test-zypper demo translations qm install
