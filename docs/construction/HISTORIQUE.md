# Historique de construction 004–007

Ce tableau décrit les traces de construction disponibles. Il ne remplace pas les sources figées de chaque version et n'étend pas rétrospectivement les validations.

| Candidate | GUI de référence / DEB | RPM natif | Limites et disponibilité des anciennes sources |
|---|---|---|---|
| 004 | Qt 6.6.3, GCC/GNAT 14 ; exécution Debian 13 avec Qt 6.8.2 | Fedora 45, Qt 6.11.2, GNAT 16 | Installation et diagnostic local GUI observés ; pas d'authentification matérielle. RPM lié à une API privée Qt 6.11 : pas de compatibilité binaire 6.6 démontrée pour ce RPM. Archives de sources historiques non retrouvées dans l'espace de travail actuel. |
| 005 | GUI Qt 6.6.3 ; moteurs GNAT 14 ; payload testé avec Qt Debian 6.8.2 | Fedora 45, Qt 6.11.2, GNAT 16 ; ajout du helper Ada et de la politique Polkit | Installation Debian complète non qualifiée : attribution d'un groupe système impossible dans l'isolation mono-UID utilisée. Aucun contournement de dépendances. RPM signé installé/testé/désinstallé ; dépendance privée Qt 6.11. Archives de sources historiques non retrouvées actuellement. |
| 006 | GUI Qt 6.4.2 / GCC 12 ; moteurs GNAT 12 ; Debian 12 | Moteurs GNAT 16 ; GUI de référence Qt 6.4, également exécutée avec Qt 6.11 | Changement de stratégie : même référence ancienne pour les deux formats. DEB installé dans une vraie VM ; désinstallation finale non exercée. Archives de sources et générés 006 retrouvées, mais non présentées comme exports publics assainis ou recette intégralement rejouable. |
| 007 | GUI Qt 6.4.2 / GCC 12 / Rust 1.100.1 ; moteurs GNAT 12 | Moteurs GNAT 16 ; build natif Qt 6.11.2 / Rust 1.100.0 ; livraison de la référence Qt 6.4 | Cycles finaux RPM signé et DEB vérifiés, y compris désinstallation. MD5 standard du DEB et témoin de corruption ; conservation DWARF avec entrées GDB facultatives vides. Préparation publique depuis poste vierge encore à valider. |

La présence d'une archive interne 006 ne garantit ni qu'elle est publiable telle quelle, ni qu'elle contient tout son environnement de compilation. Pour reconstruire une ancienne candidate, il faut son archive exacte, ses dépendances, son compilateur et ses sources générées correspondantes. Les commandes 007 ne doivent pas être rebaptisées 004 ou 005 pour combler les archives manquantes.

Les signatures doivent être vérifiées sur les fichiers concernés. Une signature de test historique, une signature maison ultérieure et une signature 007 sont des faits distincts. Aucune signature d'une candidate ne qualifie automatiquement une autre candidate.

Windows reste une cible future : aucun de ces paquets Linux, de leurs moteurs PAM ou de leurs tests n'établit une prise en charge Windows. Le terme « compatible Qt 6.4 » décrit la qualification Qt de la GUI ; il ne signifie pas que tous les RPM peuvent s'installer sur n'importe quelle distribution possédant Qt 6.4.
