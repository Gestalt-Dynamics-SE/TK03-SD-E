with Ada.Strings.Fixed;
with Ada.Characters.Latin_1;

package body Enregistrements_Cles is
   use Ada.Strings.Unbounded;
   use Ada.Characters.Latin_1;

   function Refus (Statut : Etat) return Resultat is
     (Statut => Statut, Contenu => Null_Unbounded_String, Nombre_Cles => 0);

   function Nom_Valide (Nom : String) return Boolean is
   begin
      if Nom'Length not in 1 .. 64 then
         return False;
      end if;
      if Nom (Nom'First) not in 'a' .. 'z' | 'A' .. 'Z' | '_' then
         return False;
      end if;
      for C of Nom loop
         if C not in 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '_' | '.' | '-' then
            return False;
         end if;
      end loop;
      return True;
   end Nom_Valide;

   function Valeur_Base64 (C : Character) return Integer is
   begin
      case C is
         when 'A' .. 'Z' => return Character'Pos (C) - Character'Pos ('A');
         when 'a' .. 'z' => return Character'Pos (C) - Character'Pos ('a') + 26;
         when '0' .. '9' => return Character'Pos (C) - Character'Pos ('0') + 52;
         when '+' => return 62;
         when '/' => return 63;
         when others => return -1;
      end case;
   end Valeur_Base64;

   function Base64_Valide (Texte : String) return Boolean is
      Dernier : Integer := Texte'Last;
      Remplissage : Natural := 0;
   begin
      if Texte'Length = 0 or else Texte'Length mod 4 /= 0 then
         return False;
      end if;
      while Dernier >= Texte'First and then Texte (Dernier) = '=' loop
         Remplissage := Remplissage + 1;
         Dernier := Dernier - 1;
      end loop;
      if Remplissage > 2 or else Dernier < Texte'First then
         return False;
      end if;
      for I in Texte'First .. Dernier loop
         if Valeur_Base64 (Texte (I)) < 0 then
            return False;
         end if;
      end loop;
      --  Les bits inutilisés doivent être nuls : une seule représentation
      --  acceptée par handle, sans décodage ni primitive cryptographique maison.
      return (Remplissage /= 2 or else Valeur_Base64 (Texte (Dernier)) mod 16 = 0)
        and then
          (Remplissage /= 1 or else Valeur_Base64 (Texte (Dernier)) mod 4 = 0);
   end Base64_Valide;

   function Verifier_Entree (Entree : String; Politique : Profil) return Etat is
      Virgules : array (1 .. 3) of Natural := [others => 0];
      Nombre : Natural := 0;
   begin
      if Entree'Length > Maximum_Enregistrement then
         return Quota_Depasse;
      end if;
      for I in Entree'Range loop
         if Entree (I) = ',' then
            Nombre := Nombre + 1;
            if Nombre > 3 then
               return Format_Invalide;
            end if;
            Virgules (Nombre) := I;
         end if;
      end loop;
      if Nombre /= 3 then
         return Format_Invalide;
      end if;
      if not Base64_Valide (Entree (Entree'First .. Virgules (1) - 1))
        or else not Base64_Valide (Entree (Virgules (1) + 1 .. Virgules (2) - 1))
      then
         return Base64_Invalide;
      end if;
      declare
         Algorithme : constant String := Entree (Virgules (2) + 1 .. Virgules (3) - 1);
         Options : constant String := Entree (Virgules (3) + 1 .. Entree'Last);
      begin
         if Algorithme not in "es256" | "eddsa" | "rs256" | "ES256" | "EDDSA" | "RS256" then
            return Algorithme_Inconnu;
         end if;
         if (Politique = Appui and then Options /= "+presence")
           or else (Politique = Appui_PIN and then Options /= "+presence+pin")
         then
            return Politique_Incompatible;
         end if;
      end;
      return Valide;
   end Verifier_Entree;

   type Liste_Identifiants is array (1 .. Maximum_Cles) of Unbounded_String;
   type Analyse is record
      Statut : Etat := Format_Invalide;
      Utilisateur : Unbounded_String;
      Nombre : Natural := 0;
      Identifiants : Liste_Identifiants;
   end record;

   function Analyser_Ligne (Ligne : String; Politique : Profil) return Analyse is
      R : Analyse;
      Separateur : constant Natural := Ada.Strings.Fixed.Index (Ligne, ":");
      Debut : Natural;
      Fin : Natural;
   begin
      if Separateur = 0 then
         return R;
      end if;
      if not Nom_Valide (Ligne (Ligne'First .. Separateur - 1)) then
         R.Statut := Utilisateur_Invalide;
         return R;
      end if;
      R.Utilisateur := To_Unbounded_String (Ligne (Ligne'First .. Separateur - 1));
      Debut := Separateur + 1;
      loop
         Fin := Debut;
         while Fin <= Ligne'Last and then Ligne (Fin) /= ':' loop
            Fin := Fin + 1;
         end loop;
         if R.Nombre = Maximum_Cles then
            R.Statut := Quota_Depasse;
            return R;
         end if;
         R.Statut := Verifier_Entree (Ligne (Debut .. Fin - 1), Politique);
         if R.Statut /= Valide then
            return R;
         end if;
         declare
            Virgule : constant Natural := Ada.Strings.Fixed.Index (Ligne (Debut .. Fin - 1), ",");
            Identifiant : constant String := Ligne (Debut .. Virgule - 1);
         begin
            for I in 1 .. R.Nombre loop
               if R.Identifiants (I) = Identifiant then
                  R.Statut := Doublon_Cle;
                  return R;
               end if;
            end loop;
            R.Nombre := R.Nombre + 1;
            R.Identifiants (R.Nombre) := To_Unbounded_String (Identifiant);
         end;
         exit when Fin > Ligne'Last;
         Debut := Fin + 1;
      end loop;
      return R;
   end Analyser_Ligne;

   function Verifier_Enregistrement
     (Enregistrement, Utilisateur : String; Politique : Profil) return Resultat
   is
      Fin : Integer := Enregistrement'Last;
   begin
      if not Nom_Valide (Utilisateur) then
         return Refus (Utilisateur_Invalide);
      end if;
      if Enregistrement'Length > Maximum_Enregistrement then
         return Refus (Quota_Depasse);
      end if;
      if Fin >= Enregistrement'First and then Enregistrement (Fin) = LF then
         Fin := Fin - 1;
         if Fin >= Enregistrement'First and then Enregistrement (Fin) = CR then
            Fin := Fin - 1;
         end if;
      end if;
      for C of Enregistrement (Enregistrement'First .. Fin) loop
         if C not in ' ' .. '~' then
            return Refus (Format_Invalide);
         end if;
      end loop;
      declare
         Ligne : constant String := Enregistrement (Enregistrement'First .. Fin);
         R : constant Analyse := Analyser_Ligne (Ligne, Politique);
      begin
         if R.Statut /= Valide then
            return Refus (R.Statut);
         elsif R.Nombre /= 1 then
            return Refus (Format_Invalide);
         elsif R.Utilisateur /= Utilisateur then
            return Refus (Utilisateur_Different);
         end if;
         return (Valide, To_Unbounded_String (Ligne), 1);
      end;
   end Verifier_Enregistrement;

   function Ajouter_Cle
     (Donnees, Enregistrement, Utilisateur : String;
      Politique : Profil) return Resultat
   is
      Nouveau : constant Resultat :=
        Verifier_Enregistrement (Enregistrement, Utilisateur, Politique);
      Utilisateurs : array (1 .. Maximum_Utilisateurs) of Unbounded_String;
      Nombre_Utilisateurs : Natural := 0;
      Nombre_Cles : Natural := 0;
      Fin_Cible : Natural := 0;
      Debut : Natural := Donnees'First;
      Fin, Fin_Contenu : Natural;
   begin
      if Nouveau.Statut /= Valide then
         return Nouveau;
      elsif Donnees'Length > Maximum_Donnees then
         return Refus (Quota_Depasse);
      end if;
      while Debut <= Donnees'Last loop
         Fin := Debut;
         while Fin <= Donnees'Last and then Donnees (Fin) /= LF loop
            Fin := Fin + 1;
         end loop;
         Fin_Contenu := Fin - 1;
         if Fin <= Donnees'Last and then Fin_Contenu >= Debut
           and then Donnees (Fin_Contenu) = CR
         then
            Fin_Contenu := Fin_Contenu - 1;
         end if;
         for C of Donnees (Debut .. Fin_Contenu) loop
            if C not in ' ' .. '~' then
               return Refus (Format_Invalide);
            end if;
         end loop;
         if Fin_Contenu >= Debut and then Donnees (Debut) /= '#' then
            declare
               R : constant Analyse :=
                 Analyser_Ligne (Donnees (Debut .. Fin_Contenu), Politique);
            begin
               if R.Statut /= Valide then
                  return Refus (R.Statut);
               end if;
               for I in 1 .. Nombre_Utilisateurs loop
                  if Utilisateurs (I) = R.Utilisateur then
                     return Refus (Doublon_Utilisateur);
                  end if;
               end loop;
               if Nombre_Utilisateurs = Maximum_Utilisateurs then
                  return Refus (Quota_Depasse);
               end if;
               Nombre_Utilisateurs := Nombre_Utilisateurs + 1;
               Utilisateurs (Nombre_Utilisateurs) := R.Utilisateur;
               if R.Utilisateur = Utilisateur then
                  Fin_Cible := Fin_Contenu;
                  Nombre_Cles := R.Nombre;
                  declare
                     Ligne : constant String := To_String (Nouveau.Contenu);
                     Debut_Id : constant Natural := Ada.Strings.Fixed.Index (Ligne, ":") + 1;
                     Fin_Id : constant Natural := Ada.Strings.Fixed.Index (Ligne, ",") - 1;
                  begin
                     for I in 1 .. R.Nombre loop
                        if R.Identifiants (I) = Ligne (Debut_Id .. Fin_Id) then
                           return Refus (Doublon_Cle);
                        end if;
                     end loop;
                  end;
               end if;
            end;
         end if;
         Debut := Fin + 1;
      end loop;
      if Nombre_Cles = Maximum_Cles or else
        (Fin_Cible = 0 and then Nombre_Utilisateurs = Maximum_Utilisateurs)
      then
         return Refus (Quota_Depasse);
      end if;
      declare
         Ligne : constant String := To_String (Nouveau.Contenu);
         Sortie : Unbounded_String;
      begin
         if Fin_Cible /= 0 then
            Sortie := To_Unbounded_String
              (Donnees (Donnees'First .. Fin_Cible) &
               Ligne (Ada.Strings.Fixed.Index (Ligne, ":") .. Ligne'Last) &
               Donnees (Fin_Cible + 1 .. Donnees'Last));
         else
            Sortie := To_Unbounded_String (Donnees);
            if Donnees'Length > 0 and then Donnees (Donnees'Last) /= LF then
               Append (Sortie, LF);
            end if;
            Append (Sortie, Ligne & LF);
         end if;
         if Length (Sortie) > Maximum_Donnees then
            return Refus (Quota_Depasse);
         end if;
         return (Valide, Sortie, Nombre_Cles + 1);
      end;
   end Ajouter_Cle;
end Enregistrements_Cles;
