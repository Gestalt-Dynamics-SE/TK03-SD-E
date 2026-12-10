# Sorry-Dave-esc — TK03-SD-E

Application Linux autonome de gestion FIDO2/U2F et de configuration sudo,
par **Gestalt Dynamics-SE**. Moteur **Ada**, interface et client **Rust / Qt Quick**.
Le mot de passe reste le secours par défaut. La GUI est l'entrée principale ;
la CLI est réservée au diagnostic et à la récupération.

## Livraison disponible

La version déposée est **0.1.0, candidate007**, construite le 10 décembre 2026.

| Système | Paquet |
|---|---|
| Fedora 45 x86-64 | [RPM principal signé](paquets/007/rpm/sorry-dave-esc-0.1.0-0.candidate007.fc45.x86_64.rpm) |
| Debian 12 amd64 | [DEB](paquets/007/deb/sorry-dave-esc_0.1.0~candidate007_amd64.deb) |
| Débogage Fedora | [debuginfo signé](paquets/007/rpm/sorry-dave-esc-debuginfo-0.1.0-0.candidate007.fc45.x86_64.rpm), [debugsource signé](paquets/007/rpm/sorry-dave-esc-debugsource-0.1.0-0.candidate007.fc45.x86_64.rpm) |

[Présentation et utilisation — volets utilisateur et technique](paquets/007/LIRE-MOI.md)
· [Sommes SHA-256](paquets/007/SHA256SUMS)
· [Clé publique de signature](paquets/007/Gestalts_Dynamics-SE-RPM.asc).

Identité de signature : **Gestalts_Dynamics-SE**,
`A87C84112012D057368E6007EA3815A191DA30FB`.
Les trois signatures RPM couvrent les exemplaires présents dans ce dépôt.
Le DEB n'est pas présenté comme signé par RPM.

## Ce que réalise le programme

- Inventaire préliminaire et enrôlement de clés, profils appui ou appui avec PIN.
- Tests PAM séparés de la clé et du mot de passe, avec contrôle du compte.
- Prévisualisation complète avant/après de la configuration sudo.
- Application sous autorisation Polkit, avec preuves fraîches et préconditions
  vérifiées dans le moteur Ada.
- Transactions journalisées, annulation d'une attente native et restauration.

L'appel PAM s'exécute dans un sous-processus Ada supervisé ; le parent garde les
autorisations et le journal. Arrêt et récolte précèdent le nettoyage. Une consigne
de contact affichée ne prouve pas une sollicitation matérielle réussie.
La fermeture de la GUI ne signifie pas qu'une configuration antérieure a été
restaurée. Les états et erreurs restent textuels, indépendants du thème HAL.

Le lancement normal n'utilise pas de données de démonstration. Le mode explicite
`--smoke-test` est réservé aux contrôles de présentation avec données fictives.
L'installation des paquets n'active aucune pile PAM et n'enrôle aucune clé.

## Construire et vérifier

[Index des procédures, dépendances et versions](docs/construction/README.md).
Le plancher d'API est **Qt 6.4** ; le développement est également vérifié avec
**Qt 6.11.2**. La GUI des paquets 007 est construite avec **Qt 6.4.2**, puis
éprouvée avec les deux runtimes. Compiler seulement avec Qt 6.11 ne démontre
pas une compatibilité binaire avec Qt 6.4.

Les paquets restent liés à leur distribution : **GNAT 16 pour le RPM Fedora**,
**GNAT 12 pour le DEB Debian**, avec leurs dépendances ELF réelles.
Les versions des bibliothèques Rust sont verrouillées par `Cargo.lock` ; la sélection de toolchain
`stable` reste distincte d'un verrouillage du compilateur.

Les commandes de construction, d'assemblage et de vérification sont séparées des
essais qui authentifient ou écrivent une configuration. Ne pas lancer ces derniers
sur le poste utilisé au quotidien : les bancs documentés utilisent des racines
jetables ou des machines virtuelles dédiées.

## Portée de la validation

19 tests client Rust, 4 tests GUI, contrôles Ada, 8 scénarios de supervision et
5 parcours PTY ont passé les contrôles de la recette 007. Les cycles RPM et DEB
ont vérifié installation, contenu, lancement non privilégié, refus du worker et
désinstallation dans les environnements documentés. Le DEB comporte les six
sommes de contrôle standard et leur détection de corruption a été éprouvée.

[Résumé public de qualification et provenance](docs/QUALIFICATION-007.md).
Le conditionnement Linux a reçu un avis contradictoire favorable dans ce
périmètre. **Une authentification positive avec une clé physique et le parcours
graphique privilégié complet ne sont pas établis par cette campagne.**
Windows reste une cible de portage ; aucun exécutable Windows n'est livré.

## Gold build

Le responsable a fourni l'exemple KMCD : un Gold est une compilation personnelle
optimisée pour le CPU de sa machine, avec une portabilité volontairement limitée.
L'[adaptation Ada/Rust/Qt](docs/construction/GOLDBUILD.md) est documentée ; aucun
profil ni paquet Gold Sorry-Dave-esc n'est encore construit ou qualifié.
La 007 générique n'est pas renommée « gold » et aucun gain n'est annoncé sans mesure.

## Licence

La licence propre au projet n'a pas encore été arrêtée. Aucune licence MIT, GPL
ou autre n'est déduite des licences des dépendances ; celles-ci conservent leurs
conditions respectives. La recette RPM conserve `LicenseRef-UNDECIDED`.
