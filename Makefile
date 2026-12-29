# Build and install ozyp.
#   make && sudo make install
PREFIX ?= /usr
LIBEXECDIR ?= $(PREFIX)/libexec
DATADIR ?= $(PREFIX)/share
CARGO ?= cargo
QMAKE ?= $(shell command -v qmake6 || command -v qmake-qt6 || echo qmake6)
LUPDATE ?= $(shell $(QMAKE) -query QT_HOST_BINS)/lupdate
UPDATE ?= ../ocelado-packages/ocelado-release/ocelado-update

all:
	QMAKE=$(QMAKE) $(CARGO) build --release --workspace

test:
	QMAKE=$(QMAKE) $(CARGO) test --workspace

# Real zypper and ocelado-update on throwaway snapshots; needs root
test-zypper:
	tests/zypper.sh $(UPDATE)

demo:
	tests/demo.sh $(UPDATE)

# Brings the texts to translate up to date
translations:
	$(LUPDATE) qml -ts i18n/ozyp_en.ts

install:
	install -Dm0755 target/release/ozyp $(DESTDIR)$(PREFIX)/bin/ozyp
	install -Dm0755 target/release/ozyp-query $(DESTDIR)$(LIBEXECDIR)/ozyp/ozyp-query
	install -Dm0755 target/release/ozyp-helper $(DESTDIR)$(LIBEXECDIR)/ozyp/ozyp-helper
	install -Dm0644 data/org.ocelado.ozyp.policy $(DESTDIR)$(DATADIR)/polkit-1/actions/org.ocelado.ozyp.policy
	install -Dm0644 data/ozyp.desktop $(DESTDIR)$(DATADIR)/applications/ozyp.desktop

.PHONY: all test test-zypper demo translations install
