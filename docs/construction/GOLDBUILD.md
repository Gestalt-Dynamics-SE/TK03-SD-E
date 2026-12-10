# Gold Build — compilation personnelle pour le CPU

## Définition désormais fournie

Le responsable du projet a fourni le 10 décembre 2026 la procédure « BUILD GOLD — PER CPU, AD PERSONAM » de KMCD 0.18.9 comme exemple. Dans ce contexte, **Gold désigne une construction locale optimisée pour le processeur de la machine utilisatrice**. Ce terme ne désigne ni un audit réussi, ni une certification de sécurité, ni une validation matérielle FIDO2. Il ne concerne pas l'éditeur de liens GNU gold.

La définition est connue ; **aucune construction Gold de Sorry-Dave-esc n'est actuellement livrée ou qualifiée**. Les paquets candidate007 disponibles restent les constructions décrites dans les guides génériques. Ce document fixe l'adaptation à effectuer ; il ne constitue pas encore une recette Gold exécutable et vérifiée.

## Portée personnelle

Un Gold est construit sur la machine qui l'utilisera. Dans une VM, le ciblage dépend du CPU exposé à cette VM. Une compilation distante avec ciblage natif dépend du CPU de la machine distante. Un tel binaire peut fonctionner ailleurs si le matériel est compatible, mais cette autre machine sort du périmètre de prise en charge personnel.

Il faut reconstruire pour chaque nouvelle version du programme choisie en Gold, après changement de CPU ou d'exposition CPU, et après rupture de compatibilité des bibliothèques. Une mise à jour ordinaire ne rend pas systématiquement cette reconstruction nécessaire. L'installation ultérieure d'un paquet générique remplace les exécutables concernés.

Qt et les bibliothèques système précompilées restent celles de la distribution. Le ciblage natif ne les recompile pas. Un Gold construit avec Qt 6.11 n'acquiert pas, de ce fait, une compatibilité binaire avec Qt 6.4. La référence portable 007 construite avec Qt 6.4 reste distincte d'un futur Gold personnel.

## Adaptation au code réellement présent

| Partie | État observé de Sorry-Dave-esc | Adaptation Gold à mettre en œuvre et vérifier |
|---|---|---|
| Rust | Profil `release` avec `overflow-checks = true`, `debug = 2` ; les autres réglages ne sont pas explicitement ceux du profil KMCD | Profil personnel distinct : optimisation 3, LTO Rust fat, une unité de génération, compilation incrémentale désactivée, ciblage CPU natif, conservation de `unwind`, des contrôles de dépassement et des diagnostics |
| Ada | Deux projets GPR, diagnostic et helper PAM ; `-O1`, assertions, dépassements et avertissements bloquants | Ciblage CPU natif des deux moteurs, objets séparés des génériques et optimisation évaluée sans supprimer les vérifications GNAT ou les contraintes de lien |
| GUI et pont C++ | Rust/Qt Quick via CXX-Qt ; pas de cockpit CMake autonome | Drapeaux natifs des sources C++ effectivement recompilées ; ne pas recopier le bloc CMake/IPO de KMCD. Ne pas annoncer de LTO commun Ada/Rust/C++ |
| Conditionnement | Recette RPM et assembleur DEB identifient la candidate007 générique | Révision personnelle distincte, par exemple `local.gold`, provenance CPU/toolchain et contrôles portant sur les exécutables réellement installés |

Ces choix sont une adaptation proposée à partir de l'exemple fourni. Ils ne décrivent pas des options déjà intégrées aux manifestes de Sorry-Dave-esc. En particulier, le profil Cargo de KMCD ne doit pas être présenté comme existant dans ce dépôt.

Les symboles et informations de diagnostic doivent rester exploitables. Le traitement documenté des entrées GDB facultatives ne doit ni supprimer le DWARF ni remplacer un contrôle échoué par une suppression générale de sections.

## Conditions avant de livrer un Gold Sorry-Dave-esc

1. Figer le commit, le verrou Cargo, les versions Rust/GNAT/C++/Qt et les dépendances. Construire le générique de comparaison avec ces mêmes versions. Examiner les surcharges Cargo et les drapeaux effectifs, sans publier un inventaire de variables pouvant contenir des secrets.
2. Mettre en place des répertoires d'objets distincts pour les deux moteurs Ada, Rust et les générés Qt. Conserver les commandes, les journaux et les caractéristiques CPU nécessaires à la provenance ; ces informations restent locales par défaut.
3. Vérifier la compilation et les liens optimisés avec les diagnostics bloquants. Garder les assertions et contrôles de dépassement, les refus d'autorisation, les bornes, la supervision, les transactions et la récupération. Une optimisation ne donne aucune autorisation supplémentaire.
4. Rejouer les tests applicables, le rendu et les cycles de conditionnement des [guides Linux](README.md), puis contrôler les fichiers effectivement empaquetés. Les tests fictifs restent distincts des essais physiques. Aucun essai de clé ou changement PAM du poste n'est autorisé par la seule construction Gold.
5. Produire une fiche locale : commit, versions, Qt de construction et d'exécution, CPU exposé, options effectives par langage, résultats, empreintes et révision personnelle. Comparer générique et Gold dans les mêmes conditions ; aucun gain de latence ou d'authentification n'est actuellement mesuré.
6. Signer le nouveau RPM avec une clé détenue et autorisée par son constructeur. Les signatures maison des paquets 007 ne sont pas transférables à un paquet recompilé ; le dépôt ne fournit aucune clé privée Gestalt.

Les recettes actuelles ne réalisent pas encore cette séparation complète ni la révision personnelle : renommer les paquets 007 en Gold serait incorrect. La construction reproductible depuis un poste vierge conserve également les limites décrites dans les guides Debian et Fedora.

## État

**Définition Gold : fournie par le responsable. Adaptation : documentée. Profil implémenté, build personnel, mesures et paquets Gold : non réalisés.** Le statut de qualification des paquets génériques 007 ne change pas.
