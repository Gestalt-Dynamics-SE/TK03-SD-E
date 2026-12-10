with Ada.Command_Line;
with Ada.Real_Time;
with Ada.Text_IO;
with Pam_Supervise;
procedure Test_Supervision_Pam is
   use Ada.Real_Time;
   use type Pam_Supervise.Fin_Appel;
   Fichier : Ada.Text_IO.File_Type;
   Scenario : constant String := "build/supervision-tests/scenario";
   procedure Verifier (Mode : String; Fin : Pam_Supervise.Fin_Appel) is
      R : Pam_Supervise.Rapport;
   begin
      Ada.Text_IO.Create (Fichier, Ada.Text_IO.Out_File, Scenario);
      Ada.Text_IO.Put_Line (Fichier, Mode);
      Ada.Text_IO.Close (Fichier);
      begin
         R := Pam_Supervise.Authentifier (Clock + Milliseconds (200));
         if R.Fin /= Fin then raise Program_Error with Mode; end if;
      exception
         when Constraint_Error =>
            if Fin /= Pam_Supervise.Protocole_Refuse then raise; end if;
      end;
   end Verifier;
begin
   if Ada.Command_Line.Argument_Count = 1 then
      if Ada.Command_Line.Argument (1) /= "--pam-worker" then raise Program_Error; end if;
      Ada.Text_IO.Open (Fichier, Ada.Text_IO.In_File, Scenario);
      declare
         Mode : constant String := Ada.Text_IO.Get_Line (Fichier);
      begin
         Ada.Text_IO.Close (Fichier);
         if Mode = "silent" then
            delay 300.0;
         elsif Mode = "invalid" then
            Ada.Text_IO.Put_Line ("D12:1:0");
         elsif Mode = "flood" then
            Ada.Text_IO.Put_Line ([1 .. 20_000 => 'x']);
         else
            Ada.Text_IO.Put_Line ("D11:1:0");
            Ada.Text_IO.Flush;
            if Mode = "tail" then Ada.Text_IO.Put ("unfinished");
            elsif Mode = "duplicate" then Ada.Text_IO.Put_Line ("D11:1:0");
            elsif Mode = "exit-error" then Ada.Command_Line.Set_Exit_Status (2);
            elsif Mode = "report-without-exit" then delay 300.0;
            elsif Mode /= "valid" then raise Program_Error;
            end if;
         end if;
      end;
      return;
   end if;
   Verifier ("valid", Pam_Supervise.Rapport_Natif);
   Verifier ("tail", Pam_Supervise.Protocole_Refuse);
   Verifier ("duplicate", Pam_Supervise.Protocole_Refuse);
   Verifier ("invalid", Pam_Supervise.Protocole_Refuse);
   Verifier ("flood", Pam_Supervise.Protocole_Refuse);
   Verifier ("exit-error", Pam_Supervise.Protocole_Refuse);
   Verifier ("report-without-exit", Pam_Supervise.Delai_Ecoule);
   Verifier ("silent", Pam_Supervise.Delai_Ecoule);
   Ada.Text_IO.Put_Line ("TIMEOUT_REAPED");
end Test_Supervision_Pam;
