with Ada.Text_IO;
procedure Outil_Enrolement_Bruyant is
begin
   for I in 1 .. 100 loop Ada.Text_IO.Put ([1 .. 1_024 => 'X']); end loop;
   Ada.Text_IO.Flush;
end Outil_Enrolement_Bruyant;
