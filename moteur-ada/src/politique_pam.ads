with Ada.Strings.Unbounded;

--  Préparation en mémoire uniquement. Aucun accès fichier, privilège ou écriture.
--  Un plan accepté ne prouve ni authentification ni secours par mot de passe.
package Politique_Pam is
   use Ada.Strings.Unbounded;

   type Profil_Cle is (Touch, Pin);
   type Code_Resultat is
     (Plan_Prepare, Service_Interdit, Taille_Depassee, Syntaxe_Invalide,
      Bloc_Invalide, Regle_U2F_Externe, Controle_Inconnu, Module_Inconnu,
      Inclusion_Interdite, Inclusion_Indisponible, Cycle_Inclusions,
      Limite_Inclusions, Ancrage_Absent, Secours_Non_Reconnu);
   type Resultat is record
      Code : Code_Resultat := Syntaxe_Invalide;
      Texte : Unbounded_String;
   end record;

   type Lecture_Pam is record
      Disponible : Boolean := False;
      Contenu : Unbounded_String;
   end record;

   Origine : constant String := "pam://sorry-dave-esc";
   Marque_Debut : constant String := "# BEGIN Sorry-Dave-esc PAM v1";
   Marque_Fin : constant String := "# END Sorry-Dave-esc PAM v1";
   Taille_Max : constant := 65_536;
   Profondeur_Max : constant := 12;
   Lectures_Max : constant := 64;
   Total_Max : constant := 1_048_576;

   function Ligne_Cle (Profil : Profil_Cle) return String;
   --  Seul le bloc exact généré ici peut être retiré/remplacé. Les blocs anciens
   --  ou modifiés sont refusés : aucun contenu tiers n'est supprimé.
   function Retirer_Bloc (Contenu : String) return Resultat;
   --  Lire fournit des snapshots bornés validés par l'appelant (permissions,
   --  liens, identité). Il doit distinguer indisponible de fichier vide.
   --  Les exceptions du lecteur deviennent Inclusion_Indisponible.
   --  La présence structurelle de pam_unix/pam_sss est exigée mais ne prouve
   --  pas leur configuration, leur disponibilité ni un mot de passe utilisable.
   function Verifier_Inclusions
     (Service : String; Contenu : String;
      Lire : access function (Nom : String) return Lecture_Pam) return Resultat;
   function Preparer
     (Service : String; Contenu : String; Profil : Profil_Cle;
      Lire : access function (Nom : String) return Lecture_Pam) return Resultat;
end Politique_Pam;
