with Ada.Strings.Unbounded;

package Enregistrements_Cles is
   --  Transformations en mémoire uniquement : aucune lecture de compte, fichier,
   --  clé ou PAM. Valide signifie format cohérent, jamais authentification réussie.
   type Profil is (Appui, Appui_PIN);
   type Etat is
     (Valide, Utilisateur_Invalide, Utilisateur_Different, Format_Invalide,
      Base64_Invalide, Algorithme_Inconnu, Politique_Incompatible,
      Doublon_Cle, Doublon_Utilisateur, Quota_Depasse);

   Maximum_Cles : constant := 24;
   Maximum_Utilisateurs : constant := 1_024;
   Maximum_Enregistrement : constant := 16_384;
   Maximum_Donnees : constant := 1_048_576;

   type Resultat is record
      Statut : Etat := Format_Invalide;
      Contenu : Ada.Strings.Unbounded.Unbounded_String;
      Nombre_Cles : Natural := 0;
   end record;

   --  Une seule entrée username:handle,pubkey,algorithme,options.
   --  Accepte zéro ou une terminaison LF/CRLF ; refuse les lignes supplémentaires.
   --  Base64 standard canonique avec padding ; algorithmes es256/eddsa/rs256,
   --  casse entièrement minuscule ou majuscule. Ne vérifie pas la cryptographie.
   --  Options exactes : +presence ou +presence+pin selon le profil.
   --  La syntaxe du nom est vérifiée, pas l'existence ni les droits du compte.
   function Verifier_Enregistrement
     (Enregistrement, Utilisateur : String; Politique : Profil) return Resultat;

   --  Valide tout le fichier de profil avant de proposer un nouveau contenu.
   --  Lignes vides et commentaires ASCII commençant par # conservés ; autres
   --  lignes malformées refusées. Utilisateurs répétés et handles répétés dans
   --  une ligne refusés. Le doublon nouveau est également un refus explicite.
   --  Les autres lignes sont conservées octet pour octet. Une séparation LF est
   --  ajoutée si un nouveau compte suit une dernière ligne sans fin de ligne.
   --  Contenu reste vide et Nombre_Cles zéro pour tout refus : rien à appliquer.
   function Ajouter_Cle
     (Donnees, Enregistrement, Utilisateur : String;
      Politique : Profil) return Resultat;
end Enregistrements_Cles;
