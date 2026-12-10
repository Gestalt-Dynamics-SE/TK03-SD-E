with Ada.Text_IO;
with Ada.Real_Time;
with GNAT.Regpat;
with GNAT.Expect;
with GNAT.OS_Lib;

package body Inventory is
   use Ada.Strings.Unbounded;
   function Collect (Program : String; Deadline_MS : Positive := 3_000)
     return Report
   is
      use GNAT.Expect;
      use Ada.Real_Time;
      Process : Process_Descriptor;
      Started : Boolean := False;
      Match : Expect_Match;
      Code : Integer;
      Args : GNAT.OS_Lib.Argument_List := [1 => new String'("-L")];
      Result : Report;
      Deadline : constant Time := Clock + Milliseconds (Deadline_MS);
      Remaining : Integer;
      Any_Byte : constant GNAT.Regpat.Pattern_Matcher :=
        GNAT.Regpat.Compile (".", GNAT.Regpat.Single_Line);
   begin
      Non_Blocking_Spawn (Process, Program, Args, Buffer_Size => 1_024,
                          Err_To_Out => True);
      Started := True;
      GNAT.OS_Lib.Free (Args (1));
      loop
         Remaining := Integer (To_Duration (Deadline - Clock) * 1_000);
         if Remaining <= 0 then
            Result.Status := Timed_Out;
            exit;
         end if;
         begin
            Expect (Process, Match, Any_Byte,
                    Timeout => Remaining, Full_Buffer => True);
         exception
            when Process_Died =>
               Close (Process, Code);
               Started := False;
               if Code /= 0 then
                  Result.Status := Tool_Error;
               elsif Length (Result.Listing) = 0 then
                  Result.Status := None_Visible;
               else
                  Result.Status := Devices_Reported;
               end if;
               return Result;
         end;
         if Match = Expect_Timeout then
            Result.Status := Timed_Out;
            exit;
         elsif Match = Expect_Full_Buffer then
            Result.Status := Output_Limit;
            exit;
         else
            Append (Result.Listing, Expect_Out (Process));
            if Length (Result.Listing) > 8_192 then
               Result.Status := Output_Limit;
               exit;
            end if;
         end if;
      end loop;
      Close (Process);
      Started := False;
      Result.Listing := Null_Unbounded_String;
      return Result;
   exception
      when others =>
         GNAT.OS_Lib.Free (Args (1));
         if Started then
            Close (Process);
         end if;
         return (Status => Tool_Error, Listing => Null_Unbounded_String);
   end Collect;

   function Inspect return Report is
   begin
      --  Never execute a program supplied by the caller's PATH.
      if GNAT.OS_Lib.Is_Executable_File ("/usr/bin/fido2-token") then
         return Collect ("/usr/bin/fido2-token");
      elsif GNAT.OS_Lib.Is_Executable_File ("/bin/fido2-token") then
         return Collect ("/bin/fido2-token");
      end if;
      return (Status => Tool_Missing, Listing => Null_Unbounded_String);
   end Inspect;

   function Label (Value : State) return String is
   begin
      case Value is
         when Devices_Reported => return "devices_reported";
         when None_Visible => return "none_visible";
         when Tool_Missing => return "tool_missing";
         when Tool_Error => return "tool_error";
         when Timed_Out => return "timeout";
         when Output_Limit => return "output_limit";
      end case;
   end Label;

   procedure Display (Result : Report; JSON : Boolean; Explain : Boolean) is
      use Ada.Text_IO;
      Hex : constant String := "0123456789abcdef";
      Status : constant String :=
        (if Result.Status in Devices_Reported | None_Visible then "partial" else "error");
      procedure Safe_Text (Text : String) is
         N : Natural;
      begin
         for C of Text loop
            N := Character'Pos (C);
            if C = '"' or C = '\' then
               Put ('\'); Put (C);
            elsif N < 32 or N >= 127 then
               Put ("\u00" & Hex (N / 16 + 1) & Hex (N mod 16 + 1));
            else
               Put (C);
            end if;
         end loop;
      end Safe_Text;
   begin
      if JSON then
         Put ("{""protocol_version"":1,""module"":""fido2"","
              & """command"":""devices"",""mode"":""read_only"","
              & """status"":""" & Status & """,""inventory"":"""
              & Label (Result.Status) & """,""listing_escaped_bytes"":""");
         Safe_Text (To_String (Result.Listing));
         Put_Line (""",""authentication"":""not_tested"","
                   & """password_fallback"":""not_verified"",""changes_applied"":false}");
      else
         Put_Line ("FIDO2 / LECTURE SEULE - " & Label (Result.Status));
         Safe_Text (To_String (Result.Listing));
         New_Line;
         Put_Line ("Authentification et secours par mot de passe : non verifies.");
         if Explain then
            Put_Line ("none_visible : aucune cle visible, pas une preuve d'absence physique.");
            Put_Line ("tool_error : echec de l'outil ; les droits peuvent etre en cause.");
            Put_Line ("devices_reported : enumeration seulement, capacites non testees.");
            Put_Line ("Aucun PIN demande. Delai limite a 3 secondes, sortie a 8 Kio.");
         end if;
      end if;
   end Display;
end Inventory;
