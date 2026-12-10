with Ada.Characters.Latin_1;
with Ada.Containers.Indefinite_Vectors;
with Ada.Strings.Fixed;

package body Politique_Pam is
   use Ada.Characters.Latin_1;
   package Chaines is new Ada.Containers.Indefinite_Vectors
     (Index_Type => Positive, Element_Type => String);
   use type Ada.Containers.Count_Type;

   function Echec (Code : Code_Resultat) return Resultat is
     ((Code => Code, Texte => Null_Unbounded_String));

   function Ligne_Cle (Profil : Profil_Cle) return String is
     ("auth sufficient pam_u2f.so authfile=/etc/security/sorry-dave-esc/"
      & (if Profil = Touch then "touch" else "pin")
      & ".keys origin=" & Origine & " appid=" & Origine
      & " userpresence=1 userverification=0 pinverification="
      & (if Profil = Touch then "0" else "1") & " cue");

   function Nettoyer (Ligne : String) return String is
      Premier : Integer := Ligne'First;
      Dernier : Integer := Ligne'Last;
   begin
      while Dernier >= Ligne'First and then
        (Ligne (Dernier) = LF or else Ligne (Dernier) = CR)
      loop
         Dernier := Dernier - 1;
      end loop;
      while Premier <= Dernier and then Ligne (Premier) in ' ' | HT loop
         Premier := Premier + 1;
      end loop;
      while Dernier >= Premier and then Ligne (Dernier) in ' ' | HT loop
         Dernier := Dernier - 1;
      end loop;
      return Ligne (Premier .. Dernier);
   end Nettoyer;

   function Lignes (Contenu : String) return Chaines.Vector is
      Result : Chaines.Vector;
      Debut : Integer := Contenu'First;
   begin
      for I in Contenu'Range loop
         if Contenu (I) = LF then
            Result.Append (Contenu (Debut .. I));
            Debut := I + 1;
         end if;
      end loop;
      if Debut <= Contenu'Last then
         Result.Append (Contenu (Debut .. Contenu'Last));
      end if;
      return Result;
   end Lignes;

   function Format_Valide (Contenu : String) return Boolean is
      Longueur : Natural := 0;
      Nombre : Natural := 1;
   begin
      if Contenu'Length > Taille_Max then
         return False;
      end if;
      for I in Contenu'Range loop
         if Contenu (I) = LF then
            Longueur := 0;
            Nombre := Nombre + 1;
         else
            Longueur := Longueur + 1;
         end if;
         if Longueur > 4_096 or else Nombre > 2_048
           or else (Character'Pos (Contenu (I)) < 32
                    and then Contenu (I) not in LF | HT | CR)
           or else Contenu (I) = DEL
           or else (Contenu (I) = CR and then
                    (I = Contenu'Last or else Contenu (I + 1) /= LF))
         then
            return False;
         end if;
      end loop;
      return True;
   end Format_Valide;

   function Retirer_Bloc (Contenu : String) return Resultat is
      Source : Chaines.Vector;
      Debut : Natural := 0;
      Fin : Natural := 0;
      Result : Unbounded_String;
   begin
      if Contenu'Length > Taille_Max then
         return Echec (Taille_Depassee);
      elsif not Format_Valide (Contenu) then
         return Echec (Syntaxe_Invalide);
      end if;
      Source := Lignes (Contenu);
      for I in Source.First_Index .. Source.Last_Index loop
         declare
            Ligne : constant String := Nettoyer (Source (I));
         begin
            if Ada.Strings.Fixed.Index (Ligne, "FIDO2-ASSISTANT") /= 0 then
               return Echec (Bloc_Invalide);
            elsif Ada.Strings.Fixed.Index (Ligne, "Sorry-Dave-esc PAM") /= 0 then
               --  Aucun marqueur indenté, suffixé ou dupliqué n'est toléré.
               if Source (I) = Marque_Debut & LF and then Debut = 0
                 and then Fin = 0
               then
                  Debut := I;
               elsif (Source (I) = Marque_Fin & LF or else
                      Source (I) = Marque_Fin)
                 and then Debut /= 0 and then Fin = 0
               then
                  Fin := I;
               else
                  return Echec (Bloc_Invalide);
               end if;
            end if;
         end;
      end loop;
      if Debut /= 0 or else Fin /= 0 then
         if Debut = 0 or else Fin /= Debut + 2 then
            return Echec (Bloc_Invalide);
         elsif Source (Debut + 1) /= Ligne_Cle (Touch) & LF
           and then Source (Debut + 1) /= Ligne_Cle (Pin) & LF
         then
            return Echec (Bloc_Invalide);
         end if;
      end if;
      for I in Source.First_Index .. Source.Last_Index loop
         if Debut = 0 or else I < Debut or else I > Fin then
            Append (Result, Source (I));
         end if;
      end loop;
      return (Code => Plan_Prepare, Texte => Result);
   end Retirer_Bloc;

   function Nom_Valide (Nom : String) return Boolean is
   begin
      if Nom'Length = 0 or else Nom'Length > 64
        or else Nom (Nom'First) not in 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9'
      then
         return False;
      end if;
      for C of Nom loop
         if C not in 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '_' | '-' | '.' then
            return False;
         end if;
      end loop;
      return True;
   end Nom_Valide;

   function Reference_Permise (Nom : String) return Boolean is
     (Nom in "system-auth" | "password-auth" | "common-auth" |
      "common-account" | "common-session" | "common-session-noninteractive" | "common-password" |
      "system-login" | "system-local-login" | "sudo" | "su");

   function Module_Connu (Nom : String) return Boolean is
     (Nom in "pam_env.so" | "pam_faildelay.so" | "pam_nologin.so" |
      "pam_rootok.so" | "pam_selinux_permit.so" | "pam_unix.so" |
      "pam_sss.so" | "pam_faillock.so" | "pam_deny.so" | "pam_permit.so" |
      "pam_localuser.so" | "pam_succeed_if.so" | "pam_usertype.so" |
      "pam_fprintd.so" | "pam_cap.so" | "pam_gnome_keyring.so" |
      "pam_kwallet.so" | "pam_kwallet5.so" | "pam_kwallet6.so" | "pam_oo7.so");

   function Module_Initial (Nom : String) return Boolean is
     (Nom in "pam_env.so" | "pam_faildelay.so" | "pam_nologin.so" |
      "pam_rootok.so" | "pam_selinux_permit.so");

   --  Tokenisation délibérément fermée : pas de continuation, de guillemets ou
   --  de chemin module arbitraire. Les commentaires doivent être des lignes.
   function Mots (Ligne : String) return Chaines.Vector is
      Result : Chaines.Vector;
      Debut : Integer := Ligne'First;
      I : Integer := Ligne'First;
   begin
      while I <= Ligne'Last loop
         while I <= Ligne'Last and then Ligne (I) in ' ' | HT loop
            I := I + 1;
         end loop;
         Debut := I;
         while I <= Ligne'Last and then Ligne (I) not in ' ' | HT loop
            I := I + 1;
         end loop;
         if Debut < I then
            Result.Append (Ligne (Debut .. I - 1));
         end if;
      end loop;
      return Result;
   end Mots;

   function Controle_Etendu (Texte : String) return Boolean is
      Elements : constant Chaines.Vector := Mots (Texte);
      Noms : Chaines.Vector;
   begin
      if Elements.Is_Empty then
         return False;
      end if;
      for Element of Elements loop
         declare
            Egal : constant Natural := Ada.Strings.Fixed.Index (Element, "=");
         begin
            if Egal <= Element'First or else Egal = Element'Last then
               return False;
            end if;
            declare
               Nom : constant String := Element (Element'First .. Egal - 1);
               Valeur : constant String := Element (Egal + 1 .. Element'Last);
               Nombre : Boolean := Valeur'Length <= 2;
            begin
               if Nom not in "success" | "default" | "new_authtok_reqd" |
                 "ignore" | "auth_err" | "user_unknown" | "authinfo_unavail"
                 or else Noms.Contains (Nom)
               then
                  return False;
               end if;
               Noms.Append (Nom);
               for C of Valeur loop
                  Nombre := Nombre and then C in '0' .. '9';
               end loop;
               if Valeur not in "ignore" | "ok" | "bad" | "die" | "done" | "reset"
                 and then not Nombre
               then
                  return False;
               end if;
            end;
         end;
      end loop;
      return Noms.Contains ("default");
   end Controle_Etendu;

   type Regle is record
      Code : Code_Resultat := Plan_Prepare;
      Auth : Boolean := False;
      Reference : Unbounded_String;
      Module : Unbounded_String;
   end record;

   function Analyser (Ligne : String; Racine : Boolean) return Regle is
      Tokens : Chaines.Vector;
      Result : Regle;
      Position_Module : Positive := 3;
   begin
      if Ligne'Length = 0 or else Ligne (Ligne'First) = '#' then
         return Result;
      end if;
      for C of Ligne loop
         if Character'Pos (C) > 126 or else C in '\' | '"' | ''' | '#' then
            Result.Code := Syntaxe_Invalide;
            return Result;
         end if;
      end loop;
      if Ada.Strings.Fixed.Index (Ligne, "pam_u2f.so") /= 0 then
         Result.Code := Regle_U2F_Externe;
         return Result;
      end if;
      Tokens := Mots (Ligne);
      if Tokens.Is_Empty then
         return Result;
      end if;
      if Tokens (1) = "@include" then
         if Tokens.Length /= 2 then
            Result.Code := Syntaxe_Invalide;
         else
            Result.Auth := True;
            Result.Reference := To_Unbounded_String (Tokens (2));
         end if;
         return Result;
      end if;
      if Tokens.Length < 3 or else Tokens (1) not in
        "auth" | "-auth" | "account" | "password" | "session" |
        "-account" | "-password" | "-session"
      then
         Result.Code := Syntaxe_Invalide;
         return Result;
      end if;
      Result.Auth := Tokens (1) in "auth" | "-auth";
      if Tokens (2) in "include" | "substack" then
         if Tokens.Length /= 3 then
            Result.Code := Syntaxe_Invalide;
         elsif Reference_Permise (Tokens (3)) then
            Result.Reference := To_Unbounded_String (Tokens (3));
         else
            Result.Code := Inclusion_Interdite;
         end if;
         return Result;
      elsif Tokens.Element (2) (Tokens.Element (2)'First) = '[' then
         declare
            Debut : constant Natural := Ada.Strings.Fixed.Index (Ligne, "[");
            Fin : constant Natural := Ada.Strings.Fixed.Index (Ligne, "]");
         begin
            if Racine or else Fin <= Debut or else
              not Controle_Etendu (Ligne (Debut + 1 .. Fin - 1))
            then
               Result.Code := Controle_Inconnu;
               return Result;
            end if;
            Position_Module := 2;
            while Position_Module <= Tokens.Last_Index and then
              Tokens.Element (Position_Module) (Tokens.Element (Position_Module)'Last) /= ']'
            loop
               Position_Module := Position_Module + 1;
            end loop;
            Position_Module := Position_Module + 1;
         end;
      elsif Tokens (2) not in "required" | "requisite" | "sufficient" | "optional" then
         Result.Code := Controle_Inconnu;
         return Result;
      end if;
      if Position_Module > Tokens.Last_Index then
         Result.Code := Syntaxe_Invalide;
         return Result;
      end if;
      declare
         Nom : constant String := Tokens (Position_Module);
      begin
         if not Nom_Valide (Nom) or else Nom'Length < 8
           or else Nom (Nom'First .. Nom'First + 3) /= "pam_"
           or else Nom (Nom'Last - 2 .. Nom'Last) /= ".so"
         then
            Result.Code := Syntaxe_Invalide;
         elsif Result.Auth and then not Module_Connu (Nom) then
            Result.Code := Module_Inconnu;
         else
            Result.Module := To_Unbounded_String (Nom);
         end if;
      end;
      for I in Position_Module + 1 .. Tokens.Last_Index loop
         if Ada.Strings.Fixed.Index (Tokens (I), "[") /= 0 or else
           Ada.Strings.Fixed.Index (Tokens (I), "]") /= 0
         then
            Result.Code := Syntaxe_Invalide;
            return Result;
         end if;
      end loop;
      return Result;
   end Analyser;

   function Verifier_Inclusions
     (Service : String; Contenu : String;
      Lire : access function (Nom : String) return Lecture_Pam) return Resultat
   is
      Pile : Chaines.Vector;
      Lectures : Natural := 0;
      Total : Natural := 0;
      Mot_De_Passe_Trouve : Boolean := False;

      function Parcourir
        (Nom : String; Texte : String; Profondeur : Natural) return Code_Resultat
      is
         Nettoye : Resultat;
      begin
         if Pile.Contains (Nom) then
            return Cycle_Inclusions;
         elsif Profondeur > Profondeur_Max or else Lectures >= Lectures_Max then
            return Limite_Inclusions;
         elsif Texte'Length > Taille_Max or else Texte'Length > Total_Max - Total then
            return Taille_Depassee;
         end if;
         Lectures := Lectures + 1;
         Total := Total + Texte'Length;
         Nettoye := Retirer_Bloc (Texte);
         if Nettoye.Code /= Plan_Prepare then
            return Nettoye.Code;
         end if;
         --  Un bloc propre n'est remplaçable que dans le service racine.
         if Profondeur /= 0 and then To_String (Nettoye.Texte) /= Texte then
            return Regle_U2F_Externe;
         end if;
         Pile.Append (Nom);
         for Ligne of Lignes (To_String (Nettoye.Texte)) loop
            declare
               R : constant Regle := Analyser (Nettoyer (Ligne), Profondeur = 0);
            begin
               if R.Code /= Plan_Prepare then
                  return R.Code;
               elsif Length (R.Reference) /= 0 then
                  declare
                     Cible : constant String := To_String (R.Reference);
                     Lecture : Lecture_Pam;
                     Code : Code_Resultat;
                  begin
                     if not Reference_Permise (Cible) then
                        return Inclusion_Interdite;
                     elsif Pile.Contains (Cible) then
                        return Cycle_Inclusions;
                     elsif Lire = null then
                        return Inclusion_Indisponible;
                     elsif Profondeur >= Profondeur_Max or else Lectures >= Lectures_Max then
                        return Limite_Inclusions;
                     end if;
                     begin
                        Lecture := Lire (Cible);
                     exception
                        when others => return Inclusion_Indisponible;
                     end;
                     if not Lecture.Disponible or else Length (Lecture.Contenu) = 0 then
                        return Inclusion_Indisponible;
                     end if;
                     Code := Parcourir (Cible, To_String (Lecture.Contenu), Profondeur + 1);
                     if Code /= Plan_Prepare then
                        return Code;
                     end if;
                  end;
               elsif R.Auth and then To_String (R.Module) in "pam_unix.so" | "pam_sss.so" then
                  Mot_De_Passe_Trouve := True;
               end if;
            end;
         end loop;
         Pile.Delete_Last;
         return Plan_Prepare;
      end Parcourir;
   begin
      if Service /= "sudo" then
         return Echec (Service_Interdit);
      end if;
      declare
         Code : constant Code_Resultat := Parcourir (Service, Contenu, 0);
      begin
         if Code = Plan_Prepare and then not Mot_De_Passe_Trouve then
            return Echec (Secours_Non_Reconnu);
         end if;
         return Echec (Code);
      end;
   end Verifier_Inclusions;

   function Preparer
     (Service : String; Contenu : String; Profil : Profil_Cle;
      Lire : access function (Nom : String) return Lecture_Pam) return Resultat
   is
      Verification : constant Resultat := Verifier_Inclusions (Service, Contenu, Lire);
      Nettoye : Resultat;
      Texte : Unbounded_String;
      Insere : Boolean := False;
   begin
      if Verification.Code /= Plan_Prepare then
         return Verification;
      end if;
      Nettoye := Retirer_Bloc (Contenu);
      for Ligne of Lignes (To_String (Nettoye.Texte)) loop
         declare
            R : constant Regle := Analyser (Nettoyer (Ligne), True);
         begin
            if not Insere and then R.Auth then
               if Length (R.Reference) /= 0 then
                  Append (Texte, Marque_Debut & LF & Ligne_Cle (Profil) & LF & Marque_Fin & LF);
                  Insere := True;
               elsif not Module_Initial (To_String (R.Module)) then
                  return Echec (Ancrage_Absent);
               end if;
            end if;
            Append (Texte, Ligne);
         end;
      end loop;
      if not Insere then
         return Echec (Ancrage_Absent);
      elsif Length (Texte) > Taille_Max then
         return Echec (Taille_Depassee);
      end if;
      return (Code => Plan_Prepare, Texte => Texte);
   end Preparer;
end Politique_Pam;
