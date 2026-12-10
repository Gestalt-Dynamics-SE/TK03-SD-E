# Construire Sorry-Dave-esc — candidate 007

Ces guides concernent Linux x86-64, version `0.1.0`, candidate `007`. Ils distinguent les résultats acquis pour les fichiers livrés et les procédures proposées pour un nouveau poste. Ils ne constituent pas une certification de sécurité ou une validation matérielle.

| Objectif | Guide |
|---|---|
| Compiler la GUI avec Qt 6.4 et Qt 6.11 ; tester la même référence binaire | [GUI et compatibilité](GUI-QT64-QT611.md) |
| Construire les moteurs et le DEB Debian 12 | [Debian 12 / GNAT 12](DEBIAN12-DEB.md) |
| Construire les RPM Fedora 45 et leurs symboles de débogage | [Fedora 45 / GNAT 16](FEDORA45-RPM.md) |
| Comprendre les candidates précédentes | [Historique 004–007](HISTORIQUE.md) |
| Comprendre le Gold personnel par CPU et son adaptation encore à implémenter | [GOLDBUILD](GOLDBUILD.md) |

## Ce qui a effectivement été vérifié

La GUI de référence 007 a été compilée avec Qt 6.4.2 puis exécutée, avec avertissements Qt fatals, sous Qt 6.4.2 et Qt 6.11.2. Une construction native Qt 6.11 et ses tests ont également été effectués. Les moteurs Ada sont reconstruits pour chaque distribution : GNAT 12 pour Debian 12, GNAT 16 pour Fedora 45.

Le DEB final a été installé dans une vraie VM Debian 12 : vérification des six fichiers du paquet, détection d'une corruption volontaire d'une notice puis restauration, rendu hors écran sous compte non privilégié, refus du helper sans privilège, désinstallation et réinstallation. Les RPM signés ont été vérifiés puis le paquet principal installé, testé hors écran et désinstallé dans un environnement Fedora isolé. Cet environnement Fedora n'était pas une nouvelle VM complète avec session graphique et Polkit actifs.

Ces essais ne prouvent ni l'enrôlement d'une clé physique, ni une authentification FIDO2 matérielle, ni Windows. Le test de rendu `--smoke-test` utilise des interactions fictives. Un refus du helper sans privilège ne prouve pas le succès de son parcours privilégié.

## Statut de reproduction sur un poste neuf

**Procédure à valider de bout en bout.** Les commandes de compilation et les noms de dépendances ci-dessous sont reconstruits depuis les recettes et environnements utilisés. Toute la préparation depuis une installation vierge n'a pas été rejouée avec ces guides publics. En particulier, la résolution Debian des dépendances de développement Qt ajoute des composants Python : cette voie d'installation directe n'est pas conforme à l'exigence de construction sans Python. Le guide Debian identifie ce point d'arrêt ; il ne le contourne pas avec de fausses dépendances.

Les outils et bibliothèques nécessaires au compilateur C++, à Qt et au conditionnement restent des dépendances externes. Le code nouveau du produit et de ses tests est en Ada et Rust ; le pont C++ est généré par CXX-Qt. Aucun interpréteur Python n'est une dépendance du produit livré.

Les exemples sont des commandes à exécuter volontairement dans un poste ou une VM de construction jetable. Les commandes administrateur concernent cette machine de test. Elles ne demandent aucune modification PAM, aucun enrôlement et aucune connexion de clé. Ne pas exécuter la GUI en administrateur.

## Provenance et contrôles

Conserver pour chaque reconstruction : commit source, `Cargo.lock`, versions de compilateurs/Qt, liste des paquets, journaux complets, empreintes SHA-256 avant et après conditionnement. `rust-toolchain.toml` désigne `stable` ; le verrou Cargo ne fige pas le compilateur. Une reconstruction ultérieure avec un autre compilateur peut être fonctionnellement correcte sans être identique octet pour octet.

Les avertissements du projet restent bloquants : Rust `-D warnings`, Clippy, options Ada des `.gpr`, `--warn-execstack` et `--fatal-warnings` au lien. Ne pas employer `--nodeps`, `--force-depends`, une fausse entrée de base de paquets, une désactivation des signatures ou une suppression globale des avertissements.

La signature RPM authentifie un paquet ; elle ne remplace pas ses tests. Les sommes MD5 standard du DEB contrôlent son contenu installé ; elles ne sont pas une signature. Les SHA-256 de livraison sont un contrôle distinct.

La mention `LicenseRef-UNDECIDED` de la recette signale que la licence du projet n'est pas encore arrêtée. Un dépôt consultable publiquement n'accorde pas à lui seul une licence de redistribution. Ne pas inventer de licence pour reconstruire les métadonnées.
