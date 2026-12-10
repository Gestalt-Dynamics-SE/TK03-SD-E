with Ada.Command_Line;
with Inventory;
procedure Inventory_Probe is
begin
   if Ada.Command_Line.Argument_Count /= 1 then
      Ada.Command_Line.Set_Exit_Status (2);
      return;
   end if;
   Inventory.Display
     (Inventory.Collect (Ada.Command_Line.Argument (1), Deadline_MS => 150),
      JSON => True, Explain => False);
end Inventory_Probe;
