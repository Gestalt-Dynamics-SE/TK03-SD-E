# Fedora 45 x86-64 — RPM 007

## Architecture de construction

Les deux moteurs Ada sont construits nativement avec GNAT 16. La GUI est aussi reconstruite et testée avec Qt 6.11.2, mais le fichier installé est la référence Qt 6.4 du [guide GUI](GUI-QT64-QT611.md). Cette distinction évite de qualifier un RPM lié à une API privée Qt 6.11 comme compatible Qt 6.4.

Versions natives observées : GCC/GNAT `16.2.1-3.fc45`, GPRbuild `26.0.0-6.fc45`, Rust/Cargo `1.100.0-1.fc45`, LLD `23.1.6-1.fc45`, Qt base-devel `6.11.2-4.fc45`, Qt declarative-devel `6.11.2-3.fc45`. Le traitement de débogage utilise GDB minimal `18.1-1.fc45`, compilé sans Python. Les versions installées sur un nouveau poste peuvent différer : enregistrer ces différences, ne pas annoncer une reproduction binaire exacte.

## Préparer une machine de construction

Utiliser DNF5 natif et ses dépôts officiels. Commencer par un plan sans installation :

```sh
dnf5 --assumeno --setopt=install_weak_deps=False install \
  gcc-c++ gcc-gnat gprbuild qt6-qtbase-devel qt6-qtdeclarative-devel \
  rust cargo rustfmt clippy binutils lld debugedit pam-devel libselinux-devel \
  coreutils rpm-build redhat-rpm-config elfutils gdb-minimal git
```

Les noms de `BuildRequires` de la recette ont été vérifiés dans la base RPM utilisée. Les outils de préparation ajoutés à cette liste doivent être résolus par le dépôt de la machine neuve. Examiner le plan, les dépendances fortes, les scripts et déclencheurs ; si une exécution Python est nécessaire, arrêter la préparation et la documenter. L'absence de dépendance Python du produit ne prouve pas l'absence de Python dans tout un système Fedora.

Après validation du plan, répéter volontairement avec l'option d'installation adaptée. Ne pas remplacer un fournisseur RPM absent par un enregistrement fictif. La préparation complète d'un Fedora vierge avec cette liste publique n'a pas été rejouée : la construction observée utilisait un environnement isolé doté d'une base RPM réelle.

Contrôler l'outil d'indexation avant construction :

```sh
gdb.minimal --configuration
ldd "$(command -v gdb.minimal)"
rpm -q gcc-gnat gprbuild rust cargo lld qt6-qtbase-devel qt6-qtdeclarative-devel
```

GDB doit annoncer une construction sans Python ; ne pas utiliser le GDB complet par défaut. Conserver les fichiers debuginfo/debugsource et les index, avec des répertoires HOME/cache accessibles en écriture au constructeur.

## Préparer les quatre entrées de la recette

La recette `distribution/sorry-dave-esc.spec` attend :

| Entrée | Contenu |
|---|---|
| Source0 | `sorry-dave-esc-0.1.0.tar.gz` : sources publiques du projet sous un répertoire racine de même nom |
| Source1 | `gestalt-fido2-qt64-x86_64` : GUI Qt 6.4 finale, avec entrées d'auto-chargement GDB vides |
| Source2 | `gestalt-fido2-qt64-x86_64.sha256` : empreinte de Source1 et ce nom relatif |
| Source3 | `sources-generees-qt64.tar.gz` : sources réellement référencées par le DWARF Qt 6.4, générés CXX/Qt et sources de dépendances avec leurs licences |

À partir d'un checkout public propre :

