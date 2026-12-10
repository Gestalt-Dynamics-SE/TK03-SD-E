with Ada.Command_Line;
with Ada.Text_IO;
with Diagnostics;
with Inventory;

procedure GD_Fido2 is
   use Ada.Command_Line;
   JSON : Boolean := False;
   Explain : Boolean := False;
   Help : Boolean := False;
   Diagnose_Seen : Boolean := False;
   Devices : Boolean := False;
   Invalid : Boolean := False;
begin
   for I in 1 .. Argument_Count loop
      declare
         Arg : constant String := Argument (I);
      begin
         if Arg = "--json" and then not JSON then
            JSON := True;
         elsif Arg = "--explain" and then not Explain then
            Explain := True;
         elsif Arg = "--help" and then not Help then
            Help := True;
         elsif Arg = "diagnose" and then not Diagnose_Seen and then not Devices then
            Diagnose_Seen := True;
         elsif Arg = "devices" and then not Diagnose_Seen and then not Devices then
            Devices := True;
         else
            Invalid := True;
         end if;
      end;
   end loop;
   if Invalid or else (JSON and Explain)
     or else (Help and (JSON or Explain or Diagnose_Seen or Devices))
   then
      if JSON then
         Ada.Text_IO.Put_Line
           ("{""protocol_version"":1,""status"":""error"","
            & """error"":""invalid_arguments"",""changes_applied"":false}");
      else
         Ada.Text_IO.Put_Line
           (Ada.Text_IO.Standard_Error, "Arguments invalides. Utilisez --help.");
      end if;
      Set_Exit_Status (2);
      return;
   elsif Help then
      Ada.Text_IO.Put_Line ("Usage : gd_fido2 [diagnose | devices] [--json | --explain]");
      Ada.Text_IO.Put_Line ("Diagnostic preliminaire autonome, sans modification.");
      return;
   end if;
   if Devices then
      declare
         Result : constant Inventory.Report := Inventory.Inspect;
      begin
         Inventory.Display (Result, JSON, Explain);
         case Result.Status is
            when Inventory.Devices_Reported | Inventory.None_Visible =>
               Set_Exit_Status (3);
            when others => Set_Exit_Status (1);
         end case;
         return;
      end;
   end if;
   Diagnostics.Display (Diagnostics.Inspect, JSON, Explain);
   --  A preliminary inventory is not a complete authentication diagnostic.
   Set_Exit_Status (3);
exception
   when others =>
      Ada.Text_IO.Put_Line
        (Ada.Text_IO.Standard_Error, "Diagnostic interrompu : resultat non valide.");
      Set_Exit_Status (1);
end GD_Fido2;
