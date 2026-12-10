with Ada.Environment_Variables;
with Ada.Text_IO;
with GNAT.OS_Lib;
procedure Outil_Enrolement_Attente is
   use Ada.Text_IO;
   PID_File : File_Type;
   Terminal : File_Type;
   Ligne : String (1 .. 128);
   Dernier : Natural;
begin
   Create (PID_File, Out_File, Ada.Environment_Variables.Value ("GD_TEST_PID_FILE"));
   Put_Line (PID_File, Integer'Image (GNAT.OS_Lib.Pid_To_Integer (GNAT.OS_Lib.Current_Process_Id)));
   Close (PID_File);
   Open (Terminal, In_File, "/dev/tty");
   Put ("Enter PIN for /dev/fake: ");
   Flush;
   Get_Line (Terminal, Ligne, Dernier);
   Close (Terminal);
   -- The test never responds. Reaching this point would be unexpected.
   Put_Line ("unexpected response length" & Natural'Image (Dernier));
end Outil_Enrolement_Attente;
