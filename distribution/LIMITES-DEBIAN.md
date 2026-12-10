# Sorry-Dave-esc — candidate Debian 12 (Bookworm)

GUI Rust/Qt compilée avec Qt 6.4.2 et GCC 12, puis vérifiée avec Qt 6.4 et Qt 6.11.
Moteurs Ada construits avec GNAT 12 pour Debian 12. Le paquet utilise les
bibliothèques système, sans embarquer de Python ni de SDK. Les résultats
propres à la candidate 007 doivent être acquis séparément ; les résultats de
006 ne qualifient pas cette reconstruction.

Cette candidate conserve le diagnostic et ajoute le helper gd_fido2_auth avec
sa politique Polkit. Les trois exécutables restent côte à côte. L'installation
n'exécute pas le helper, n'enrôle pas de clé et n'active aucune pile PAM.
Le parcours privilégié borné concerne l'enrôlement, les tests et les transactions
sudo ; son implémentation et ses essais isolés ne qualifient ni clé matérielle,
ni connexion réelle, ni secours sur une machine utilisateur.

L'installation et le test de démonstration doivent être vérifiés dans un système
de fichiers Debian isolé, avec lancement GUI non privilégié ; leur état courant
est consigné dans preuves/paquets. Ce contrôle ne qualifie
pas une session KDE réelle, toutes les distributions DEB ni Windows.

La licence du projet reste à décider avant publication. Le nom public est
Sorry-Dave-esc ; les exécutables gestalt-fido2, gd_fido2 et gd_fido2_auth restent
côte à côte sous /usr/libexec/gestalt-fido2. Le binaire contient des informations
de débogage pour conserver les preuves de cette candidate.
