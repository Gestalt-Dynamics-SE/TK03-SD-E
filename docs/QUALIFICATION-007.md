# Qualification et provenance de la candidate 007

État du 10 décembre 2026. Ce résumé décrit les résultats disponibles ; il ne
constitue ni une certification institutionnelle ni une promesse d'absence de défauts.

## Exemplaires diffusés

| Fichier | SHA-256 |
|---|---|
| RPM principal signé | `89c33831f2bf9797e6a71cedd85b57ca7a65dc051b7397cee2456d55c539f9a2` |
| RPM debuginfo signé | `4bb99276c8aab861f4cde627c9a0cac8ab49b90e7b02b675110db75de73b5e4e` |
| RPM debugsource signé | `97aba2c7fdb24615b006672d1a53be3cc50d61e903654097f306f5075902428b` |
| DEB final | `1f4b9e01128ef189bda84e17d84cec6739049a17e062b1054fbdd2069f1f8926` |

Les signatures EdDSA/SHA512, les en-têtes et les payloads des trois RPM ont été
vérifiés avec la clé `A87C84112012D057368E6007EA3815A191DA30FB`.
Le manifeste dans `paquets/007/` permet de vérifier les copies transférées.

Les sources applicatives Ada/Rust/QML, les manifestes et les tests déposés
correspondent à la baseline 007. La documentation publique a été adaptée pour
expliquer les procédures sans dépendre de chemins d'atelier privés. Les
consignes internes, clés privées, caches, disques de VM et journaux personnels
ne font pas partie de cette publication.

La notice du lot, son manifeste et la description de la recette RPM ont été
adaptés à la publication demandée. Les quatre paquets demeurent inchangés.
Le sélecteur Rust des sources DWARF est exporté avec une sortie paramétrable ;
il appartient aux outils de reconstruction et n'est pas installé dans le produit.

## Matrice des contrôles

| Contrôle | Résultat et portée |
|---|---|
| Ada, Rust, diagnostics bloquants | Construction et contrôles réussis |
| Client Rust et état GUI | 19 + 4 tests réussis sous Qt 6.4 et Qt 6.11 |
| Supervision PAM | Annulation silencieuse, déconnexion, rapport invalide, délai et récolte vérifiés sur processus de test |
| Restauration après écriture sudo | Service temporaire puis sudo restaurés après annulation du contrôle du secours, racine isolée |
| Enrôlement | Cinq parcours PTY et expiration PIN, sur outils fictifs explicitement identifiés |
| Modules PAM natifs | Bons/mauvais secrets fictifs, compte expiré, annulation et refus sans clé dans racine jetable |
| Plans volumineux | Source supérieure à 60 Kio, comparaison exacte avant/après, vrai parseur Rust, borne JSON 1 Mio |
| RPM signé | Refus de la copie non signée, installation signée, contenu, lancement UID 1000, refus du helper, désinstallation ; Fedora isolé |
| DEB final | Installation, six MD5, corruption détectée/restaurée, lancement alice, refus du worker, retrait/réinstallation ; VM Debian 12 |
| PAM du poste de travail | Aucun changement effectué par cette campagne |
| Clé physique et parcours GUI privilégié complet | Non qualifiés par cette campagne |
| Windows | Non livré et non qualifié |

Le code zéro de `dpkg -V` n'est pas utilisé seul comme preuve d'intégrité :
la sortie de vérification, les six sommes du contenu et une corruption volontaire
ont été contrôlées. Les correspondances de payload ont également été vérifiées
par SHA-256.

## GUI commune aux deux formats

La GUI a été construite avec Qt 6.4.2. L'ELF brut porte l'empreinte
`4c0c1dc4b48bce02feeb04430d4f9415ac66a41935a2bdcbd54caa8a186f4510`.
La copie préparée pour les paquets porte
`21b58cfb756a8431d0fdce8defe126858e569379fb3ecca18bec0abca68e2887`.

Cette copie vide les entrées facultatives d'auto-chargement Python de GDB, en
conservant l'en-tête de section ELF pour maintenir les indices. Code, données,
symboles et sept sections DWARF ont été comparés ; les tables de symboles
décodées sont identiques. `eu-strip` et GDB minimal passent sans diagnostic.
Les copies dont la suppression de section rendait les indices incohérents ont
été rejetées. Aucun indice n'a été réparé manuellement ni contrôle neutralisé.

Le DEB installe cette GUI exacte. Le RPM lui applique les traitements normaux
de chemins DWARF et de séparation du débogage, puis vérifie le contenu installé.
La copie préparée et les GUI installées ont été lancées avec rendu logiciel,
thème générique, locale UTF-8 et avertissements Qt fatals, sur surfaces offscreen.
Le mode smoke utilise des données fictives ; il ne qualifie pas une authentification.

## Avis contradictoire et limites

Un auditeur séparé de la production a examiné les sources, comparé les payloads
et vérifié directement les signatures RPM. Son avis recommande le conditionnement
Linux dans les environnements documentés. Les cycles fonctionnels ont été exécutés
par la production ; l'auditeur n'a pas réinstallé ni exécuté les paquets.
Les deux rôles utilisent la même plateforme LLM : aucune indépendance
institutionnelle n'est revendiquée.

La cause physique précise de l'absence de sollicitation initialement rapportée
reste inconnue. Les corrections logicielles ne sont pas présentées comme une
validation physique positive. Une reconstruction bit pour bit et une procédure
entièrement rejouée sur un poste neuf ne sont pas établies par ces résultats.
La candidate 007 n'a pas reçu de statut « gold build ».
