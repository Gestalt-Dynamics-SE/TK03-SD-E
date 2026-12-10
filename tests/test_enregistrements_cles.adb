with Ada.Assertions;
with Ada.Characters.Latin_1;
with Ada.Strings;
with Ada.Strings.Fixed;
with Ada.Strings.Unbounded;
with Ada.Text_IO;
with Enregistrements_Cles;

procedure Test_Enregistrements_Cles is
   use Ada.Assertions;
   use Ada.Characters.Latin_1;
   use Ada.Strings.Unbounded;
   use Enregistrements_Cles;
   Nombre_Tests : Natural := 0;

   function Cle (Identifiant : String := "a2V5";
                 Nom : String := "alice";
                 Options : String := "+presence+pin") return String is
     (Nom & ":" & Identifiant & ",cHVi,es256," & Options);

   procedure Verifier (Condition : Boolean; Nom : String) is
   begin
      Assert (Condition, Nom);
      Nombre_Tests := Nombre_Tests + 1;
   end Verifier;

   procedure Verifier_Refus (R : Resultat; Attendu : Etat; Nom : String) is
   begin
      Verifier (R.Statut = Attendu, Nom & " : statut " & R.Statut'Image);
      Verifier (Length (R.Contenu) = 0 and then R.Nombre_Cles = 0,
                Nom & " : aucune sortie applicable sur refus");
   end Verifier_Refus;

   procedure Refuser (Texte : String; Attendu : Etat; Nom : String) is
   begin
      Verifier_Refus (Verifier_Enregistrement (Texte, "alice", Appui_PIN), Attendu, Nom);
   end Refuser;

   function Multi (Nombre : Positive) return String is
      Alphabet : constant String := "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
      Texte : Unbounded_String := To_Unbounded_String ("alice");
   begin
      for I in 1 .. Nombre loop
         Append (Texte, ":AAA" & Alphabet (I) & ",cHVi,es256,+presence+pin");
      end loop;
      return To_String (Texte);
   end Multi;
begin
   declare
      R : constant Resultat := Verifier_Enregistrement (Cle & CR & LF, "alice", Appui_PIN);
   begin
      Verifier (R.Statut = Valide and then R.Contenu = Cle and then R.Nombre_Cles = 1,
                "normalisation CRLF");
   end;
   Verifier (Verifier_Enregistrement (Cle & LF, "alice", Appui_PIN).Statut = Valide,
             "normalisation LF");
   Verifier (Verifier_Enregistrement (Cle (Options => "+presence"), "alice", Appui).Statut = Valide,
             "profil appui");
   declare
      Algorithmes : constant array (1 .. 5) of Unbounded_String :=
        [To_Unbounded_String ("ES256"), To_Unbounded_String ("eddsa"),
         To_Unbounded_String ("EDDSA"), To_Unbounded_String ("rs256"),
         To_Unbounded_String ("RS256")];
   begin
      for Algorithme of Algorithmes loop
         Verifier (Verifier_Enregistrement
                     ("alice:a2V5,cHVi," & To_String (Algorithme) & ",+presence+pin",
                      "alice", Appui_PIN).Statut = Valide, "algorithme pris en charge");
      end loop;
   end;
   Verifier (Verifier_Enregistrement (Cle ("YQ=="), "alice", Appui_PIN).Statut = Valide,
             "base64 padding deux");
   Verifier (Verifier_Enregistrement (Cle ("YWI="), "alice", Appui_PIN).Statut = Valide,
             "base64 padding un");
   declare
      Decale : String (42 .. 42 + Cle'Length - 1);
      Fichier : constant String := Cle (Nom => "bob") & LF;
      Donnees_Decalees : String (17 .. 17 + Fichier'Length - 1);
   begin
      Decale := Cle;
      Donnees_Decalees := Fichier;
      Verifier (Verifier_Enregistrement (Decale, "alice", Appui_PIN).Statut = Valide,
                "bornes chaine Ada non unitaires");
      Verifier (Ajouter_Cle (Donnees_Decalees, Decale, "alice", Appui_PIN).Contenu =
                  Fichier & Cle & LF, "bornes fichier Ada non unitaires");
   end;
   Refuser ("", Format_Invalide, "vide");
   Refuser (Cle & LF & LF, Format_Invalide, "deux lignes terminales");
   Refuser (Cle & CR, Format_Invalide, "CR isole");
   Refuser (Cle & NUL, Format_Invalide, "NUL");
   Refuser (Cle & LF & Cle, Format_Invalide, "injection compte");
   Refuser (Cle (Nom => "bob"), Utilisateur_Different, "mauvais compte");
   Refuser (Cle (Nom => "-alice"), Utilisateur_Invalide, "nom invalide");
   Refuser (Cle & ":a2V6,cHVi,es256,+presence+pin", Format_Invalide, "sortie outil multicredential");
   Refuser (Cle (""), Base64_Invalide, "handle vide");
   Refuser (Cle ("abc"), Base64_Invalide, "longueur base64");
   Refuser (Cle ("AB=="), Base64_Invalide, "bits padding non nuls");
   Refuser (Cle ("AAB="), Base64_Invalide, "bits padding un non nuls");
   Refuser (Cle ("A=AA"), Base64_Invalide, "padding interne");
   Refuser (Cle ("===="), Base64_Invalide, "padding sans donnees");
   Refuser (Cle ("AA__"), Base64_Invalide, "alphabet URL hors format");
   Refuser ("alice:a2V5,pub,es256,+presence+pin", Base64_Invalide, "publique invalide");
   Refuser ("alice:a2V5,cHVi,unknown,+presence+pin", Algorithme_Inconnu, "algorithme inconnu");
   Refuser (Cle (Options => "+presence"), Politique_Incompatible, "PIN absent");
   Refuser (Cle (Options => "+presence+verification"), Politique_Incompatible, "UV distinct du PIN");
   Refuser (Cle (Options => "+pin"), Politique_Incompatible, "presence absente");
   Refuser (Cle (Options => "+presence+pin+pin"), Politique_Incompatible, "option repetee");
   Refuser (Cle & ",extra", Format_Invalide, "champ additionnel");
   declare
      Trop_Long : constant String (1 .. Maximum_Enregistrement + 1) := [others => 'A'];
   begin
      Refuser (Trop_Long, Quota_Depasse, "quota sortie outil");
   end;
   declare
      R : constant Resultat := Ajouter_Cle ("", Cle, "alice", Appui_PIN);
   begin
      Verifier (R.Statut = Valide and then R.Contenu = Cle & LF and then R.Nombre_Cles = 1,
                "premiere cle");
   end;
   declare
      Avant : constant String := "# commentaire" & CR & LF &
        Cle (Nom => "bob") & CR & LF & Cle & CR & LF & Cle (Nom => "carol");
      Apres : constant String := "# commentaire" & CR & LF &
        Cle (Nom => "bob") & CR & LF & Cle & ":YXV0cmU=,cHVi,es256,+presence+pin" &
        CR & LF & Cle (Nom => "carol");
      R : constant Resultat := Ajouter_Cle (Avant, Cle ("YXV0cmU="), "alice", Appui_PIN);
   begin
      Verifier (R.Statut = Valide and then R.Contenu = Apres and then R.Nombre_Cles = 2,
                "preservation octets autres comptes et CRLF");
   end;
   declare
      Avant : constant String := Cle (Nom => "bob");
      R : constant Resultat := Ajouter_Cle (Avant, Cle, "alice", Appui_PIN);
   begin
      Verifier (R.Statut = Valide and then R.Contenu = Avant & LF & Cle & LF,
                "ajout compte apres ligne sans terminaison");
   end;
   Verifier_Refus (Ajouter_Cle (Cle, Cle, "alice", Appui_PIN), Doublon_Cle, "doublon strict");
   Verifier_Refus (Ajouter_Cle (Cle, "alice:a2V5,YQ==,es256,+presence+pin", "alice", Appui_PIN),
                  Doublon_Cle, "meme handle autre publique");
   Verifier_Refus (Ajouter_Cle (Cle & LF & Cle, Cle ("YXV0cmU="), "alice", Appui_PIN),
                  Doublon_Utilisateur, "compte repete");
   Verifier_Refus (Ajouter_Cle (Cle (Nom => "bob") & LF & Cle (Nom => "bob"), Cle, "alice", Appui_PIN),
                  Doublon_Utilisateur, "autre compte repete");
   Verifier_Refus (Ajouter_Cle (Cle (Nom => "bob") & ":a2V5,cHVi,es256,+presence+pin", Cle, "alice", Appui_PIN),
                  Doublon_Cle, "autre compte handle repete");
   Verifier_Refus (Ajouter_Cle ("ligne malformee" & LF & Cle, Cle ("YXV0cmU="), "alice", Appui_PIN),
                  Format_Invalide, "ne pas ignorer entree tierce malformee");
   Verifier_Refus (Ajouter_Cle (Cle (Nom => "bob", Options => "+presence"), Cle, "alice", Appui_PIN),
                  Politique_Incompatible, "autre compte mauvais profil");
   Verifier_Refus (Ajouter_Cle ("# commentaire" & NUL, Cle, "alice", Appui_PIN),
                  Format_Invalide, "commentaire NUL");
   Verifier_Refus (Ajouter_Cle (Multi (24), Cle, "alice", Appui_PIN),
                  Quota_Depasse, "25eme cle refusee");
   Verifier (Ajouter_Cle (Multi (23), Cle, "alice", Appui_PIN).Nombre_Cles = 24,
             "24eme cle acceptee");
   Verifier_Refus (Ajouter_Cle (Multi (25), Cle (Nom => "bob"), "bob", Appui_PIN),
                  Quota_Depasse, "ancien compte au dela quota");
   declare
      Texte : Unbounded_String;
   begin
      for I in 1 .. Maximum_Utilisateurs loop
         Append (Texte, Cle (Nom => "user" & Ada.Strings.Fixed.Trim (I'Image, Ada.Strings.Both)) & LF);
      end loop;
      Verifier_Refus (Ajouter_Cle (To_String (Texte), Cle, "alice", Appui_PIN),
                     Quota_Depasse, "quota utilisateurs");
   end;
   declare
      Trop_Long : constant String (1 .. Maximum_Donnees + 1) := [others => '#'];
      Plein : constant String (1 .. Maximum_Donnees) := [others => '#'];
   begin
      Verifier_Refus (Ajouter_Cle (Trop_Long, Cle, "alice", Appui_PIN),
                     Quota_Depasse, "quota entree fichier");
      Verifier_Refus (Ajouter_Cle (Plein, Cle, "alice", Appui_PIN),
                     Quota_Depasse, "quota sortie fichier");
   end;
   Ada.Text_IO.Put_Line ("Validation enregistrements :" & Nombre_Tests'Image & " assertions reussies.");
end Test_Enregistrements_Cles;
