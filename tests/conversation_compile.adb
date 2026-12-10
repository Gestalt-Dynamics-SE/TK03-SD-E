with Ada.Command_Line;
with Conversation_Scenarios;
procedure Conversation_Compile is
begin
   if Ada.Command_Line.Argument_Count /= 1 then
      raise Program_Error with "Un chemin absolu de module PAM fictif est requis";
   end if;
   Conversation_Scenarios.Executer (Ada.Command_Line.Argument (1));
end Conversation_Compile;
