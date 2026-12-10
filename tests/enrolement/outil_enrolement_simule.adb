with Ada.Command_Line;
with Ada.Text_IO;
with GNAT.OS_Lib;
procedure Outil_Enrolement_Simule is
   use Ada.Text_IO;
   PIN : constant Boolean := Ada.Command_Line.Argument_Count = 7;
   Terminal : File_Type;
   Ligne : String (1 .. 128);
   Last : Natural;
   Args : GNAT.OS_Lib.Argument_List := [1 => new String'("-echo")];
   Code : Integer;
begin
   -- Opens the controlling PTY, not stdin; emulates readpassphrase placement.
   Code := GNAT.OS_Lib.Spawn ("/usr/bin/stty", Args);
   GNAT.OS_Lib.Free (Args (1));
   if Code /= 0 then Ada.Command_Line.Set_Exit_Status (3); return; end if;
   Open (Terminal, In_File, "/dev/tty");
   if PIN then
      Put ("Enter PIN"); Flush;
      delay 0.025;
      Put (" for /dev/fake: "); Flush;
      Get_Line (Terminal, Ligne, Last);
      if Ligne (1 .. Last) /= "1234" then
         Ada.Command_Line.Set_Exit_Status (4); return;
      end if;
   end if;
   Close (Terminal);
   Put ("testuser:YQ==,Yg==,es256,+presence" & (if PIN then "+pin" else ""));
   Flush;
end Outil_Enrolement_Simule;
