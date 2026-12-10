with Ada.Text_IO;
with Ada.Strings.Unbounded;
with Ada.Real_Time;
with Interfaces.C;
with System;
package body Dialogue_Moteur is
   use Ada.Strings.Unbounded;
   use Ada.Real_Time;
   use type Interfaces.C.int;
   use type Interfaces.C.long;
   use type Interfaces.C.unsigned_short;
   Canal_Interrompu : Boolean := False;
   procedure Effacer (P : System.Address; N : Interfaces.C.size_t)
     with Import, Convention => C, External_Name => "explicit_bzero";
   -- Linux poll/read: one shared unbuffered reader for commands and replies.
   -- Mixing poll with Ada.Text_IO input would hide pre-buffered input from poll.
   type Descripteur_Poll is record
      FD : Interfaces.C.int := 0;
      Events : Interfaces.C.unsigned_short := 1; -- POLLIN
      Revents : Interfaces.C.unsigned_short := 0;
   end record with Convention => C;
   function Attendre
     (FD : System.Address; Nombre : Interfaces.C.unsigned_long;
      Delai : Interfaces.C.int) return Interfaces.C.int
     with Import, Convention => C, External_Name => "poll";
   function Lire
     (FD : Interfaces.C.int; Destination : System.Address; Taille : Interfaces.C.size_t)
      return Interfaces.C.long
     with Import, Convention => C, External_Name => "read";
   procedure Effacer_Texte (Texte : in out String) is
   begin
      Effacer (Texte'Address, Interfaces.C.size_t (Texte'Length));
   end Effacer_Texte;
   procedure Interrompre is
   begin
      Canal_Interrompu := True;
      raise Interrompu;
   end Interrompre;
   procedure Sonder (Lecture : in out Lecture_Partielle; Complete : out Boolean) is
      FD : aliased Descripteur_Poll;
      Octet : aliased Character := Character'Val (0);
      Pret : Interfaces.C.int;
   begin
      Complete := False;
      if Canal_Interrompu then raise Interrompu; end if;
      -- A bounded batch keeps subprocess output and the deadline responsive.
      for I in 1 .. 256 loop
         FD.Revents := 0;
         Pret := Attendre (FD'Address, 1, 0);
         if Pret = 0 then return; end if;
         if Pret < 0 or else (FD.Revents and 1) = 0
           or else Lire (0, Octet'Address, 1) /= 1
         then Interrompre; end if;
         if Octet = Character'Val (10) then
            Complete := True;
            return;
         end if;
         if Character'Pos (Octet) < 32 or else Lecture.Taille = Lecture.Texte'Length then
            Interrompre;
         end if;
         Lecture.Taille := Lecture.Taille + 1;
         Lecture.Texte (Lecture.Taille) := Octet;
         Octet := Character'Val (0);
      end loop;
   exception
      when others =>
         Effacer_Texte (Lecture.Texte);
         Effacer (Octet'Address, 1);
         Canal_Interrompu := True;
         raise Interrompu;
   end Sonder;
   procedure Lire_Ligne (Ligne : out String; Dernier : out Natural; Delai_MS : Positive) is
      Fin : constant Time := Clock + Milliseconds (Delai_MS);
      FD : aliased Descripteur_Poll;
      Octet : aliased Character := Character'Val (0);
      Restant : Duration;
   begin
      Ligne := [others => Character'Val (0)];
      Dernier := 0;
      if Canal_Interrompu then raise Interrompu; end if;
      loop
         Restant := To_Duration (Fin - Clock);
         if Restant <= 0.0 then raise Interrompu; end if;
         FD.Revents := 0;
         if Attendre (FD'Address, 1, Interfaces.C.int'Max (1, Interfaces.C.int (Restant * 1_000))) <= 0
           or else (FD.Revents and 1) = 0
           or else Lire (0, Octet'Address, 1) /= 1
         then
            raise Interrompu;
         end if;
         exit when Octet = Character'Val (10);
         if Dernier = Ligne'Length then raise Interrompu; end if;
         Dernier := Dernier + 1;
         Ligne (Ligne'First + Dernier - 1) := Octet;
         Octet := Character'Val (0);
         if Dernier = Ligne'Length then raise Interrompu; end if;
      end loop;
   exception
      when others =>
         Canal_Interrompu := True;
         Effacer (Ligne'Address, Interfaces.C.size_t (Ligne'Length));
         Effacer (Octet'Address, 1);
         raise Interrompu;
   end Lire_Ligne;
   function Citer (Texte : String) return String is
      Sortie : Unbounded_String := To_Unbounded_String ("""");
      Hex : constant String := "0123456789abcdef";
      N : Natural;
   begin
      for C of Texte loop
         N := Character'Pos (C);
         if C = '"' or C = '\' then
            Append (Sortie, '\');
            Append (Sortie, C);
         elsif N < 32 then
            Append (Sortie, "\u00" & Hex (N / 16 + 1) & Hex (N mod 16 + 1));
         else
            Append (Sortie, C);
         end if;
      end loop;
      Append (Sortie, '"');
      return To_String (Sortie);
   end Citer;
   procedure Evenement (Type_Evenement, Texte : String; Champs : String := "") is
   begin
      Ada.Text_IO.Put_Line
        ("{""event"":" & Citer (Type_Evenement) & ",""text"":" & Citer (Texte)
         & (if Champs = "" then "" else "," & Champs) & "}");
      Ada.Text_IO.Flush;
   end Evenement;
   function Lire_Commande return String is
      Ligne : String (1 .. 1_100);
      Dernier : Natural;
   begin
      Lire_Ligne (Ligne, Dernier, 900_000);
      for C of Ligne (1 .. Dernier) loop
         if Character'Pos (C) < 32 then
            raise Interrompu;
         end if;
      end loop;
      return Ligne (1 .. Dernier);
   end Lire_Commande;
   procedure Question
     (Message : String; Secret : Boolean; Reponse : out String;
      Dernier : out Natural; Annule : out Boolean)
   is
   begin
      Question_Bornee (Message, Secret, Reponse, Dernier, Annule, 180_000);
   end Question;
   procedure Question_Bornee
     (Message : String; Secret : Boolean; Reponse : out String;
      Dernier : out Natural; Annule : out Boolean; Delai_MS : Positive)
   is
   begin
      Evenement ("prompt", Message, """secret"":" & (if Secret then "true" else "false"));
      Lire_Reponse (Reponse, Dernier, Annule, Delai_MS);
   end Question_Bornee;
   procedure Lire_Reponse
     (Reponse : out String; Dernier : out Natural; Annule : out Boolean;
      Delai_MS : Positive := 180_000)
   is
      Ligne : String (1 .. 1_100) := [others => Character'Val (0)];
      Taille : Natural;
   begin
      Reponse := [others => Character'Val (0)];
      Dernier := 0;
      Annule := True;
      Lire_Ligne (Ligne, Taille, Delai_MS);
      if Taille in 9 .. 1_033 and then Ligne (1 .. 9) = "response:"
        and then Taille - 9 <= Reponse'Length
      then
         for I in 10 .. Taille loop
            if Character'Pos (Ligne (I)) < 32 then
               Canal_Interrompu := True;
               Effacer (Ligne'Address, Interfaces.C.size_t (Ligne'Length));
               return;
            end if;
         end loop;
         Dernier := Taille - 9;
         Reponse (Reponse'First .. Reponse'First + Dernier - 1) := Ligne (10 .. Taille);
         Annule := False;
      elsif Ligne (1 .. Taille) /= "cancel" then
         -- Never interpret the remainder of an overlong response as a command.
         -- The PAM callback returns cancellation first, allowing its caller to
         -- restore the temporary service before the session is closed.
         Canal_Interrompu := True;
      end if;
      Effacer (Ligne'Address, Interfaces.C.size_t (Ligne'Length));
   exception
      when others =>
         Canal_Interrompu := True;
         Effacer (Ligne'Address, Interfaces.C.size_t (Ligne'Length));
         Reponse := [others => Character'Val (0)];
         Dernier := 0;
         Annule := True;
   end Lire_Reponse;
   procedure Information (Message : String) is
   begin
      Evenement ("info", Message);
   end Information;
end Dialogue_Moteur;
