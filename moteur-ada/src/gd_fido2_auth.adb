with Ada.Command_Line;
with Dialogue_Moteur;
with Session_Authentification;
procedure GD_Fido2_Auth is
begin
   if Ada.Command_Line.Argument_Count /= 1 then
      Ada.Command_Line.Set_Exit_Status (2);
      return;
   end if;
   if Ada.Command_Line.Argument (1) = "--session" then
      Session_Authentification.Executer;
   elsif Ada.Command_Line.Argument (1) = "--restore-last" then
      Session_Authentification.Executer (Restaurer_Seulement => True);
   elsif Ada.Command_Line.Argument (1) = "--pam-worker" then
      Session_Authentification.Executer_Worker;
   else
      Ada.Command_Line.Set_Exit_Status (2);
   end if;
exception
   when Session_Authentification.Echec_Rapporte =>
      Ada.Command_Line.Set_Exit_Status (1);
   when others =>
      Dialogue_Moteur.Evenement
        ("result", "Session refusée ou interrompue. Autorisation administrateur et stockage protégé requis.",
         """status"":""error""");
      Ada.Command_Line.Set_Exit_Status (1);
end GD_Fido2_Auth;
