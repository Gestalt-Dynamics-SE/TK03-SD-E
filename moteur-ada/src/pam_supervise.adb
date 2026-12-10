with Ada.Text_IO;
with Ada.Strings.Fixed;
with GNAT.Expect;
with GNAT.OS_Lib;
with GNAT.Regpat;
with Dialogue_Moteur;
with Conversation_Pam;
package body Pam_Supervise is
   use Ada.Real_Time;
   package D renames Dialogue_Moteur;
   package E renames GNAT.Expect;
   use type E.Expect_Match;
   Hex : constant String := "0123456789abcdef";
   function Encoder (Texte : String) return String is
      Sortie : String (1 .. 2 * Texte'Length);
      J : Natural := 0;
   begin
      if Texte'Length > 4_096 then raise Constraint_Error; end if;
      for C of Texte loop
         Sortie (J + 1) := Hex (Character'Pos (C) / 16 + 1);
         Sortie (J + 2) := Hex (Character'Pos (C) mod 16 + 1);
         J := J + 2;
      end loop;
      return Sortie;
   end Encoder;
   function Decoder (Texte : String) return String is
      Sortie : String (1 .. Texte'Length / 2);
      function Chiffre (C : Character) return Natural is
      begin
         for I in Hex'Range loop
            if Hex (I) = C then return I - 1; end if;
         end loop;
         raise Constraint_Error;
      end Chiffre;
   begin
      if Texte'Length > 8_192 or else Texte'Length mod 2 /= 0 then
         raise Constraint_Error;
      end if;
      for I in Sortie'Range loop
         Sortie (I) := Character'Val
           (16 * Chiffre (Texte (Texte'First + 2 * I - 2))
            + Chiffre (Texte (Texte'First + 2 * I - 1)));
      end loop;
      return Sortie;
   end Decoder;
   procedure Emettre (Texte : String) is
   begin
      Ada.Text_IO.Put_Line (Texte);
      Ada.Text_IO.Flush;
   end Emettre;
   procedure Question
     (Message : String; Secret : Boolean; Reponse : out String;
      Dernier : out Natural; Annule : out Boolean)
   is
   begin
      Emettre ((if Secret then "S" else "P") & Encoder (Message));
      D.Lire_Reponse (Reponse, Dernier, Annule);
   end Question;
   procedure Information (Message : String) is
   begin
      Emettre ("I" & Encoder (Message));
   end Information;
   package Native is new Conversation_Pam
     (Question => Question, Information => Information);
   function Nombre (N : Natural) return String is
     (Ada.Strings.Fixed.Trim (N'Image, Ada.Strings.Both));
   procedure Executer_Worker (Utilisateur : String) is
      R : Native.Rapport;
   begin
      -- No service, user or path is accepted from the worker command line.
      -- The caller has independently revalidated root and PKEXEC_UID.
      if D.Lire_Commande /= "start" then raise D.Interrompu; end if;
      R := Native.Authentifier ("sorry-dave-esc-test", Utilisateur);
      Emettre ("D" & (if R.Authentifie then "1" else "0")
               & (if R.Compte_Autorise then "1" else "0") & ":"
               & Nombre (R.Questions_Secretes) & ":" & Nombre (Natural (R.Code)));
   end Executer_Worker;
   function Authentifier (Limite : Time) return Rapport is
      Processus : E.Process_Descriptor;
      Arguments : GNAT.OS_Lib.Argument_List := [1 => new String'("--pam-worker")];
      Lance : Boolean := False;
      Recolte_Echouee : Boolean := False;
      Recu : Boolean := False;
      Question_Ouverte : Boolean := False;
      Lecture : D.Lecture_Partielle;
      Complete : Boolean;
      Match : E.Expect_Match;
      Statut : Integer;
      R : Rapport;
      Nombre_Messages : Natural := 0;
      Sortie : String (1 .. 8_194) := [others => Character'Val (0)];
      Longueur : Natural := 0;
      Octets : constant GNAT.Regpat.Pattern_Matcher :=
        GNAT.Regpat.Compile (".+", GNAT.Regpat.Single_Line);
      Budget : constant Time := Clock + Seconds (180);
      Fin : constant Time := (if Limite < Budget then Limite else Budget);
      procedure Fermer is
      begin
         if Recolte_Echouee then raise Recolte_Impossible; end if;
         if Lance then
            -- GNAT.Expect.Close sends SIGKILL and waits for this exact child.
            Lance := False;
            begin
               E.Close (Processus, Statut);
               if Statut < 0 then raise Recolte_Impossible; end if;
            exception
               when others =>
                  Recolte_Echouee := True;
                  raise Recolte_Impossible;
            end;
         end if;
         D.Effacer_Texte (Lecture.Texte);
      end Fermer;
      function Entier (Texte : String) return Natural is
         N : Natural := 0;
      begin
         if Texte'Length not in 1 .. 6 then raise Constraint_Error; end if;
         for C of Texte loop
            if C not in '0' .. '9' then raise Constraint_Error; end if;
            N := N * 10 + Character'Pos (C) - Character'Pos ('0');
         end loop;
         return N;
      end Entier;
      procedure Traiter (Ligne : String) is
         Separateur : Natural;
      begin
         Nombre_Messages := Nombre_Messages + 1;
         if Recu or else Ligne'Length < 1 or else Nombre_Messages > 128 then
            raise Constraint_Error;
         end if;
         case Ligne (Ligne'First) is
            when 'I' | 'S' | 'P' =>
               if Question_Ouverte then raise Constraint_Error; end if;
               declare
                  Texte : constant String := Decoder (Ligne (Ligne'First + 1 .. Ligne'Last));
               begin
                  if Ligne (Ligne'First) = 'I' then D.Information (Texte);
                  else
                     Question_Ouverte := True;
                     D.Evenement ("prompt", Texte, """secret"":"
                                  & (if Ligne (Ligne'First) = 'S' then "true" else "false"));
                  end if;
               end;
            when 'D' =>
               if Question_Ouverte or else Ligne'Length < 7
                 or else Ligne (Ligne'First + 1) not in '0' .. '1'
                 or else Ligne (Ligne'First + 2) not in '0' .. '1'
                 or else Ligne (Ligne'First + 3) /= ':'
               then raise Constraint_Error; end if;
               Separateur := Ada.Strings.Fixed.Index (Ligne, ":", Ligne'First + 4);
               if Separateur = 0 then raise Constraint_Error; end if;
               R.Authentifie := Ligne (Ligne'First + 1) = '1';
               R.Compte_Autorise := Ligne (Ligne'First + 2) = '1';
               R.Questions_Secretes := Entier (Ligne (Ligne'First + 4 .. Separateur - 1));
               R.Code := Entier (Ligne (Separateur + 1 .. Ligne'Last));
               if R.Code > 255 or else R.Questions_Secretes > 128
                 or else (R.Compte_Autorise and then not R.Authentifie)
                 or else ((R.Code = 0) /= (R.Authentifie and R.Compte_Autorise))
               then raise Constraint_Error; end if;
               Recu := True;
            when others => raise Constraint_Error;
         end case;
      end Traiter;
   begin
      E.Non_Blocking_Spawn (Processus, "/proc/self/exe", Arguments,
                            Buffer_Size => 16_384, Err_To_Out => True);
      Lance := True;
      GNAT.OS_Lib.Free (Arguments (1));
      E.Send (Processus, "start");
      D.Information ("Appel PAM isolé démarré ; annulation disponible.");
      loop
         if Clock >= Fin then
            Fermer;
            return (Fin => Delai_Ecoule, others => <>);
         end if;
         D.Sonder (Lecture, Complete);
         if Complete then
            if Lecture.Texte (1 .. Lecture.Taille) = "cancel" then
               Fermer;
               return (Fin => Annulation, others => <>);
            elsif Question_Ouverte and then Lecture.Taille in 9 .. 1_033
              and then Lecture.Texte (1 .. 9) = "response:"
            then
               E.Send (Processus, Lecture.Texte (1 .. Lecture.Taille));
               Question_Ouverte := False;
               D.Effacer_Texte (Lecture.Texte);
               Lecture.Taille := 0;
            else D.Interrompre;
            end if;
         end if;
         begin
            E.Expect (Processus, Match, Octets,
                      Timeout => 20, Full_Buffer => True);
            if Match = E.Expect_Full_Buffer then raise Constraint_Error;
            elsif Match /= E.Expect_Timeout then
               declare
                  Fragment : constant String := E.Expect_Out (Processus);
               begin
                  for Octet of Fragment loop
                     if Octet = Character'Val (10) then
                        Traiter (Sortie (1 .. Longueur));
                        Longueur := 0;
                     else
                        if Longueur = Sortie'Length then raise Constraint_Error; end if;
                        Longueur := Longueur + 1;
                        Sortie (Longueur) := Octet;
                     end if;
                  end loop;
               end;
            end if;
         exception
            when E.Process_Died =>
               Fermer;
               if Lecture.Taille /= 0 then D.Interrompre; end if;
               if not Recu or else Statut /= 0 or else Longueur /= 0 then
                  return (others => <>);
               end if;
               R.Fin := Rapport_Natif;
               return R;
         end;
      end loop;
   exception
      when others =>
         GNAT.OS_Lib.Free (Arguments (1));
         Fermer;
         raise;
   end Authentifier;
end Pam_Supervise;
