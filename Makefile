# Build and install ocelado-package.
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
	$(LUPDATE) qml -ts i18n/ocelado-package_en.ts

install:
	install -Dm0755 target/release/ocelado-package $(DESTDIR)$(PREFIX)/bin/ocelado-package
	install -Dm0755 target/release/ocelado-package-query $(DESTDIR)$(LIBEXECDIR)/ocelado-package/ocelado-package-query
	install -Dm0755 target/release/ocelado-package-helper $(DESTDIR)$(LIBEXECDIR)/ocelado-package/ocelado-package-helper
	install -Dm0644 data/org.ocelado.package.policy $(DESTDIR)$(DATADIR)/polkit-1/actions/org.ocelado.package.policy
	install -Dm0644 data/ocelado-package.desktop $(DESTDIR)$(DATADIR)/applications/ocelado-package.desktop

.PHONY: all test test-zypper demo translations install
