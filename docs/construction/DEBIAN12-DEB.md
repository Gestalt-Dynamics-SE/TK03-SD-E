# Debian 12 amd64 — moteurs GNAT 12 et DEB 007

## Versions et dépendances

Référence observée : Debian 12, GCC/GNAT 12.2, GPRbuild 2023.0.0-3, Qt 6.4.2, Rust 1.100.1 externe à la distribution. Les révisions Debian de Qt interrogées sont `qt6-base-dev 6.4.2+dfsg-10` et `qt6-declarative-dev 6.4.2+dfsg-1`.

Paquets de construction : `g++`, `gnat`, `gprbuild`, `libpam0g-dev`, `libselinux1-dev`, `pkg-config`, `dpkg-dev`, `binutils`, `qt6-base-dev`, `qt6-declarative-dev`. QMake et les outils Qt viennent de `qmake6`, `qt6-base-dev-tools` et `qt6-declarative-dev-tools`, dépendances des paquets de développement. Les commandes de tests emploient également `coreutils` et `util-linux` ; la préparation des sources nécessite Git et les certificats TLS.

**Point d'arrêt de préparation zéro Python.** Une simulation de cette installation, même avec `--no-install-recommends`, entraîne des paquets Python transitifs dans l'environnement Debian examiné. Il ne faut donc pas exécuter aveuglément cette installation puis annoncer une préparation sans Python :

```sh
apt-get -s --no-install-recommends install \
  g++ gnat gprbuild libpam0g-dev libselinux1-dev pkg-config dpkg-dev binutils \
  qt6-base-dev qt6-declarative-dev
```

Examiner le plan complet, y compris les scripts mainteneur et déclencheurs des paquets ajoutés. Si Python apparaît, arrêter cette voie. Ne pas utiliser `--force-depends`, une fausse base dpkg ou des scripts mainteneur neutralisés.

La construction 007 a utilisé un SDK constitué des fichiers de paquets Debian authentifiés, extraits dans une racine isolée sans exécuter leurs scripts mainteneur ; **ce SDK n'est pas une installation Debian qualifiée**. La fabrication du DEB et son installation ont ensuite été vérifiées dans une vraie VM Debian 12. La procédure publique automatisant entièrement la sélection et la reconstruction de ce SDK sans Python reste à fournir et à valider sur un poste neuf. Les étapes ci-dessous sont exécutables une fois les outils disponibles ; elles ne résolvent pas magiquement ce prérequis.

Pour une extraction manuelle contrôlée, APT permet `apt-get --download-only` après vérification de ses métadonnées signées, et `dpkg-deb --extract PAQUET.deb RACINE_SDK` extrait sans installer. Conserver les index authentifiés, les noms/versions, les SHA-256 et la liste des fichiers extraits. Exclure les interpréteurs Python et leurs scripts du SDK utilisé, vérifier les dépendances des outils avec `ldd`. Cette sélection exige une revue : aucun manifeste public complet et rejoué de SDK minimal n'est prétendu ici. Ne pas compiler avec les bibliothèques de l'hôte mélangées à celles du SDK.

## Compiler les moteurs et tester

Depuis la racine du checkout public, dans l'environnement Debian préparé :

```sh
gnat --version
gprbuild --version
gprbuild -R -p -f -P fido2.gpr
gprbuild -R -p -f -P authentification.gpr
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
```

Ces bancs utilisent des données et processus de test ; ils ne sont pas un ordre d'enrôler une clé physique ou de modifier le PAM du poste. Les options Ada de contrôle sont dans les projets `.gpr` ; les conserver. Les sorties de production sont `build/bin/gd_fido2` et `build/bin/gd_fido2_auth`. Le helper lie réellement PAM et SELinux.

Construire la GUI selon le [guide Qt](GUI-QT64-QT611.md), puis conserver sa variante finale dans `build/entrees-finales/gestalt-fido2`.

## Assembler avec la base dpkg native

Exécuter l'assembleur dans une vraie Debian 12 où les bibliothèques employées sont installées et connues de dpkg. Un SDK extrait seul ne suffit pas à calculer correctement leurs propriétaires. Ne pas imposer une vue artificielle `/usr/lib` sur les bibliothèques enregistrées sous `/lib` : l'assembleur utilise les chemins natifs.

