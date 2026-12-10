with Ada.Characters.Latin_1;
with Ada.Strings.Fixed;
with Ada.Strings.Unbounded;
with Ada.Text_IO;
with Politique_Pam;

procedure Politique_Pam_Tests is
   use Ada.Characters.Latin_1;
   use Ada.Strings.Unbounded;
   use Politique_Pam;
   Contenu_Inclus : Unbounded_String := To_Unbounded_String
     ("auth required pam_unix.so" & LF);
   Nombre_Lectures : Natural := 0;
   Disponible : Boolean := True;
   Lever_Exception : Boolean := False;
   Nombre_Tests : Natural := 0;

   function Lire (Nom : String) return Lecture_Pam is
   begin
      if Nom = "common-account" then
         return (False, Null_Unbounded_String);
      end if;
      pragma Assert (Nom = "system-auth" or else Nom = "common-auth");
      Nombre_Lectures := Nombre_Lectures + 1;
      if Lever_Exception then
         raise Constraint_Error with "lecteur simule indisponible";
      end if;
      return (Disponible => Disponible, Contenu => Contenu_Inclus);
   end Lire;

   procedure Verifier (Condition : Boolean; Nom : String) is
   begin
      if not Condition then
         raise Program_Error with "ECHEC : " & Nom;
      end if;
      Nombre_Tests := Nombre_Tests + 1;
   end Verifier;

   procedure Refuse (Source : String; Code : Code_Resultat; Nom : String) is
      Result : constant Resultat := Preparer ("sudo", Source, Touch, Lire'Access);
   begin
      Verifier (Result.Code = Code and then Length (Result.Texte) = 0, Nom);
   end Refuse;

   Source : constant String :=
     "#%PAM-1.0" & LF & "auth required pam_env.so" & LF
     & "auth include system-auth" & LF
     & "account include system-auth" & LF;
   Plan : Resultat;
begin
   Plan := Preparer ("sudo", Source, Touch, Lire'Access);
   Verifier (Plan.Code = Plan_Prepare, "plan touch");
   Verifier (Nombre_Lectures = 2, "inclusions auth et account effectivement lues");
   Refuse (Source & "account include common-account" & LF,
           Inclusion_Indisponible, "inclusion account manquante bloquante");
   Refuse (Source & "session include common-account" & LF,
           Inclusion_Indisponible, "inclusion session manquante bloquante");
   Verifier (To_String (Retirer_Bloc (To_String (Plan.Texte)).Texte) = Source,
             "retrait conserve chaque octet initial");
   Verifier (Ada.Strings.Fixed.Index (To_String (Plan.Texte),
             "pam_env.so" & LF & Marque_Debut) /= 0, "controles initiaux conserves");
   Verifier (Ada.Strings.Fixed.Index (To_String (Plan.Texte),
             Marque_Fin & LF & "auth include system-auth") /= 0, "insertion avant inclusion");
   Verifier (To_String (Preparer ("sudo", To_String (Plan.Texte), Touch, Lire'Access).Texte)
             = To_String (Plan.Texte), "idempotence");
   Plan := Preparer ("sudo", To_String (Plan.Texte), Pin, Lire'Access);
   Verifier (Plan.Code = Plan_Prepare and then Ada.Strings.Fixed.Index
     (To_String (Plan.Texte), "authfile=/etc/security/sorry-dave-esc/pin.keys") /= 0 and then Ada.Strings.Fixed.Index
     (To_String (Plan.Texte), "pinverification=1") /= 0, "changement profil borne");
   Verifier (Ada.Strings.Fixed.Index (To_String (Plan.Texte),
     "origin=pam://sorry-dave-esc appid=pam://sorry-dave-esc") /= 0, "origine stable");
   Verifier (Preparer ("system-auth", Source, Touch, Lire'Access).Code = Service_Interdit,
             "pile partagee interdite");
   Verifier (Preparer ("../sudo", Source, Touch, Lire'Access).Code = Service_Interdit,
             "chemin interdit");
   Refuse (Source & "auth sufficient pam_u2f.so" & LF, Regle_U2F_Externe, "u2f externe");
   Refuse ("auth [success=1 default=ignore] pam_unix.so" & LF & Source,
           Controle_Inconnu, "saut racine refuse");
   Refuse ("auth optional pam_google_authenticator.so" & LF & Source,
           Module_Inconnu, "mfa inconnue racine");
   Refuse ("auth required pam_unix.so" & LF, Ancrage_Absent, "aucun ancrage reconnu");
   Refuse ("auth include ../../etc/passwd" & LF, Inclusion_Interdite, "traversee refusee");
   Refuse ("auth include system-auth extra" & LF, Syntaxe_Invalide, "arguments inclusion");
   Refuse ("auth nonsense pam_env.so" & LF & Source, Controle_Inconnu, "controle inconnu");
   Refuse ("auth required /tmp/pam_unix.so" & LF & Source, Syntaxe_Invalide, "module arbitraire");
   Refuse ("auth required pam_env.so\" & LF & Source, Syntaxe_Invalide, "continuation refusee");
   Refuse (Source & NUL, Syntaxe_Invalide, "nul refuse");
   Refuse (Source & CR, Syntaxe_Invalide, "cr isole refuse");
   Refuse ("auth required pam_env.so [incomplet" & LF & Source,
           Syntaxe_Invalide, "argument crochet malforme");
   Verifier (Preparer ("sudo", HT & "# commentaire" & LF & Source,
                      Touch, Lire'Access).Code = Plan_Prepare, "commentaire indente");
   Refuse ([1 .. Taille_Max + 1 => 'x'], Taille_Depassee, "taille bornee");
   Refuse (Marque_Debut & LF & Source, Bloc_Invalide, "bloc incomplet");
   Refuse (Marque_Fin & LF & Source, Bloc_Invalide, "fin seule");
   Refuse (Marque_Debut & LF & Ligne_Cle (Touch) & LF & "auth sufficient pam_permit.so"
           & LF & Marque_Fin & LF & Source, Bloc_Invalide, "contenu tiers non supprime");
   Refuse (" " & Marque_Debut & LF & Source, Bloc_Invalide, "marqueur altere");
   Refuse ("# BEGIN FIDO2-ASSISTANT v3" & LF & Source, Bloc_Invalide, "ancien bloc preserve");
   Disponible := False;
   Refuse (Source, Inclusion_Indisponible, "inclusion indisponible");
   Disponible := True;
   Lever_Exception := True;
   Refuse (Source, Inclusion_Indisponible, "exception lecteur fermee");
   Lever_Exception := False;
   Verifier (Preparer ("sudo", Source, Touch, null).Code = Inclusion_Indisponible,
             "lecteur absent");
   Contenu_Inclus := To_Unbounded_String ("auth include system-auth" & LF);
   Nombre_Lectures := 0;
   Refuse (Source, Cycle_Inclusions, "cycle detecte avant nouvelle lecture");
   Verifier (Nombre_Lectures = 1, "cycle borne");
   Contenu_Inclus := To_Unbounded_String ("auth required pam_u2f.so" & LF);
   Refuse (Source, Regle_U2F_Externe, "u2f inclus refuse");
   Contenu_Inclus := To_Unbounded_String ("auth required pam_exec.so" & LF);
   Refuse (Source, Module_Inconnu, "module inclus inconnu");
   Contenu_Inclus := To_Unbounded_String ("auth [success=1 default=ignore] pam_unix.so" & LF);
   Verifier (Preparer ("sudo", Source, Touch, Lire'Access).Code = Plan_Prepare,
             "controle inclus connu preserve");
   Contenu_Inclus := To_Unbounded_String ("auth [success=evil default=ignore] pam_unix.so" & LF);
   Refuse (Source, Controle_Inconnu, "controle inclus inconnu");
   Contenu_Inclus := To_Unbounded_String ("auth [success=1 success=2 default=ignore] pam_unix.so" & LF);
   Refuse (Source, Controle_Inconnu, "condition dupliquee");
   Contenu_Inclus := To_Unbounded_String ("auth required pam_deny.so" & LF);
   Refuse (Source, Secours_Non_Reconnu, "pas de backend mot de passe");
   Contenu_Inclus := Null_Unbounded_String;
   Refuse (Source, Inclusion_Indisponible, "inclusion vide");
   Contenu_Inclus := To_Unbounded_String ("auth required pam_unix.so" & LF);
   Verifier (Preparer ("sudo", "@include common-auth" & CR & LF,
                       Touch, Lire'Access).Code = Plan_Prepare, "inclusion Debian CRLF");
   declare
      Repetitions : Unbounded_String;
   begin
      for I in 1 .. Lectures_Max + 1 loop
         Append (Repetitions, "auth include system-auth" & LF);
      end loop;
      Refuse (To_String (Repetitions), Limite_Inclusions, "nombre lectures borne");
   end;
   Ada.Text_IO.Put_Line ("Politique PAM :" & Nombre_Tests'Image & " verifications reussies.");
end Politique_Pam_Tests;