```sh
install -d build/rpm007/SOURCES build/rpm007/SPECS
cp distribution/sorry-dave-esc.spec build/rpm007/SPECS/
git archive --format=tar --prefix=sorry-dave-esc-0.1.0/ HEAD \
  Cargo.toml Cargo.lock rust-toolchain.toml '*.gpr' crates moteur-ada tests \
  outils-livraison distribution README.md docs | gzip -n > build/rpm007/SOURCES/sorry-dave-esc-0.1.0.tar.gz
cp build/entrees-finales/gestalt-fido2 build/rpm007/SOURCES/gestalt-fido2-qt64-x86_64
(cd build/rpm007/SOURCES && sha256sum gestalt-fido2-qt64-x86_64 > gestalt-fido2-qt64-x86_64.sha256)
```

`git archive HEAD` prend le commit, pas les modifications non commitées. Vérifier que le commit contient bien les sources voulues. Ne jamais archiver aveuglément l'arbre de travail, les caches, les clés ou des documents privés. Les archives de construction historiques ne sont pas des substituts automatiques à cet export public.

### Source3 : condition préalable explicite

La référence GUI doit conserver son DWARF et ses fichiers de construction jusqu'à la constitution de Source3. Avec `debugedit -l`, obtenir la liste des chemins de sources de la référence sur une **copie**, puis sélectionner les fichiers réels sous les préfixes `build/qt64-target/` et `build/cargo-home/registry/src/`, relatifs à `/work`. Conserver uniquement les sources `rs`, `h`, `hpp`, `c`, `cc`, `cxx`, `cpp`, `S` référencées et les licences/manifests des crates concernés. Les sources du projet viennent déjà de Source0.

Archiver les fichiers sélectionnés en suivant leurs liens vers les véritables générés, sans recopier l'intégralité du registre Cargo ni ses scripts annexes. Vérifier chaque chemin, l'absence de fichiers Python et la correspondance avec le binaire. La sélection historique 007 comprenait 643 fichiers ; ce nombre n'est pas une constante à imposer à une nouvelle construction.

Le sélecteur est fourni dans `outils-livraison/selection_sources_debug.rs`. Depuis `/work`, une fois la GUI de référence construite et avant nettoyage de ses générés :

```sh
rustc --edition=2024 -D warnings outils-livraison/selection_sources_debug.rs -o build/selection-sources-debug
cp build/entrees-finales/gestalt-fido2 build/reference-debugedit
debugedit -b /work -d /work -l build/sources-dwarf.liste0 build/reference-debugedit
build/selection-sources-debug build/sources-dwarf.liste0 build/sources-debug.liste0
tar --dereference --null -T build/sources-debug.liste0 -czf build/rpm007/SOURCES/sources-generees-qt64.tar.gz
```

La sortie du sélecteur doit être nouvelle : il refuse d'écraser une liste existante ou d'accepter une sélection vide. Inspecter la liste et les fichiers, et contrôler les éventuels chemins DWARF non résolus ; le sélecteur ignore les entrées hors des deux préfixes annoncés. Ne pas remplacer les fichiers manquants par des fichiers vides, ni retirer debugsource. L'outil exporté compile avec les avertissements bloquants ; sa sélection a été exécutée sur la liste DWARF disponible. La reconstruction complète depuis un poste vierge, notamment la préparation Debian du SDK, reste à valider.

## Construire et conserver les contrôles

Dans le checkout, préparer le registre Cargo verrouillé avec accès réseau, puis employer ce cache explicite pendant la construction hors réseau :

```sh
export CARGO_HOME="$PWD/build/cargo-fedora"
cargo fetch --locked
export GDB="$(command -v gdb.minimal)"
export QT_QPA_PLATFORM=offscreen
export QT_QUICK_BACKEND=software
export QT_QPA_PLATFORMTHEME=generic
export QT_FATAL_WARNINGS=1
export LANG=C.UTF-8
export LC_ALL=C.UTF-8
rpmbuild -ba --define "_topdir $PWD/build/rpm007" build/rpm007/SPECS/sorry-dave-esc.spec
```

