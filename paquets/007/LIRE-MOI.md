# Sorry-Dave-esc — livraison 007

Par Gestalt Dynamics-SE. Application Linux autonome en Ada et Rust, avec
interface Qt. Aucun Python nécessaire au programme.

## A — Utilisation

Sorry-Dave-esc permet d'enregistrer des clés FIDO2/U2F, de tester séparément la
clé et le mot de passe de secours, puis de préparer une configuration sudo.
Le profil appui utilise le contact ; le profil appui et PIN ajoute la vérification
du PIN. Le mot de passe demeure une voie de secours : il ne s'agit pas d'une
exigence de deux facteurs sur tous les chemins.

Choisir le paquet correspondant à son système : RPM pour Fedora 45 x86-64,
DEB pour Debian 12 amd64. Ouvrir le paquet avec le gestionnaire logiciel du
système, puis lancer **Sorry-Dave-esc** depuis le menu des applications.
Les dépendances sont déclarées dans les paquets ; leur gestionnaire doit les
résoudre. L'installation n'enrôle aucune clé et n'active aucune configuration PAM.
Si le gestionnaire ne connaît pas la clé maison du RPM, importer la clé publique
fournie en vérifiant l'empreinte indiquée plus bas ; conserver la vérification
des signatures.

Le parcours normal reste entièrement graphique :

1. Vérifier les prérequis et les périphériques signalés.
2. Ouvrir une session administrateur depuis l'application.
3. Enregistrer une clé pour le profil choisi, puis tester la clé et le mot de passe.
4. Prévisualiser le plan sudo, lire ses effets et confirmer seulement le plan voulu.
5. Vérifier le résultat présenté. Les preuves isolées ne valent pas une connexion
   réelle à tous les services de la machine.

**Annuler l'opération** demande l'arrêt de l'attente native. Le moteur attend
la fin de son sous-processus avant le nettoyage et le résultat. Une transaction
déjà terminée n'est pas annulée rétroactivement. **Restaurer** traite la dernière
transaction disponible : elle peut concerner un enrôlement, le service de test
ou sudo. Après une interruption brutale, plusieurs restaurations peuvent être
nécessaires ; le moteur refuse d'écraser une modification extérieure.

Le fond original fourni, les couleurs vert/magenta, le noir/ivoire et la console
inspirée de HAL sont embarqués. Les états de sécurité restent textuels.

La qualification locale couvre la construction, les erreurs, l'annulation,
la récupération et les cycles de conditionnement documentés. **Le parcours
positif avec une clé physique n'a pas été qualifié dans cette campagne.** Une
consigne de contact affichée ne prouve pas que le périphérique a été sollicité.
L'incident matériel initial n'est pas déclaré résolu sans cette observation.

## B — Technique

- GUI Rust/Qt Quick non privilégiée ; API Qt 6.4 minimum et compilation également
  vérifiée avec Qt 6.11. Le binaire de livraison est construit avec Qt 6.4.2.
- Moteur Ada autonome, diagnostic et accès de secours distincts de la GUI.
- Helper ponctuel autorisé par Polkit ; identité vérifiée et commandes fermées.
  Les preuves, les autorisations et les transactions restent dans Ada.
- PAM s'exécute dans un enfant du même helper, en mode interne fermé. Arrêt et
  récolte précèdent le rollback. Une récolte non confirmée impose la récupération.
- Budget PAM de 180 secondes et session de 900 secondes ; worker également borné
  en cas de mort brutale du parent. Aucun service applicatif permanent ni réseau.
- Piles sources limitées à 64 Kio ; événement JSON de plan complet borné à 1 Mio,
  sans troncature de l'avant/après. Entrées, sorties et files restent bornées.
- Transactions journalisées, préconditions recontrôlées, écritures atomiques par
  fichier et restauration contrôlée ; aucune promesse d'atomicité multi-fichiers.
- RPM : dépendances Fedora natives, dont GNAT 16. DEB : construction GNAT 12 et
  dépendances calculées nativement sous Debian 12. Qt 6.4 ne rend pas les paquets
  indépendants de glibc, GNAT ou de leur distribution cible.
- Trois exécutables de production, politique Polkit et lanceur ; aucune fixture
  PAM de test, aucun exécutable de simulation installé avec le produit.
- Les entrées facultatives d'auto-chargement Python du débogueur sont vidées sur
  la copie de livraison ; le code, les symboles et DWARF sont préservés. Les
  contrôles ELF et les deux runtimes Qt sont vérifiés sur cette copie exacte.

Les RPM utilisent l'identité de signature **Gestalts_Dynamics-SE**, empreinte :

`A87C 8411 2012 D057 368E 6007 EA38 15A1 91DA 30FB`

La clé publique accompagne le lot. `SHA256SUMS` permet de vérifier les fichiers
transférés ; la signature RPM et l'authentification matérielle sont des preuves
distinctes. Le DEB n'est pas présenté comme portant une signature RPM.

Le [résumé public de qualification](../../docs/QUALIFICATION-007.md) présente
les résultats, limites et verdicts. Les journaux internes ne sont pas publiés.
L'audit contradictoire du code
est séparé de sa production, sur la même plateforme LLM ; aucune certification
institutionnelle ni absence absolue de défauts n'est revendiquée.

Windows reste une cible de portage ; aucun exécutable Windows n'est livré.
Le propriétaire a demandé la publication de ce lot. La licence du projet
reste à décider ; aucune licence de réutilisation n'est déduite de sa mise en
ligne. Cette notice a été adaptée pour le dépôt public ; les quatre paquets
signés ou conditionnés restent identiques à la livraison 007.
