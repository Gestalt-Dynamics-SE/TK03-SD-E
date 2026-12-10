Name: sorry-dave-esc
Version: 0.1.0
Release: 0.candidate007%{?dist}
Summary: Sorry-Dave-esc, interface FIDO2 et authentification Linux bornee
License: LicenseRef-UNDECIDED
Source0: sorry-dave-esc-0.1.0.tar.gz
# GUI Qt 6.4 qualifiée : entrées facultatives GDB Python vidées.
# L'en-tête de section vide préserve les indices ; DWARF reste intact.
Source1: gestalt-fido2-qt64-x86_64
Source2: gestalt-fido2-qt64-x86_64.sha256
Source3: sources-generees-qt64.tar.gz
ExclusiveArch: x86_64
BuildRequires: gcc-c++
BuildRequires: gcc-gnat
BuildRequires: gprbuild
BuildRequires: qt6-qtbase-devel >= 6.4
BuildRequires: qt6-qtdeclarative-devel >= 6.4
BuildRequires: rust >= 1.88
BuildRequires: cargo
BuildRequires: binutils
BuildRequires: lld
BuildRequires: debugedit
BuildRequires: pam-devel
BuildRequires: libselinux-devel
BuildRequires: /usr/bin/stty
Requires: qt6-qtbase >= 6.4
Requires: qt6-qtdeclarative >= 6.4
Requires: qt6-qtwayland >= 6.4
Requires: pamu2fcfg
Requires: fido2-tools
Requires: pam-u2f
Requires: polkit
Requires: /usr/bin/env
Conflicts: gestalt-fido2

%description
Candidate locale Ada/Rust/Qt, lecture locale sans action automatique.
Licence du projet non arretee ; qualification limitee aux environnements documentes.

%prep
%setup -q
(cd %{_sourcedir} && sha256sum -c %{SOURCE2})
tar -xzf %{SOURCE3}

%build
# Chaîne Rust et cache Cargo préinstallés ; aucun accès réseau dans ce build.
# Les macros Fedora ajoutent --cap-lints=warn par défaut : cette option serait
# contraire aux contrôles du projet. Ici les avertissements restent bloquants.
export RUSTFLAGS="-D warnings -Cforce-frame-pointers=yes"
gprbuild -R -p -f -P fido2.gpr
gprbuild -R -p -f -P authentification.gpr
cargo build --release --offline --locked --workspace

%check
export RUSTFLAGS="-D warnings -Cforce-frame-pointers=yes"
cargo test --release --offline --locked --workspace
gprbuild -R -p -f -P tests/enregistrements_tests.gpr
build/bin/test_enregistrements_cles
gprbuild -R -p -f -P politique_pam_tests.gpr
build/bin/politique_pam_tests
gprbuild -R -p -f -P tests/dialogue_tests.gpr
rustc --edition=2024 -D warnings tests/dialogue_sorties.rs -o build/dialogue-bin/verifier_dialogue
build/dialogue-bin/verifier_dialogue
gprbuild -R -p -f -P tests/supervision_pam.gpr
build/supervision-tests/test_supervision_pam
gprbuild -R -p -f -P tests/enrolement.gpr
rustc --edition=2024 -D warnings tests/enrolement_parcours.rs -o build/enrolement-bin/verifier_parcours
build/enrolement-bin/verifier_parcours

%install
mkdir -p %{buildroot}/usr/libexec/gestalt-fido2
mkdir -p %{buildroot}/usr/share/applications
mkdir -p %{buildroot}/usr/share/doc/sorry-dave-esc
install -m 0755 build/bin/gd_fido2 build/bin/gd_fido2_auth %{buildroot}/usr/libexec/gestalt-fido2/
install -m 0755 %{SOURCE1} %{buildroot}/usr/libexec/gestalt-fido2/gestalt-fido2
# Seuls les chemins DWARF changent : ils pointent vers les sources réellement
# archivées, y compris les fichiers CXX-Qt générés lors du build Qt 6.4.
debugedit -b /work -d "$PWD" %{buildroot}/usr/libexec/gestalt-fido2/gestalt-fido2
mkdir -p %{buildroot}/usr/share/polkit-1/actions
install -m 0644 distribution/org.gestalt-dynamics.sorry-dave-esc.policy %{buildroot}/usr/share/polkit-1/actions/
install -m 0644 distribution/sorry-dave-esc.desktop %{buildroot}/usr/share/applications/
install -m 0644 distribution/LIMITES.md %{buildroot}/usr/share/doc/sorry-dave-esc/

%files
/usr/libexec/gestalt-fido2/gestalt-fido2
/usr/libexec/gestalt-fido2/gd_fido2
/usr/libexec/gestalt-fido2/gd_fido2_auth
/usr/share/polkit-1/actions/org.gestalt-dynamics.sorry-dave-esc.policy
/usr/share/applications/sorry-dave-esc.desktop
%doc /usr/share/doc/sorry-dave-esc/LIMITES.md

%changelog
* Thu Dec 10 2026 Gestalt Dynamics - 0.1.0-0.candidate007
- Corrections des controles et permissions ; reconstruction depuis sources gelees.

* Thu Dec 10 2026 Gestalt Dynamics - 0.1.0-0.candidate006
- Contrôles Ada purs intégrés à check ; socle de compatibilité Qt 6.4.

* Wed Nov 25 2026 Gestalt Dynamics - 0.1.0-0.candidate005
- Helper Ada d'authentification, politique Polkit et dépendances explicites.
- Aucune fixture PAM ni activation automatique à l'installation.

* Wed Nov 25 2026 Gestalt Dynamics - 0.1.0-0.candidate004
- Nom public Sorry-Dave-esc ; contrats des exécutables conservés.
- Construction hors ligne depuis sources et tests Ada/Rust/Qt.
- Candidate locale Qt ; aucune qualification de distribution revendiquee.
