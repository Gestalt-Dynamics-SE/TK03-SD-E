with Ada.Real_Time;
with Ada.Strings.Fixed;
with GNAT.Expect;
with GNAT.Expect.TTY;
with GNAT.OS_Lib;
with GNAT.Regpat;
with Dialogue_Moteur;
with Interfaces.C;
with System;
with Inventory;
package body Enrolement_Outil is
   use Ada.Real_Time;
   use Ada.Strings.Unbounded;
   use GNAT.Expect;
   use type Enregistrements_Cles.Profil;
   use type Enregistrements_Cles.Etat;
   use type Inventory.State;
   procedure Effacer (P : System.Address; N : Interfaces.C.size_t)
     with Import, Convention => C, External_Name => "explicit_bzero";
   function Executer_Programme
     (Utilisateur : String; Profil : Enregistrements_Cles.Profil;
      Programme : String; Delai_MS : Positive := 180_000)
     return Resultat
   is
      Processus : GNAT.Expect.TTY.TTY_Process_Descriptor;
      Lance : Boolean := False;
      Code : Integer;
      Match : Expect_Match;
      Args : GNAT.OS_Lib.Argument_List (1 .. (if Profil = Enregistrements_Cles.Appui_PIN then 7 else 6));
      Sortie : String (1 .. 65_536) := [others => Character'Val (0)];
      Long : Natural := 0;
      Secret : String (1 .. 1_024) := [others => Character'Val (0)];
      Secret_Long : Natural;
      Annule : Boolean;
      Demandes_PIN : Natural := 0;
      Lecture : Dialogue_Moteur.Lecture_Partielle;
      function Annulation_Demandee return Boolean is
         Complete : Boolean;
      begin
         Dialogue_Moteur.Sonder (Lecture, Complete);
         if Complete then
            if Lecture.Texte (1 .. Lecture.Taille) = "cancel" then return True; end if;
            Dialogue_Moteur.Interrompre;
         end if;
         return False;
      end Annulation_Demandee;
      Deadline : constant Time := Clock + Milliseconds (Delai_MS);
      Un_Octet : constant GNAT.Regpat.Pattern_Matcher := GNAT.Regpat.Compile (".", GNAT.Regpat.Single_Line);
      procedure Nettoyer is
      begin
         Effacer (Sortie'Address, Sortie'Length);
         Effacer (Secret'Address, Secret'Length);
         Dialogue_Moteur.Effacer_Texte (Lecture.Texte);
         for Arg of Args loop
            GNAT.OS_Lib.Free (Arg);
         end loop;
         if Lance then
            Lance := False;
            Close (Process_Descriptor'Class (Processus));
         end if;
      end Nettoyer;
   begin
      Args := [others => null];
      if Utilisateur'Length not in 1 .. 64 or else
        Utilisateur (Utilisateur'First) not in 'a' .. 'z' | 'A' .. 'Z' | '_'
      then
         return (False, Null_Unbounded_String);
      end if;
      for C of Utilisateur loop
         if C not in 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '_' | '-' | '.' then
            return (False, Null_Unbounded_String);
         end if;
      end loop;
      if not GNAT.OS_Lib.Is_Executable_File (Programme) then
         Dialogue_Moteur.Information ("pamu2fcfg absent : installez le paquet de votre distribution.");
         return (False, Null_Unbounded_String);
      end if;
      Args (1) := new String'("--username");
      Args (2) := new String'(Utilisateur);
      Args (3) := new String'("--origin");
      Args (4) := new String'("pam://sorry-dave-esc");
      Args (5) := new String'("--appid");
      Args (6) := new String'("pam://sorry-dave-esc");
      if Args'Length = 7 then
         Args (7) := new String'("--pin-verification");
      end if;
      Dialogue_Moteur.Information ("Présentez une seule clé et touchez-la lorsque demandé. Enrôlement en cours.");
      GNAT.Expect.TTY.Set_Use_Pipes (Processus, False);
      Non_Blocking_Spawn (Processus, Programme, Args,
                         Buffer_Size => 4_096, Err_To_Out => True);
      Lance := True;
      loop
         if Annulation_Demandee then
            Nettoyer;
            return (False, Null_Unbounded_String);
         end if;
         if Clock >= Deadline then
            Nettoyer;
            return (False, Null_Unbounded_String);
         end if;
         begin
            Expect (Process_Descriptor'Class (Processus), Match, Un_Octet, Timeout => 100, Full_Buffer => True);
         exception
            when Process_Died =>
               Close (Process_Descriptor'Class (Processus), Code);
               Lance := False;
               exit;
         end;
         if Match = Expect_Full_Buffer then
            Nettoyer;
            return (False, Null_Unbounded_String);
         elsif Match /= Expect_Timeout then
            declare
               Bloc : constant String := Expect_Out (Process_Descriptor'Class (Processus));
            begin
               if Long + Bloc'Length > Sortie'Length then
                  Nettoyer;
                  return (False, Null_Unbounded_String);
               end if;
               Sortie (Long + 1 .. Long + Bloc'Length) := Bloc;
               Long := Long + Bloc'Length;
            end;
            if Long >= 2 and then Sortie (Long - 1 .. Long) = ": "
              and then Ada.Strings.Fixed.Index (Sortie (1 .. Long), "Enter PIN for ") /= 0
            then
               Demandes_PIN := Demandes_PIN + 1;
               if Demandes_PIN > 3 then
                  Nettoyer;
                  return (False, Null_Unbounded_String);
               end if;
               if Clock >= Deadline then
                  Nettoyer;
                  return (False, Null_Unbounded_String);
               end if;
               if Lecture.Taille /= 0 then Dialogue_Moteur.Interrompre; end if;
               Dialogue_Moteur.Question_Bornee
                 ("PIN de la clé FIDO2", True, Secret, Secret_Long, Annule,
                  Positive'Max (1, Integer (To_Duration (Deadline - Clock) * 1_000)));
               if Annule then
                  Nettoyer;
                  return (False, Null_Unbounded_String);
               end if;
               Send (Process_Descriptor'Class (Processus), Secret (1 .. Secret_Long));
               Effacer (Secret'Address, Secret'Length);
               Effacer (Sortie'Address, Sortie'Length);
               Long := 0;
            end if;
         end if;
      end loop;
      if Annulation_Demandee then
         Nettoyer;
         return (False, Null_Unbounded_String);
      end if;
      if Lecture.Taille /= 0 then Dialogue_Moteur.Interrompre; end if;
      if Code = 0 then
         declare
            Debut : constant Natural := Ada.Strings.Fixed.Index (Sortie (1 .. Long), Utilisateur & ":");
         begin
            if Debut > 0 then
               declare
                  Verifie : constant Enregistrements_Cles.Resultat :=
                    Enregistrements_Cles.Verifier_Enregistrement
                      (Sortie (Debut .. Long), Utilisateur, Profil);
               begin
                  Nettoyer;
                  if Verifie.Statut = Enregistrements_Cles.Valide then
                     return (True, Verifie.Contenu);
                  end if;
               end;
            end if;
         end;
      end if;
      Nettoyer;
      return (False, Null_Unbounded_String);
   exception
      when others =>
         Nettoyer;
         return (False, Null_Unbounded_String);
   end Executer_Programme;
   function Executer (Utilisateur : String; Profil : Enregistrements_Cles.Profil)
     return Resultat
   is
      Liste : constant Inventory.Report := Inventory.Inspect;
      Texte : constant String := To_String (Liste.Listing);
      Debut : Positive := Texte'First;
      Nombre : Natural := 0;
   begin
      if Liste.Status /= Inventory.Devices_Reported then
         Dialogue_Moteur.Information ("Inventaire des clés absent, refusé ou incomplet.");
         return (False, Null_Unbounded_String);
      end if;
      for I in Texte'First .. Texte'Last + 1 loop
         if I > Texte'Last or else Texte (I) = ASCII.LF then
            if I > Debut then
               declare
                  Ligne : constant String := Texte (Debut .. I - 1);
                  Separateur : constant Natural := Ada.Strings.Fixed.Index (Ligne, ":");
               begin
                  if Ligne'Length < 6 or else Ligne (Ligne'First .. Ligne'First + 4) /= "/dev/"
                    or else Separateur = 0
                  then
                     Dialogue_Moteur.Information ("Inventaire de clé non reconnu.");
                     return (False, Null_Unbounded_String);
                  end if;
                  Nombre := Nombre + 1;
               end;
            end if;
            Debut := I + 1;
         end if;
      end loop;
      if Nombre /= 1 then
         Dialogue_Moteur.Information ("Une seule clé doit être connectée pour cet enrôlement.");
         return (False, Null_Unbounded_String);
      end if;
      return Executer_Programme (Utilisateur, Profil, "/usr/bin/pamu2fcfg");
   end Executer;
end Enrolement_Outil;
