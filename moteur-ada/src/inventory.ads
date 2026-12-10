with Ada.Strings.Unbounded;
package Inventory is
   type State is (Devices_Reported, None_Visible, Tool_Missing, Tool_Error,
                  Timed_Out, Output_Limit);
   type Report is record
      Status : State := Tool_Error;
      Listing : Ada.Strings.Unbounded.Unbounded_String;
   end record;
   --  Internal test seam. Production supplies only a fixed system executable.
   function Collect (Program : String; Deadline_MS : Positive := 3_000)
     return Report;
   function Inspect return Report;
   procedure Display (Result : Report; JSON : Boolean; Explain : Boolean);
end Inventory;
