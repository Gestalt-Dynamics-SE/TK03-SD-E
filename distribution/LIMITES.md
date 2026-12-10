# Sorry-Dave-esc — candidate Linux locale

Le nom public et celui du paquet sont Sorry-Dave-esc et sorry-dave-esc.
Les noms techniques gestalt-fido2 et gd_fido2 sont conservés pour les contrats
internes. Retirer l'ancienne candidate gestalt-fido2 avant installation :
les deux paquets possèdent les mêmes chemins d'exécutables et sont en conflit.

Ce paquet contient la GUI Qt, le diagnostic Ada et le helper Ada
gd_fido2_auth. Sa politique Polkit exige une authentification administrateur
pour la session du helper. Le parcours d'enrôlement, de tests PAM et de
transaction sudo est borné par le moteur ; sa présence ne qualifie aucun
matériel ni service réel. L'installation du paquet n'active aucune pile PAM,
n'enrôle aucune clé et n'exécute pas le helper.

Les bibliothèques Qt, GNAT, C et C++ ne sont pas embarquées. Les rapports readelf
accompagnant l'archive identifient les dépendances directes et versions de symboles
des exécutables réellement copiés. Ils ne constituent pas une liste exhaustive
des plugins Qt et dépendances transitives nécessaires.

La cible source est Qt 6.11 avec compatibilité Qt >= 6.4. La recette RPM 007
associe la GUI de référence construite avec Qt 6.4 et les moteurs Ada Fedora
natifs ; les sources GUI sont également construites et testées avec Qt 6.11.
Les dépendances ELF du payload restent calculées réellement. La compatibilité
Qt ne signifie pas compatibilité avec toutes les versions de glibc ou GNAT.
La qualification de 007 doit être consignée séparément. Les preuves de 006
restent historiques et ne qualifient pas cette reconstruction.

Après extraction, ouvrir `usr/libexec/gestalt-fido2/gestalt-fido2` dans l'arbre
extrait. Le moteur doit rester à côté de la GUI. L'entrée .desktop utilise le
chemin d'installation absolu et ne sert pas de lanceur pour une archive déplacée.

La licence du projet reste à décider avant diffusion. Cette candidate n'est pas
une publication ni une qualification. Windows reste une cible de portage ; aucun
exécutable Windows n'est fourni par cette recette Linux.
