with Ada.Assertions;
with Ada.Directories;
with Ada.Strings.Unbounded;
with Ada.Text_IO;
with Conversation_Pam;
with Interfaces.C;
with Interfaces.C.Strings;

package body Conversation_Scenarios is
   package C renames Interfaces.C;
   package CS renames Interfaces.C.Strings;
   use Ada.Assertions;
   use Ada.Strings.Unbounded;
   use type CS.chars_ptr;

   function Creer_Dossier return String is
      function Dossier_Temporaire (Modele : in out C.char_array) return CS.chars_ptr
        with Import, Convention => C, External_Name => "mkdtemp";
      Modele : C.char_array := C.To_C ("/tmp/sorry-dave-pam-test-XXXXXX");
      Reponse : constant CS.chars_ptr := Dossier_Temporaire (Modele);
   begin
      if Reponse = CS.Null_Ptr then
         raise Program_Error with "Creation du dossier PAM fictif impossible";
      end if;
      return CS.Value (Reponse);
   end Creer_Dossier;

   --  Dossier privé créé avant l'instanciation ; jamais une configuration hôte.
   Repertoire : constant String := Creer_Dossier;
   Fichier_Service : constant String := Repertoire & "/sorry-dave-esc-test";
   type Mode_Reponse is
     (Normale, Annuler, Annuler_Deuxieme, Exception_Question,
      Longueur_Invalide, Nul_Interne, Mauvais_Secret, Exception_Information);
   Mode : Mode_Reponse := Normale;
   Nombre_Secrets : Natural := 0;
   Nombre_Publics : Natural := 0;
   Nombre_Infos : Natural := 0;
   Nombre_Assertions : Natural := 0;
   Infos : Unbounded_String;

   procedure Question
     (Message : String; Secret : Boolean; Reponse : out String;
      Dernier : out Natural; Annule : out Boolean)
   is
      Texte : constant String :=
        (if Secret then "FICTIF-PIN-89731" else "fictif-identifiant");
   begin
      Assert (Message = (if Secret then "Secret fictif demande" else "Identifiant fictif demande"),
              "Message de conversation inattendu");
      Reponse := [others => Character'Val (0)];
      Dernier := 0;
      Annule := False;
      if Secret then
         Nombre_Secrets := Nombre_Secrets + 1;
      else
         Nombre_Publics := Nombre_Publics + 1;
      end if;
      case Mode is
         when Annuler => Annule := True;
         when Annuler_Deuxieme => Annule := Secret and then Nombre_Secrets = 2;
         when Exception_Question => raise Program_Error with "Exception fictive question";
         when Longueur_Invalide =>
            Dernier := Reponse'Length + 1;
            return;
         when Nul_Interne =>
            Dernier := 3;
            Reponse (Reponse'First .. Reponse'First + 2) := ['a', Character'Val (0), 'b'];
            return;
         when Mauvais_Secret =>
            Dernier := 4;
            Reponse (Reponse'First .. Reponse'First + 3) := "faux";
            return;
         when Normale | Exception_Information => null;
      end case;
      if not Annule then
         Dernier := Texte'Length;
         Reponse (Reponse'First .. Reponse'First + Dernier - 1) := Texte;
      end if;
   end Question;

   procedure Information (Message : String) is
   begin
      if Mode = Exception_Information then
         raise Program_Error with "Exception fictive information";
      end if;
      Append (Infos, Message);
      Nombre_Infos := Nombre_Infos + 1;
   end Information;

   --  Handlers et instance au niveau bibliothèque : aucune closure/trampoline.
   package Pam is new Conversation_Pam
     (Repertoire_Configuration => Repertoire,
      Question => Question, Information => Information);

   procedure Verifier (Condition : Boolean; Nom : String) is
   begin
      Assert (Condition, Nom);
      Nombre_Assertions := Nombre_Assertions + 1;
   end Verifier;

   procedure Nettoyer is
   begin
      if Ada.Directories.Exists (Fichier_Service) then
         Ada.Directories.Delete_File (Fichier_Service);
      end if;
      Ada.Directories.Delete_Directory (Repertoire);
   end Nettoyer;

   procedure Executer (Module_Fictif : String) is
      Chemin_Module : constant String := Ada.Directories.Full_Name (Module_Fictif);

      function Essayer (Cas : String; Comportement : Mode_Reponse := Normale;
                        Compte : String := "account_ok") return Pam.Rapport
      is
         Fichier : Ada.Text_IO.File_Type;
         R : Pam.Rapport;
      begin
         Mode := Comportement;
         Nombre_Secrets := 0;
         Nombre_Publics := 0;
         Nombre_Infos := 0;
         Infos := Null_Unbounded_String;
         Ada.Text_IO.Create (Fichier, Ada.Text_IO.Out_File, Fichier_Service);
         Ada.Text_IO.Put_Line (Fichier, "auth required " & Chemin_Module & " " & Cas);
         Ada.Text_IO.Put_Line (Fichier, "account required " & Chemin_Module & " " & Compte);
         Ada.Text_IO.Close (Fichier);
         R := Pam.Authentifier ("sorry-dave-esc-test", "compte_fictif");
         Verifier (Ada.Strings.Unbounded.Index (Infos, "FICTIF-PIN-89731") = 0,
                   "Secret transmis au canal information");
         Verifier (Ada.Strings.Unbounded.Index (Infos, "fictif-identifiant") = 0,
                   "Reponse publique transmise au canal information");
         return R;
      end Essayer;

      procedure Refuser (Cas : String; Comportement : Mode_Reponse := Normale;
                         Code : Integer := 19; Secrets_Reussis : Natural := 0) is
         R : constant Pam.Rapport := Essayer (Cas, Comportement);
      begin
         Verifier (not R.Authentifie and then not R.Compte_Autorise and then R.Code = Code,
                   "Refus conversation fictive incorrect : " & Cas & " code" & R.Code'Image);
         Verifier (R.Questions_Secretes = Secrets_Reussis,
                   "Comptage questions effectivement repondues : " & Cas);
      end Refuser;
   begin
      --  Pas de syntaxe de configuration injectée via un chemin de module.
      for Lettre of Chemin_Module loop
         Assert (Lettre in '!' .. '~' and then Lettre /= '#', "Chemin module non representable");
      end loop;
      Assert (Ada.Directories.Exists (Chemin_Module), "Module fictif absent");
      declare
         R : constant Pam.Rapport := Essayer ("success");
      begin
         Verifier (R.Authentifie and then R.Compte_Autorise and then R.Code = 0,
                   "Succes fictif du dialogue mixte : code" & R.Code'Image &
                     " secrets" & Nombre_Secrets'Image & " infos" & Nombre_Infos'Image);
         Verifier (R.Questions_Secretes = 2 and then Nombre_Secrets = 2
                   and then Nombre_Publics = 1 and then Nombre_Infos = 2,
                   "Styles et comptages du dialogue mixte");
      end;
      Refuser ("secret", Annuler);
      Refuser ("success", Annuler_Deuxieme, Secrets_Reussis => 1);
      Refuser ("secret", Exception_Question);
      Refuser ("info", Exception_Information);
      Refuser ("secret", Longueur_Invalide);
      Refuser ("secret", Nul_Interne);
      Refuser ("secret", Mauvais_Secret, 7, Secrets_Reussis => 1);
      Refuser ("auth_error", Code => 7);
      Refuser ("zero");
      Refuser ("negative");
      Refuser ("too_many");
      Refuser ("null_entries");
      Refuser ("null_response");
      Refuser ("null_message");
      Refuser ("null_text");
      Refuser ("bad_style");
      Refuser ("bad_after_secret", Secrets_Reussis => 1);
      Refuser ("long_text");
      declare
         R : constant Pam.Rapport := Essayer ("max_messages");
      begin
         Verifier (R.Authentifie and then R.Compte_Autorise and then R.Code = 0
                   and then R.Questions_Secretes = 0 and then Nombre_Infos = 32,
                   "Borne autorisee 32 messages");
      end;
      declare
         R : constant Pam.Rapport := Essayer ("max_text");
      begin
         Verifier (R.Authentifie and then R.Compte_Autorise and then R.Code = 0
                   and then Nombre_Infos = 1 and then Length (Infos) = 4_096,
                   "Borne autorisee texte de 4096 octets");
      end;
      declare
         R : constant Pam.Rapport := Essayer ("success", Compte => "account_deny");
      begin
         Verifier (R.Authentifie and then not R.Compte_Autorise and then R.Code = 6,
                   "Authentification distincte autorisation compte");
      end;
      declare
         R : constant Pam.Rapport := Essayer ("success");
      begin
         Verifier (R.Authentifie and then R.Compte_Autorise and then R.Code = 0
                   and then R.Questions_Secretes = 2,
                   "Reprise apres erreurs et remise a zero compteurs");
      end;
      declare
         R : constant Pam.Rapport := Pam.Authentifier ("service_interdit", "compte_fictif");
         U : constant Pam.Rapport := Pam.Authentifier ("sorry-dave-esc-test", "bad:user");
      begin
         Verifier (not R.Authentifie and then not R.Compte_Autorise and then R.Code /= 0,
                   "Service non autorise refuse");
         Verifier (not U.Authentifie and then not U.Compte_Autorise and then U.Code /= 0,
                   "Identite malformee refusee");
      end;
      Nettoyer;
      Ada.Text_IO.Put_Line ("Conversation PAM fictive :" & Nombre_Assertions'Image &
                            " assertions reussies. Aucune preuve d'authentification reelle.");
   exception
      when others =>
         Nettoyer;
         raise;
   end Executer;
end Conversation_Scenarios;
