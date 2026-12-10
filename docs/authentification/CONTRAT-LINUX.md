# Parcours d'authentification Linux — contrat d'implémentation

Reprise explicitement demandée le 25 novembre 2026 : implémenter le parcours
fonctionnel manquant. Ce contrat arrête AUT-01 à AUT-03 pour le développement ;
il ne vaut pas qualification matérielle ou autorisation de modifier l'hôte.

## Frontière et menace

GUI non privilégiée, helper Ada ponctuel de session à chemin installé fixe,
autorisé par Polkit auth_admin sans conservation d'autorisation. Identité du
compte dérivée de PKEXEC_UID seulement après vérification UID effectif root.
Un appelant non root ne peut obtenir cette autorité par variable d'environnement.
Un root déjà compromis est hors du périmètre. Le helper est propriétaire des
preuves et plans ; il refuse chemins, commandes ou contenu PAM arbitraires.
Les ressources protégées sont les clés publiques d'enrôlement, les piles PAM,
les sauvegardes et la disponibilité de l'authentification par mot de passe.

Attaquants considérés : GUI compromise, compte local non autorisé, périphérique
ou sortie d'outil malformés ; concurrence, interruption, journal incomplet,
fichiers substitués. Contrôles : paramètres énumérés, tailles/délais bornés,
openat sans suivi de liens, propriétaires et modes contrôlés, verrou exclusif,
préconditions de contenu, écritures atomiques et journal durable avant mutation.
Une confirmation GUI n'est jamais une preuve d'authentification.

## Premier parcours intégré

Comptes Linux locaux, profils appui et appui+PIN, service sudo uniquement pour
la première activation. Les piles partagées sont lues, jamais modifiées. Les
piles ou inclusions non comprises sont refusées. Clé alternative au mot de passe,
aucune annonce MFA obligatoire sur toutes les voies. Les autres services, SSH,
verrouillage automatique et Windows ne sont pas implicitement qualifiés.

Commandes fermées : enrôler un profil, tester une clé, tester le mot de passe,
préparer sudo, appliquer le plan courant, consulter/rétablir la dernière
transaction. Les destinations et paramètres pamu2fcfg/PAM sont calculés par Ada.
Origine fixe pam://sorry-dave-esc. Aucun PIN ou mot de passe dans argv/env/logs.
Le dialogue PAM est une conversation graphique explicite, réponse par canal
privé stdin ; une annulation ou déconnexion invalide la preuve.

Évolution approuvée le 10 décembre 2026 : le helper de session supervise l'appel
PAM dans un sous-processus du même exécutable Ada, au mode interne
`--pam-worker`. Le worker revalide l'identité et ne reçoit ni utilisateur,
service ni chemin arbitraire : il appelle uniquement `sorry-dave-esc-test`.
Le parent garde les autorisations, les plans, les preuves et les transactions.
Le worker n'écrit ni pile PAM ni journal. Le rapport interne est strict et borné ;
un succès exige un rapport natif cohérent, la fin du worker et un statut nul.

Pendant l'attente native, le parent continue de lire annulation et déconnexion.
Il arrête et récolte son enfant avant de restaurer le service temporaire et
d'émettre le résultat terminal. Une récolte non confirmée interdit de présenter
le nettoyage comme réussi et conserve la transaction pour récupération.
Annulation, délai et défaut de protocole sont distincts d'un code natif PAM.

## Plans, preuves et transactions

Un plan en mémoire appartient à une seule session et lie profil, compte,
contenu avant/après et toutes les dépendances PAM. Application unique ; changement
d'une dépendance ou d'un enrôlement invalide le plan et les preuves. Le moteur
n'accepte jamais un booléen de validation fourni par le client.

Une pile source reste limitée à 65 536 octets. L'événement JSON de prévisualisation
conserve intégralement avant et après ; son transport est borné à 1 048 576 octets,
y compris l'échappement et l'enveloppe. Cette borne couvre le majorant de six
octets JSON par octet pour les deux contenus, sans supprimer le contrôle de taille.
Les bancs de session valident les événements avec le parseur Rust du client livré.

Les tests de clé et mot de passe sont distincts. Un service PAM de test dédié
ne remplace pas l'essai du service réel. Une authentification polkit n'est pas
comptée comme secours. Ne jamais publier un état « vérifié » pour un test absent.

Le test du mot de passe charge une copie de la pile sudo initiale, sans notre
bloc FIDO2, avec ses inclusions et contrôles de compte. Il exige une conversation
secrète et un succès d'authentification et de compte. Le nom du service PAM reste
celui de test : les conditions dépendantes du service ou de l'appelant nécessitent
encore l'essai sudo réel. Une preuve expire après 180 secondes. Les empreintes
lient existence, contenu, mode, uid/gid et attributs étendus ; les dépendances
sont recontrôlées après le test et avant application.

La session est limitée à 900 secondes au total et à 128 commandes. Le superviseur
limite un appel PAM à 180 secondes, dans le budget restant en ménageant la fin de
session ; le worker possède aussi une alarme de 180 secondes en cas de disparition
brutale du parent. Une expiration brutale peut laisser une transaction à récupérer ;
elle n'est jamais assimilée à une restauration. Une réponse graphique malformée
invalide le canal ; le superviseur arrête son enfant avant le nettoyage.
Un `cancel` tardif après un résultat est ignoré sans produire un second résultat,
mais compte dans la limite de commandes. Une annulation n'annule pas une
transaction déjà terminée : la restauration reste une action distincte.

États : préparé en mémoire ; sauvegarde/journal durable ; écriture appliquée ;
vérification des octets ; effet d'authentification non vérifié ou vérifié dans
son contexte ; restauration terminée. Une interruption laisse un journal
récupérable et bloque les écritures suivantes tant que la reprise n'est pas
résolue. La restauration refuse toute modification extérieure et préserve les
attributs de sécurité. Une transaction de fichiers ne restaure pas le matériel.

## Validation

Données adversariales et racines fictives d'abord, puis PAM réel dans un rootfs
jetable autorisé, GUI→client→Ada. Aucun test matériel ni mutation PAM de l'hôte.
La qualification des clés physiques et du service réel sera explicitement
séparée de la compilation et des tests synthétiques.