```sh
rustc --edition=2024 -D warnings outils-livraison/assembler_deb.rs -o build/assembler-deb
build/assembler-deb \
  build/entrees-finales/gestalt-fido2 \
  build/bin/gd_fido2 build/bin/gd_fido2_auth \
  build/deb-candidate007
dpkg-deb --info build/deb-candidate007/sorry-dave-esc_0.1.0~candidate007_amd64.deb
dpkg-deb --contents build/deb-candidate007/sorry-dave-esc_0.1.0~candidate007_amd64.deb
```

Le dossier de sortie doit être nouveau. Les trois entrées doivent porter exactement leurs noms techniques et être des ELF x86-64. L'assembleur bloque sur une erreur ou un avertissement de `dpkg-shlibdeps`, produit les permissions explicites et les six sommes MD5 standard. Il ne suffit pas de renommer un autre ELF : sa provenance doit être conservée séparément.

## Dépendances d'exécution de 007

Le DEB final déclare les dépendances ELF calculées : `libc6 >= 2.34`, `libgcc-s1 >= 4.2`, `libgnat-12 >= 12.2.0`, `libpam0g >= 0.99.7.1`, `libqt6core6 >= 6.4.0`, `libqt6gui6 >= 6.4`, `libqt6qml6 >= 6.4.0`, `libselinux1 >= 3.1~`, `libstdc++6 >= 5`.

Les outils et modules déclarés explicitement sont : `libpam-u2f`, `pamu2fcfg`, `fido2-tools`, `pkexec`, `polkitd`, ainsi que les paquets suivants avec un plancher Qt 6.4 :

```text
qml6-module-qtqml
qml6-module-qtqml-models
qml6-module-qtquick
qml6-module-qtquick-controls
qml6-module-qtquick-layouts
qml6-module-qtquick-window
qml6-module-qtquick-templates
qml6-module-qtqml-workerscript
qt6-qpa-plugins
qt6-wayland
```

Ces noms ont été vérifiés dans Debian 12. Ne pas les transposer automatiquement à Ubuntu ou Debian 13. `pamtester` n'est pas requis pour les tests PAM natifs du moteur.

## Installer, vérifier, enlever — dans une VM de test

Examiner d'abord le plan `apt-get -s install ./...deb`, puis installer sur la machine de test préparée :

```sh
sudo apt-get install ./build/deb-candidate007/sorry-dave-esc_0.1.0~candidate007_amd64.deb
dpkg-query -W sorry-dave-esc
dpkg --verify sorry-dave-esc
(cd / && md5sum -c /var/lib/dpkg/info/sorry-dave-esc.md5sums)
```

Le contrôle `dpkg --verify` doit être **sans sortie** : son code de retour seul n'est pas une preuve d'intégrité. Pour un témoin négatif, modifier exclusivement la notice installée dans la VM jetable, constater son signalement et l'échec de `md5sum -c`, puis réinstaller le même DEB et vérifier les six fichiers. Ne jamais utiliser un fichier PAM comme témoin de corruption.

Comme utilisateur non privilégié, appliquer l'environnement de rendu du guide Qt à `/usr/libexec/gestalt-fido2/gestalt-fido2 --smoke-test`. Les commandes suivantes, sans environnement Polkit injecté, doivent refuser l'accès avec sortie 1 :

```sh
/usr/libexec/gestalt-fido2/gd_fido2_auth --session
/usr/libexec/gestalt-fido2/gd_fido2_auth --pam-worker
```

Comparer les empreintes des configurations PAM avant et après le cycle ; l'installation ne doit pas les activer ou les modifier. Vérifier les exécutables 0755, la politique Polkit et le fichier desktop 0644, sans setuid. Puis :

```sh
sudo apt-get remove sorry-dave-esc
test ! -e /usr/libexec/gestalt-fido2/gestalt-fido2
test ! -e /usr/libexec/gestalt-fido2/gd_fido2
test ! -e /usr/libexec/gestalt-fido2/gd_fido2_auth
test ! -e /usr/share/polkit-1/actions/org.gestalt-dynamics.sorry-dave-esc.policy
test ! -e /usr/share/applications/sorry-dave-esc.desktop
test ! -e /usr/share/doc/sorry-dave-esc/LIMITES.md
```

La candidate 007 livrée a passé ce cycle, y compris une réinstallation finale. Cela ne qualifie pas une nouvelle reconstruction : conserver ses propres résultats. Le DEB n'est pas présenté comme signé OpenPGP ; vérifier son SHA-256 de livraison séparément.
