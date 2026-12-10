# GUI : Qt 6.4 minimum, Qt 6.11 en développement

## Deux constructions, une référence portable

La GUI est le crate `gestalt-fido2` dans `crates/fido2-ui`. Elle utilise `fido2-client-ada`, CXX-Qt 0.10.0, Qt Quick, Controls et Layouts. Les règles d'autorisation restent dans les moteurs Ada. Compiler avec Qt 6.11 ne démontre pas qu'un binaire fonctionne avec Qt 6.4.

Pour 007, le binaire fourni aux deux conditionnements provient de **Qt 6.4.2 / GCC 12 / Rust 1.100.1**. Le RPM reconstruit en plus la GUI avec Qt 6.11.2 pour contrôler les sources, mais installe la référence Qt 6.4. La GUI de référence requiert au plus GLIBC 2.34 dans ses symboles observés ; le paquet complet possède aussi les contraintes de ses moteurs natifs.

La construction Qt 6.11 native de Fedora emploie Rust 1.100.0. Ces versions sont les versions observées pour 007, pas une promesse que tout futur `stable` produira le même fichier.

## Préparation

Suivre d'abord les prérequis du [guide Debian](DEBIAN12-DEB.md) ou [Fedora](FEDORA45-RPM.md). Une installation officielle de Rust assez récente est nécessaire sur Debian : le Rust fourni initialement par Debian 12 ne suffit pas au projet en édition 2024. Avec Rustup déjà installé depuis sa distribution officielle et sa provenance vérifiée :

```sh
rustup toolchain install 1.100.1 --profile minimal --component rustfmt --component clippy
rustup override set 1.100.1
rustc --version
cargo --version
qmake6 -query QT_VERSION
g++ --version
```

Pour Fedora, les paquets Rust natifs peuvent être utilisés sans Rustup. Vérifier le `PATH` : un Rustup personnel ne doit pas remplacer silencieusement le compilateur déclaré.

La recette RPM actuelle traduit les chemins de débogage depuis `/work`. Pour produire sa référence, compiler le checkout dans **`/work` à l'intérieur de la machine de construction dédiée**, détenu par l'utilisateur constructeur. Ce chemin est une convention de construction, pas un chemin personnel. Si une autre racine est choisie, adapter explicitement la traduction `debugedit` de la recette et vérifier les sources de débogage.

```sh
git clone https://github.com/Gestalt-Dynamics-SE/TK03-SD-E.git /work
cd /work
git rev-parse HEAD
export CARGO_HOME=/work/build/cargo-home
export CARGO_TARGET_DIR=/work/build/qt64-target
export QMAKE="$(command -v qmake6)"
export RUSTFLAGS='-D warnings -Cforce-frame-pointers=yes'
cargo fetch --locked
cargo fmt --all -- --check
cargo build --release --offline --locked --workspace
cargo test --release --offline --locked --workspace
cargo clippy --release --offline --locked --workspace --all-targets -- -D warnings
```

`cargo fetch` prépare les sources verrouillées ; les phases suivantes sont hors réseau. Un cache absent doit provoquer une erreur, pas un téléchargement implicite pendant la construction. Garder tous les fichiers générés de `build/qt64-target/release/build` tant que le RPM de débogage n'est pas terminé.

Pour construire nativement avec Qt 6.11, utiliser les paquets Fedora appropriés et un `CARGO_TARGET_DIR` distinct, par exemple `build/qt611-target`, puis les mêmes commandes. Ne pas écraser la référence 6.4 avec ce résultat.

## Contrôle de rendu sans matériel

Exécuter comme utilisateur ordinaire ; créer son répertoire d'exécution privé, sans réutiliser celui d'une session administrateur :

```sh
install -d -m 0700 build/runtime-gui
export XDG_RUNTIME_DIR="$PWD/build/runtime-gui"
env LANG=C.UTF-8 LC_ALL=C.UTF-8 \
  QT_QPA_PLATFORM=offscreen QT_QUICK_BACKEND=software \
  QT_QPA_PLATFORMTHEME=generic QT_FATAL_WARNINGS=1 \
  QT_FORCE_STDERR_LOGGING=1 \
  build/qt64-target/release/gestalt-fido2 --smoke-test
```

