#
# spec file for package ozyp
#
# Built on OBS from the git sources: see _service (tar_scm + cargo_vendor).
#


Name:           ozyp
Version:        0.1.0
Release:        0
Summary:        Graphical package manager for Ocelado Linux
# The app is GPL-3.0-or-later; the rest are the Rust libraries built into it
License:        GPL-3.0-or-later AND (Apache-2.0 OR MIT) AND ISC AND MIT AND Zlib
URL:            https://github.com/ocelado-linux/ocelado-package-manager
# the services write Version and name the file after it
Source0:        %{name}-%{version}.tar.zst
Source1:        vendor.tar.zst
# objdump: check that no Qt private API is linked (%%build)
BuildRequires:  binutils
BuildRequires:  cargo
BuildRequires:  cargo-packaging
BuildRequires:  desktop-file-utils
BuildRequires:  gcc-c++
# CXX-Qt cargo builds do not link with GNU ld.bfd
BuildRequires:  lld
BuildRequires:  pkgconfig
BuildRequires:  qt6-declarative-tools
# edition 2024 and std::io::pipe
BuildRequires:  rust >= 1.87
# lupdate and lrelease
BuildRequires:  cmake(Qt6LinguistTools)
BuildRequires:  pkgconfig(Qt6Core)
BuildRequires:  pkgconfig(Qt6Gui)
BuildRequires:  pkgconfig(Qt6Qml)
BuildRequires:  pkgconfig(Qt6Quick)
BuildRequires:  pkgconfig(Qt6QuickControls2)
BuildRequires:  pkgconfig(libudev)
# every change goes through it
Requires:       %{_bindir}/ocelado-update
Requires:       %{_bindir}/pkexec
# root helpers
Requires:       btrfsprogs
Requires:       curl
Requires:       gpg2
# SVG logo (imageformats/libqsvg.so)
Requires:       libQt6Svg6
Requires:       polkit
# QML modules used at runtime (QtQuick, Controls, Layouts, Shapes)
Requires:       qt6-declarative-imports
Requires:       rpm
Requires:       snapper
Requires:       transactional-update
Requires:       util-linux
Requires:       zypper
# only to offer the Flathub version of an app
Recommends:     flatpak
ExclusiveArch:  x86_64

%description
OZyp finds, installs and removes RPM packages on Ocelado Linux,
an immutable distribution. Everything chosen is applied at once in a new
snapshot with ocelado-update, after a summary of what changes, and can be
undone. It has a desktop layout and one driven by a controller.

%prep
%autosetup -a1 -p1

%build
# QML compiled to bytecode only: no Qt private API, so a Qt update in
# Tumbleweed does not block "zypper dup" (see packaging/qmake-bytecode-only.sh)
export QMAKE="$(sh packaging/qmake-bytecode-only.sh %{_bindir}/qmake6 "$PWD/qt-bytecode-only")"
export RUSTFLAGS="%{build_rustflags} -C link-arg=-fuse-ld=lld"
cargo build --offline --release --locked --workspace
%make_build qm
sh packaging/collect-licenses.sh THIRD-PARTY-LICENSES.txt
# fail here instead of on users' updates if private API comes back
if objdump -T target/release/%{name} | grep 'PRIVATE_API'; then
    echo "ERROR: %{name} links Qt private API (above)" >&2
    exit 1
fi

%install
install -Dm0755 target/release/%{name} %{buildroot}%{_bindir}/%{name}
install -Dm0755 target/release/ozyp-query %{buildroot}%{_libexecdir}/%{name}/ozyp-query
install -Dm0755 target/release/ozyp-helper %{buildroot}%{_libexecdir}/%{name}/ozyp-helper
install -Dm0644 data/org.ocelado.ozyp.policy %{buildroot}%{_datadir}/polkit-1/actions/org.ocelado.ozyp.policy
install -Dm0644 data/%{name}.desktop %{buildroot}%{_datadir}/applications/%{name}.desktop
install -Dm0644 -t %{buildroot}%{_datadir}/%{name}/translations target/translations/*.qm

%check
export QMAKE="$PWD/qt-bytecode-only/qmake"
export RUSTFLAGS="%{build_rustflags} -C link-arg=-fuse-ld=lld"
cargo test --offline --release --locked --workspace
tests/translations.sh
desktop-file-validate %{buildroot}%{_datadir}/applications/%{name}.desktop
# the root helpers must not take paths from the environment (test builds do)
if grep -l OZYP_ %{buildroot}%{_libexecdir}/%{name}/*; then
    echo "ERROR: helpers built with the feature \"testing\"" >&2
    exit 1
fi

%files
%license LICENSE THIRD-PARTY-LICENSES.txt
%doc README.md
%{_bindir}/%{name}
%dir %{_libexecdir}/%{name}
%{_libexecdir}/%{name}/ozyp-query
%{_libexecdir}/%{name}/ozyp-helper
%{_datadir}/polkit-1/actions/org.ocelado.ozyp.policy
%{_datadir}/applications/%{name}.desktop
%dir %{_datadir}/%{name}
%dir %{_datadir}/%{name}/translations
%lang(en) %{_datadir}/%{name}/translations/%{name}_en.qm
%lang(es) %{_datadir}/%{name}/translations/%{name}_es.qm

%changelog
