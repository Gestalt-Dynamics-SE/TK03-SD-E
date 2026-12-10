with Enrolement_Outil.Tests;
with Ada.Command_Line;
with Ada.Directories;
with Ada.Text_IO;
with Ada.Strings.Unbounded;
with Ada.Real_Time;
with Dialogue_Moteur;
procedure Enrolement_Tests is
   use Ada.Strings.Unbounded;
   use Ada.Real_Time;
   R : Enrolement_Outil.Resultat;
   Mode : constant String := Ada.Command_Line.Argument (1);
   Prefix : constant String := Ada.Directories.Containing_Directory
     (Ada.Directories.Full_Name (Ada.Command_Line.Command_Name)) & "/";
   Started : constant Time := Clock;
begin
   if Mode = "pin-timeout" then
      R := Enrolement_Outil.Tests.Lancer (Prefix & "outil_enrolement_attente", True, 100);
      pragma Assert (not R.Reussi and Length (R.Enregistrement) = 0);
      pragma Assert (Clock - Started >= Milliseconds (90));
      pragma Assert (Clock - Started < Seconds (3));
      begin
         declare
            Ligne : constant String := Dialogue_Moteur.Lire_Commande;
         begin
            Ada.Text_IO.Put_Line ("unexpected command " & Ligne);
            raise Program_Error;
         end;
      exception
         when Dialogue_Moteur.Interrompu => Ada.Text_IO.Put_Line ("channel-closed");
      end;
   elsif Mode = "timeout" then
      R := Enrolement_Outil.Tests.Lancer (Prefix & "outil_enrolement_bloque", False, 100);
      pragma Assert (not R.Reussi and Length (R.Enregistrement) = 0);
      pragma Assert (Clock - Started >= Milliseconds (100));
      pragma Assert (Clock - Started < Seconds (3));
   elsif Mode = "overflow" then
      R := Enrolement_Outil.Tests.Lancer (Prefix & "outil_enrolement_bruyant", False);
      pragma Assert (not R.Reussi and Length (R.Enregistrement) = 0);
   else
      R := Enrolement_Outil.Tests.Lancer (Prefix & "outil_enrolement_simule", Mode /= "touch");
      if Mode = "cancel" then
         pragma Assert (not R.Reussi and Length (R.Enregistrement) = 0);
      else
         pragma Assert (R.Reussi);
         pragma Assert (To_String (R.Enregistrement) =
           "testuser:YQ==,Yg==,es256,+presence" & (if Mode = "pin" then "+pin" else ""));
      end if;
   end if;
   Ada.Text_IO.Put_Line ("PTY synthetic " & Mode & " passed");
end Enrolement_Tests;