Le résultat attendu est une sortie 0 avec les ressources visuelles, deux actions fictives et une annulation contrôlées. Conserver stdout, stderr et le statut réel. Un délai dépassé ou un avertissement est un échec à analyser. La locale UTF-8 évite l'avertissement de Qt lorsqu'une locale ASCII est imposée.

Copier **ce même binaire**, avec son SHA-256, dans une seconde machine dotée de Qt 6.11 et refaire l'essai avec ses bibliothèques natives. Ne pas transporter simultanément des bibliothèques Qt 6.4 dans `LD_LIBRARY_PATH` : cela invaliderait la preuve du runtime 6.11. Le lancement graphique normal utilise les choix `QT_QUICK_BACKEND=software` et `QT_QPA_PLATFORMTHEME=generic` du fichier desktop ; il ne force pas `offscreen`.

Un lint QML strict a également été exécuté pendant la qualification. Le module QML généré par CXX-Qt et ses métadonnées de types étrangers doivent être fournis à `qmllint` ; lancer celui-ci sur `Main.qml` seul produit un contrôle incomplet. La commande portable de reconstruction de ces chemins n'est pas encore automatisée dans ce dépôt : conserver cette qualification séparée, ne pas annoncer un lint réussi après une invocation avec types inconnus ignorés.

## Entrées GDB facultatives : traitement 007

Le binaire Rust brut peut contenir des instructions d'auto-chargement de scripts Python pour GDB. Elles ne sont pas une dépendance d'exécution de la GUI, mais ne sont pas conservées actives dans les fichiers livrés. La méthode utilisée vide **le contenu** de `.debug_gdb_scripts`, en gardant son en-tête et les informations DWARF. Elle ne supprime pas les symboles de débogage.

```sh
install -d build/entrees-finales
cp build/qt64-target/release/gestalt-fido2 build/entrees-finales/gestalt-fido2.brut
: > build/entrees-finales/entrees-gdb-vides
objcopy --update-section .debug_gdb_scripts=build/entrees-finales/entrees-gdb-vides \
  build/entrees-finales/gestalt-fido2.brut build/entrees-finales/gestalt-fido2
readelf -W -S build/entrees-finales/gestalt-fido2
readelf -W --symbols build/entrees-finales/gestalt-fido2.brut > build/entrees-finales/symboles-bruts.txt
readelf -W --symbols build/entrees-finales/gestalt-fido2 > build/entrees-finales/symboles-finaux.txt
cmp build/entrees-finales/symboles-bruts.txt build/entrees-finales/symboles-finaux.txt
sha256sum build/entrees-finales/gestalt-fido2*
```

Vérifier que la section facultative a une taille nulle. Comparer les octets de toutes les sections allouées et des sections DWARF entre les deux fichiers ; les tables de chaînes ELF peuvent être réencodées, mais la table de symboles décodée doit rester identique. Pour chaque section à comparer, employer `objcopy --dump-section NOM=FICHIER ENTREE COPIE_AUXILIAIRE`, puis `cmp`, sans réécrire l'entrée. Les sept sections DWARF observées pour la référence sont `.debug_loc`, `.debug_abbrev`, `.debug_info`, `.debug_aranges`, `.debug_ranges`, `.debug_str`, `.debug_line`.

Tester aussi `eu-strip -f symboles.debug -o executable.stripped COPIE` et le chargement du résultat avec un GDB construit **sans Python**. Refaire les deux essais de rendu sur la variante finale. Ne pas simplement supprimer la section : lors des essais de préparation, cette suppression a produit des incohérences d'indices de symboles, détectées par les contrôles de débogage.

Pour la livraison 007 observée : brut SHA-256 `4c0c1dc4b48bce02feeb04430d4f9415ac66a41935a2bdcbd54caa8a186f4510` ; référence après vidage des entrées `21b58cfb756a8431d0fdce8defe126858e569379fb3ecca18bec0abca68e2887`. Une nouvelle reconstruction ne doit pas emprunter ces empreintes : calculer les siennes.
