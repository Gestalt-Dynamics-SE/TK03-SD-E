with Ada.Environment_Variables;
with Ada.Exceptions;
with Ada.Strings.Unbounded;
with Ada.Strings.Fixed;
with Ada.Real_Time;
with Ada.Unchecked_Conversion;
with Interfaces.C;
with Interfaces.C.Strings;
with System;
with GNAT.SHA256;
with Dialogue_Moteur;
with Pam_Supervise;
with Enregistrements_Cles;
with Enrolement_Outil;
with Politique_Pam;
with Stockage_Protege;
package body Session_Authentification is
   use Ada.Strings.Unbounded;
   use Ada.Real_Time;
   use type Interfaces.C.unsigned;
   use type Interfaces.C.Strings.chars_ptr;
   use type System.Address;
   use type Enregistrements_Cles.Etat;
   use type Politique_Pam.Code_Resultat;
   package Stock renames Stockage_Protege;
   package D renames Dialogue_Moteur;
   package Pam renames Pam_Supervise;
   function UID_Effectif return Interfaces.C.unsigned
     with Import, Convention => C, External_Name => "geteuid";
   function Alarme (Secondes : Interfaces.C.unsigned) return Interfaces.C.unsigned
     with Import, Convention => C, External_Name => "alarm";
   type Compte_C is record
      Nom, Mot_Depasse : Interfaces.C.Strings.chars_ptr;
      UID, GID : Interfaces.C.unsigned;
      Commentaire, Dossier, Shell : Interfaces.C.Strings.chars_ptr;
   end record with Convention => C;
   type Compte_Access is access all Compte_C;
   function Trouver_Compte (UID : Interfaces.C.unsigned) return System.Address
     with Import, Convention => C, External_Name => "getpwuid";
   function Vers_Compte is new Ada.Unchecked_Conversion (System.Address, Compte_Access);
   function Longueur (S : Interfaces.C.Strings.chars_ptr; Max : Interfaces.C.size_t)
     return Interfaces.C.size_t
     with Import, Convention => C, External_Name => "strnlen";

   function Utilisateur_Appelant return String is
      Texte : constant String := Ada.Environment_Variables.Value ("PKEXEC_UID", "");
      UID : Interfaces.C.unsigned;
      Adresse : System.Address;
   begin
      if UID_Effectif /= 0 or else Texte'Length not in 1 .. 10 then
         raise Stock.Refus with "Cette session exige une autorisation administrateur Polkit.";
      end if;
      for C of Texte loop
         if C not in '0' .. '9' then
            raise Stock.Refus with "Identité de l'appelant invalide.";
         end if;
      end loop;
      UID := Interfaces.C.unsigned'Value (Texte);
      if UID = 0 then
         raise Stock.Refus with "L'enrôlement du compte root est refusé.";
      end if;
      Adresse := Trouver_Compte (UID);
      if Adresse = System.Null_Address or else Vers_Compte (Adresse).Nom = Interfaces.C.Strings.Null_Ptr
        or else Longueur (Vers_Compte (Adresse).Nom, 65) not in 1 .. 64
      then
         raise Stock.Refus with "Compte local indisponible.";
      end if;
      declare
         Nom : constant String := Interfaces.C.Strings.Value (Vers_Compte (Adresse).Nom);
      begin
         for C of Nom loop
            if C not in 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '_' | '-' | '.' then
               raise Stock.Refus with "Nom de compte non pris en charge.";
            end if;
         end loop;
         return Nom;
      end;
   end Utilisateur_Appelant;

   procedure Executer (Restaurer_Seulement : Boolean := False) is
      C : Stock.Context;
      Ouvert : Boolean := False;
      Utilisateur : constant String := Utilisateur_Appelant;
      Cle_Verifiee, Mot_Verifie : Boolean := False;
      Profil_Verifie : Boolean := False; -- False=appui, True=PIN
      Hash_Cle : Unbounded_String;
      Hash_Secours : Unbounded_String;
      Date_Cle, Date_Mot : Time := Time_First;
      Plan : Unbounded_String;
      Jeton : Unbounded_String;
      Avant : Stock.Snapshot;
      Profil_Plan : Boolean := False;
      type Liste_Snapshots is array (Stock.Inclusion) of Stock.Snapshot;
      type Liste_Utilises is array (Stock.Inclusion) of Boolean;
      Dependances : Liste_Snapshots;
      Utilises : Liste_Utilises := [others => False];
      Date_Plan : Time := Time_First;
      Dernier_Succes : Boolean := False;
      Message_Resultat, Statut_Resultat : Unbounded_String;
      Limite_Session : constant Time := Clock + Seconds (900);
      Nombre_Commandes : Natural := 0;
      Ignore : Interfaces.C.unsigned;
      LF : constant Character := Character'Val (10);
      function Cible (PIN : Boolean) return Stock.Target is
        (if PIN then Stock.Pin_Keys else Stock.Touch_Keys);
      function Profil (PIN : Boolean) return Enregistrements_Cles.Profil is
        (if PIN then Enregistrements_Cles.Appui_PIN else Enregistrements_Cles.Appui);
      function Politique (PIN : Boolean) return Politique_Pam.Profil_Cle is
        (if PIN then Politique_Pam.Pin else Politique_Pam.Touch);
      function Booleen (B : Boolean) return String is (if B then "true" else "false");
      function Delai_Restant return Interfaces.C.unsigned is
         Maintenant : constant Time := Clock;
      begin
         if Maintenant >= Limite_Session then
            raise D.Interrompu;
         end if;
         return Interfaces.C.unsigned
           (Integer'Max (1, Integer (To_Duration (Limite_Session - Maintenant))));
      end Delai_Restant;
      procedure Invalider is
      begin
         Jeton := Null_Unbounded_String;
         Plan := Null_Unbounded_String;
      end Invalider;
      procedure Resultat (Message : String; Statut : String := "error") is
      begin
         Dernier_Succes := Statut = "ok";
         Message_Resultat := To_Unbounded_String (Message);
         Statut_Resultat := To_Unbounded_String (Statut);
      end Resultat;
      procedure Publier_Resultat is
      begin
         D.Evenement ("result", To_String (Message_Resultat),
                      """status"":" & D.Citer (To_String (Statut_Resultat)));
      end Publier_Resultat;
      function Empreinte_Secours return String is
         H : GNAT.SHA256.Context := GNAT.SHA256.Initial_Context;
      begin
         GNAT.SHA256.Update (H, Stock.Fingerprint (Stock.Read (C, Stock.Pam_Sudo)));
         for Item in Stock.Inclusion loop
            GNAT.SHA256.Update (H, Stock.Fingerprint (Stock.Read_Inclusion (C, Item)));
         end loop;
         return GNAT.SHA256.Digest (H);
      end Empreinte_Secours;
      function Applique return Boolean is
         S : constant Stock.Snapshot := Stock.Read (C, Stock.Pam_Sudo);
         R : constant Politique_Pam.Resultat := Politique_Pam.Retirer_Bloc (Stock.Content (S));
      begin
         return R.Code = Politique_Pam.Plan_Prepare
           and then Ada.Strings.Fixed.Index (Stock.Content (S), Politique_Pam.Marque_Debut) > 0;
      end Applique;
      procedure Etat is
      begin
         Cle_Verifiee := Cle_Verifiee
           and then Clock - Date_Cle <= Seconds (180)
           and then To_String (Hash_Cle) = Stock.Fingerprint (Stock.Read (C, Cible (Profil_Verifie)));
         Mot_Verifie := Mot_Verifie and then Clock - Date_Mot <= Seconds (180)
           and then To_String (Hash_Secours) = Empreinte_Secours;
         D.Evenement
           ("state", "Preuves de tests PAM isolés, distinctes de la connexion réelle.",
            """key_tested"":" & Booleen (Cle_Verifiee and then Clock - Date_Cle <= Seconds (180))
            & ",""password_tested"":" & Booleen (Mot_Verifie and then Clock - Date_Mot <= Seconds (180))
            & ",""applied"":" & Booleen (Applique));
      end Etat;
      function Tester (Configuration : String) return Pam.Rapport is
         Initial : constant Stock.Snapshot := Stock.Read (C, Stock.Pam_Test);
         Id : Stock.Transaction_Id;
         R : Pam.Rapport;
      begin
         if Stock.Exists (Initial) then
            raise Stock.Refus with "Service de test existant : restauration requise avant de continuer.";
         end if;
         Id := Stock.Apply (C, Stock.Pam_Test, Initial, Configuration);
         begin
            -- Cooperative cancellation precedes the session's last-resort alarm.
            R := Pam.Authentifier (Limite_Session - Seconds (1));
         exception
            when Pam.Recolte_Impossible =>
               raise Stock.Refus with "Arrêt du processus PAM non confirmé : récupération requise, service temporaire conservé.";
            when others =>
               Stock.Rollback (C, Id);
               raise;
         end;
         Stock.Rollback (C, Id);
         Ignore := Alarme (Delai_Restant);
         case R.Fin is
            when Pam.Rapport_Natif => null;
            when Pam.Annulation => raise Stock.Refus with "Appel PAM annulé ; processus arrêté et service temporaire restauré.";
            when Pam.Delai_Ecoule => raise Stock.Refus with "Délai PAM atteint ; processus arrêté et service temporaire restauré.";
            when Pam.Protocole_Refuse => raise Stock.Refus with "Rapport PAM absent ou invalide ; processus arrêté et service temporaire restauré.";
         end case;
         return R;
      end Tester;
      function Lire_Inclusion (Nom : String) return Politique_Pam.Lecture_Pam is
         Item : Stock.Inclusion;
      begin
         if Nom = "system-auth" then Item := Stock.System_Auth;
         elsif Nom = "password-auth" then Item := Stock.Password_Auth;
         elsif Nom = "common-auth" then Item := Stock.Common_Auth;
         elsif Nom = "common-account" then Item := Stock.Common_Account;
         elsif Nom = "common-session" then Item := Stock.Common_Session;
         elsif Nom = "common-session-noninteractive" then Item := Stock.Common_Session_Noninteractive;
         elsif Nom = "common-password" then Item := Stock.Common_Password;
         else return (False, Null_Unbounded_String);
         end if;
         Dependances (Item) := Stock.Read_Inclusion (C, Item);
         Utilises (Item) := True;
         return (Stock.Exists (Dependances (Item)), To_Unbounded_String (Stock.Content (Dependances (Item))));
      end Lire_Inclusion;
      function Verifier_Mot_Depasse return Boolean is
         Source : Stock.Snapshot := Stock.Read (C, Stock.Pam_Sudo);
         Nettoyee, Controle : Politique_Pam.Resultat;
         R : Pam.Rapport;
         Empreinte_Avant : constant String := Empreinte_Secours;
      begin
         if not Stock.Exists (Source) then
            Source := Stock.Read_Inclusion (C, Stock.Vendor_Sudo);
         end if;
         Nettoyee := Politique_Pam.Retirer_Bloc (Stock.Content (Source));
         if Nettoyee.Code /= Politique_Pam.Plan_Prepare then
            raise Stock.Refus with "Pile sudo non reconnue pour le test du secours.";
         end if;
         Controle := Politique_Pam.Preparer
           ("sudo", To_String (Nettoyee.Texte), Politique_Pam.Touch, Lire_Inclusion'Access);
         if Controle.Code /= Politique_Pam.Plan_Prepare then
            raise Stock.Refus with "Pile de secours sudo refusée par l'analyse de politique.";
         end if;
         -- Exercise the original sudo stack, including account checks, with only
         -- our optional key rule removed. PAM_SERVICE remains the isolated test
         -- service: this does not certify an actual sudo invocation.
         R := Tester (To_String (Nettoyee.Texte));
         if Empreinte_Avant /= Empreinte_Secours then
            raise Stock.Refus with "La pile de secours a changé pendant le test.";
         end if;
         Hash_Secours := To_Unbounded_String (Empreinte_Avant);
         return R.Authentifie and R.Compte_Autorise and R.Questions_Secretes > 0;
      end Verifier_Mot_Depasse;
      procedure Preparer (PIN : Boolean) is
         Source : Unbounded_String;
         R : Politique_Pam.Resultat;
         H : GNAT.SHA256.Context := GNAT.SHA256.Initial_Context;
      begin
         Invalider;
         Utilises := [others => False];
         Avant := Stock.Read (C, Stock.Pam_Sudo);
         Source := To_Unbounded_String (Stock.Content (Avant));
         if not Stock.Exists (Avant) then
            Dependances (Stock.Vendor_Sudo) := Stock.Read_Inclusion (C, Stock.Vendor_Sudo);
            Utilises (Stock.Vendor_Sudo) := True;
            Source := To_Unbounded_String (Stock.Content (Dependances (Stock.Vendor_Sudo)));
         end if;
         R := Politique_Pam.Preparer ("sudo", To_String (Source), Politique (PIN), Lire_Inclusion'Access);
         if R.Code /= Politique_Pam.Plan_Prepare then
            Resultat ("Pile PAM refusée : " & Politique_Pam.Code_Resultat'Image (R.Code));
            return;
         end if;
         if Stock.Exists (Avant) and then Stock.Content (Avant) = To_String (R.Texte) then
            Resultat ("Ce profil sudo est déjà configuré. Aucune écriture ni nouvelle transaction ; la restauration précédente reste disponible.", "ok");
            return;
         end if;
         Plan := R.Texte;
         Profil_Plan := PIN;
         Date_Plan := Clock;
         GNAT.SHA256.Update (H, Utilisateur & Boolean'Image (PIN) & Stock.Fingerprint (Avant) & To_String (Plan));
         for Item in Stock.Inclusion loop
            if Utilises (Item) then GNAT.SHA256.Update (H, Stock.Fingerprint (Dependances (Item))); end if;
         end loop;
         Jeton := To_Unbounded_String (GNAT.SHA256.Digest (H));
         D.Evenement
           ("plan", "Service : sudo. Clé alternative au mot de passe, pas MFA obligatoire." & LF
            & "Sauvegarde et retour arrière contrôlés. Tests clé et mot de passe requis avant application." & LF
            & "--- Avant ---" & LF & To_String (Source) & LF & "--- Après ---" & LF & To_String (Plan),
            """plan"":" & D.Citer (To_String (Jeton)));
         Resultat ("Prévisualisation préparée. Aucun fichier PAM modifié.", "ok");
      end Preparer;
      procedure Appliquer (Demande : String) is
         Id : Stock.Transaction_Id;
         Secours : Boolean := False;
      begin
         if Length (Jeton) /= 64 or else Demande /= To_String (Jeton)
           or else Clock - Date_Plan > Seconds (180)
           or else not Cle_Verifiee or else not Mot_Verifie
           or else Clock - Date_Cle > Seconds (180) or else Clock - Date_Mot > Seconds (180)
           or else Profil_Verifie /= Profil_Plan
           or else To_String (Hash_Secours) /= Empreinte_Secours
           or else To_String (Hash_Cle) /= Stock.Fingerprint (Stock.Read (C, Cible (Profil_Plan)))
         then
            Invalider;
            raise Stock.Refus with "Plan ou preuves absents, périmés ou modifiés. Refaire les tests et la prévisualisation.";
         end if;
         for Item in Stock.Inclusion loop
            if Utilises (Item) and then Stock.Fingerprint (Dependances (Item)) /= Stock.Fingerprint (Stock.Read_Inclusion (C, Item)) then
               Invalider;
               raise Stock.Refus with "Une dépendance PAM a changé après la prévisualisation.";
            end if;
         end loop;
         Id := Stock.Apply (C, Stock.Pam_Sudo, Avant, To_String (Plan));
         Invalider;
         Mot_Verifie := False;
         -- Recheck the original sudo stack without the newly added FIDO rule.
         begin
            Secours := Verifier_Mot_Depasse;
         exception
            when others =>
               -- A failed temporary-service cleanup must be recovered first.
               -- Never roll back a different or newer transaction blindly.
               if Stock.Latest (C) = Id then
                  Stock.Rollback (C, Id);
                  raise Stock.Refus with "Contrôle du secours interrompu ; configuration sudo restaurée.";
               end if;
               raise Stock.Refus with "Contrôle interrompu et restauration incomplète : restaurer les dernières transactions avant de poursuivre.";
         end;
         if not Secours then
            Stock.Rollback (C, Id);
            Mot_Verifie := False;
            raise Stock.Refus with "Secours mot de passe non confirmé après application ; configuration restaurée.";
         end if;
         Mot_Verifie := True;
         Date_Mot := Clock;
         Resultat ("Configuration sudo appliquée, mot de passe local vérifié. Connexion sudo réelle encore à vérifier ; restauration disponible.", "partial");
      end Appliquer;
      procedure Commande (Ligne : String) is
         PIN : Boolean;
      begin
         --  Applied in the file journal does not mean the PAM operation ended.
         --  A surviving temporary service identifies an interrupted test and
         --  must not be buried beneath a new enrollment transaction.
         if Ligne /= "status" and then Ligne /= "rollback"
           and then Stock.Exists (Stock.Read (C, Stock.Pam_Test))
         then
            raise Stock.Refus with
              "Test PAM interrompu ou service de test existant : restauration requise avant toute nouvelle opération.";
         end if;
         if Ligne = "status" then
            Resultat ("Dernière transaction : " & Stock.Latest (C), "ok");
         elsif Ligne = "rollback" then
            declare
               Id : constant String := Stock.Latest (C);
            begin
               if Id'Length /= 32 then raise Stock.Refus with "Aucune transaction à restaurer."; end if;
               Stock.Rollback (C, Id);
               Invalider;
               Cle_Verifiee := False;
               Mot_Verifie := False;
               Resultat ("Dernière transaction restaurée et contenu vérifié.", "ok");
            end;
         elsif Ligne = "test-password" then
            Invalider;
            Mot_Verifie := False;
            Mot_Verifie := Verifier_Mot_Depasse;
            Date_Mot := Clock;
            Resultat
              ((if Mot_Verifie then "Mot de passe du compte local vérifié dans la pile dédiée."
                else "Vérification du mot de passe refusée ou annulée."),
               (if Mot_Verifie then "ok" else "error"));
         elsif Ligne = "enroll touch" or Ligne = "enroll pin" then
            PIN := Ligne = "enroll pin";
            Invalider;
            Cle_Verifiee := False;
            Mot_Verifie := False;
            declare
               S : constant Stock.Snapshot := Stock.Read (C, Cible (PIN));
               E : constant Enrolement_Outil.Resultat := Enrolement_Outil.Executer (Utilisateur, Profil (PIN));
               R : Enregistrements_Cles.Resultat;
               Id : Stock.Transaction_Id;
            begin
               if not E.Reussi then
                  raise Stock.Refus with "Enrôlement interrompu, refusé ou outil indisponible. Aucun enregistrement appliqué.";
               end if;
               R := Enregistrements_Cles.Ajouter_Cle (Stock.Content (S), To_String (E.Enregistrement), Utilisateur, Profil (PIN));
               if R.Statut /= Enregistrements_Cles.Valide then
                  raise Stock.Refus with "Enregistrement refusé : " & Enregistrements_Cles.Etat'Image (R.Statut);
               end if;
               Id := Stock.Apply (C, Cible (PIN), S, To_String (R.Contenu));
               Resultat ("Clé enregistrée. Test d'authentification à effectuer. Transaction " & Id, "ok");
            end;
         elsif Ligne = "test-key touch" or Ligne = "test-key pin" then
            PIN := Ligne = "test-key pin";
            Invalider;
            Cle_Verifiee := False;
            declare
               S : constant Stock.Snapshot := Stock.Read (C, Cible (PIN));
               Regle : constant String := Politique_Pam.Ligne_Cle (Politique (PIN));
               R : Pam.Rapport;
            begin
               if not Stock.Exists (S) then raise Stock.Refus with "Aucun fichier de clés pour ce profil."; end if;
               R := Tester ("#%PAM-1.0" & LF & "auth required" & Regle (16 .. Regle'Last)
                            & LF & "account required pam_permit.so" & LF);
               Cle_Verifiee := R.Authentifie and R.Compte_Autorise;
               Date_Cle := Clock;
               Profil_Verifie := PIN;
               Hash_Cle := To_Unbounded_String (Stock.Fingerprint (S));
               Resultat
                 ((if Cle_Verifiee then "Authentification de la clé réussie dans la pile PAM isolée."
                   else "Échec du test de la clé : code PAM" & R.Code'Image
                     & "; authentification " & (if R.Authentifie then "validée" else "non validée")
                     & "; compte " & (if R.Compte_Autorise then "validé." else "non validé.")
                     & " Une consigne de contact ne prouve pas une sollicitation matérielle."),
                  (if Cle_Verifiee then "ok" else "error"));
            end;
         elsif Ligne = "plan touch" or Ligne = "plan pin" then
            Preparer (Ligne = "plan pin");
         elsif Ligne'Length = 70 and then Ligne (Ligne'First .. Ligne'First + 5) = "apply " then
            Appliquer (Ligne (Ligne'First + 6 .. Ligne'Last));
         else
            Resultat ("Commande non autorisée.");
         end if;
         Etat;
         Publier_Resultat;
      exception
         when E : Stock.Refus =>
            Invalider;
            Cle_Verifiee := False;
            Mot_Verifie := False;
            Resultat ("Opération refusée : " & Ada.Exceptions.Exception_Message (E));
            Publier_Resultat;
         when others =>
            Invalider;
            Cle_Verifiee := False;
            Mot_Verifie := False;
            Resultat ("Opération interrompue. Consulter l'état et restaurer la dernière transaction si nécessaire.");
            Publier_Resultat;
      end Commande;
   begin
      Ada.Environment_Variables.Set ("LC_ALL", "C");
      Ignore := Alarme (900);
      Stock.Open_Production (C);
      Ouvert := True;
      if Restaurer_Seulement then
         Commande ("rollback");
         if not Dernier_Succes then
            raise Echec_Rapporte;
         end if;
      else
         D.Evenement ("ready", "Session administrateur autorisée pour " & Utilisateur & ". Aucune activation automatique.");
         Etat;
         loop
            declare
               Ligne : constant String := D.Lire_Commande;
            begin
               exit when Ligne = "quit";
               if Nombre_Commandes >= 128 or else Clock >= Limite_Session then
                  Resultat ("Limite de session atteinte. Fermer puis autoriser une nouvelle session.");
                  Publier_Resultat;
                  exit;
               end if;
               Nombre_Commandes := Nombre_Commandes + 1;
               -- A cancellation can cross a terminal response in the pipes.
               -- Count it against the flood limit without a second result.
               if Ligne /= "cancel" then Commande (Ligne); end if;
            end;
         end loop;
      end if;
      Stock.Close (C);
   exception
      when D.Interrompu =>
         if Ouvert then Stock.Close (C); end if;
      when others =>
         if Ouvert then Stock.Close (C); end if;
         raise;
   end Executer;
   procedure Executer_Worker is
      Utilisateur : constant String := Utilisateur_Appelant;
      Ignore : Interfaces.C.unsigned;
   begin
      Ignore := Alarme (180);
      Pam.Executer_Worker (Utilisateur);
   end Executer_Worker;
end Session_Authentification;
