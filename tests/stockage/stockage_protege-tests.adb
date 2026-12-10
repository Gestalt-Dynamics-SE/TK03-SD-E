with Ada.Strings.Fixed;
package body Stockage_Protege.Tests is
   procedure Open (C : in out Context; Root : String; Owner : Interfaces.C.unsigned) is
   begin
      if Root'Length < 6 or else Root (Root'First .. Root'First + 4) /= "/tmp/"
        or else Ada.Strings.Fixed.Index (Root, "/../") /= 0
        or else Root (Root'Last - 2 .. Root'Last) = "/.."
      then
         raise Refus with "test root must be below /tmp";
      end if;
      for Char of Root loop
         if Char = ASCII.NUL then raise Refus with "test root contains NUL"; end if;
      end loop;
      Open_Root (C, Root, Owner, True);
   end Open;
end Stockage_Protege.Tests;