La recette impose `-D warnings -Cforce-frame-pointers=yes`, reconstruit les deux moteurs, exécute les tests Rust et les bancs Ada de format de clés, politique PAM, dialogue, supervision et enrôlement fictif. Ne pas substituer `--nocheck` ou un build interrompu à un succès. Garder les journaux complets et le statut réel ; un pipeline vers `tee` exige `set -o pipefail`.

La phase d'installation applique `debugedit` aux chemins du DWARF de la GUI de référence. Les outils Fedora séparent les symboles et peuvent modifier le SHA-256 du fichier ELF installé : comparer les sections exécutables et les données, puis tester le fichier effectivement empaqueté. Ne pas revendiquer l'identité de son empreinte avec Source1 après cette transformation.

Résultats attendus : RPM principal, debuginfo et debugsource, tous `0.1.0-0.candidate007.fc45.x86_64`. Inspecter avec `rpm -qpl`, `rpm -qpR`, `rpm -qp --scripts` et `rpm -qp --dump`. Le produit ne doit contenir ni fixture PAM, ni modification automatique de pile PAM, ni setuid. Vérifier aussi les paquets de symboles pour les scripts indésirables.

Les dépendances explicites d'exécution sont `qt6-qtbase >= 6.4`, `qt6-qtdeclarative >= 6.4`, `qt6-qtwayland >= 6.4`, `pamu2fcfg`, `fido2-tools`, `pam-u2f`, `polkit` et `/usr/bin/env`. RPM ajoute les dépendances ELF réelles, notamment GNAT 16, PAM et SELinux. La portabilité Qt n'efface pas les exigences glibc/GNAT de Fedora 45.

## Signer des copies, puis installer les fichiers signés

Signer uniquement après gel et vérification. La clé privée appartient au signataire ; elle n'est jamais fournie par ce dépôt. Employer sa propre clé autorisée et sa configuration GnuPG locale. Exemple RPM récent, avec l'empreinte publique de sa clé dans `SIGNING_FINGERPRINT` :

```sh
install -d build/rpm-signes
cp build/rpm007/RPMS/x86_64/*.rpm build/rpm-signes/
rpmsign --define '_openpgp_sign gpg' \
  --define "_openpgp_sign_id $SIGNING_FINGERPRINT" \
  --addsign build/rpm-signes/*.rpm
rpmkeys --checksig --verbose build/rpm-signes/*.rpm
sha256sum build/rpm-signes/*.rpm > build/rpm-signes/SHA256SUMS
```

Une clé protégée peut demander son déverrouillage. Ne jamais mettre sa phrase secrète dans une commande, un fichier publié ou un journal. Pour une exécution sans fenêtre, configurer GnuPG avec `--pinentry-mode error` et traiter une clé verrouillée comme un arrêt, sans changer de clé. Les fichiers 007 publiés sont associés à l'empreinte publique maison `A87C84112012D057368E6007EA3815A191DA30FB` ; un tiers ne doit pas prétendre avoir signé avec cette identité.

Sur la machine de test seulement, importer la clé publique attendue dans RPM, puis vérifier les trois signatures. Résoudre les dépendances avec DNF5 et installer le paquet principal signé en maintenant la politique de vérification des signatures ; pour un appel RPM direct, conserver `--define '_pkgverify_level all'`. Un témoin non signé doit être refusé. Ne pas employer `--nosignature`, `--nodigest` ou `--nodeps`.

Après installation : `rpm -V sorry-dave-esc` sans anomalie, permissions 0755/0644, rendu du binaire installé sous UID ordinaire avec l'environnement du guide GUI, refus non privilégié des modes `--session` et `--pam-worker` avec sortie 1. Comparer les empreintes PAM avant/après. Désinstaller avec `sudo rpm -e sorry-dave-esc`, vérifier l'absence des six fichiers de produit, puis `rpm -q sorry-dave-esc` doit indiquer son absence. Ces contrôles ont passé pour la candidate signée 007 ; ils doivent être rejoués pour chaque reconstruction.
