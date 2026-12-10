with Stockage_Protege;
with Stockage_Protege.Tests;
with Ada.Directories;
with Ada.Text_IO;
with Interfaces.C;
with Ada.Calendar.Formatting;
with Ada.Strings.Fixed;
with System;
procedure Stockage_Tests is
   use Stockage_Protege;
   use Interfaces.C;
   function Getuid return unsigned
     with Import, Convention => C, External_Name => "getuid";
   function Symlink (Source, Dest : char_array) return int
     with Import, Convention => C, External_Name => "symlink";
   function Link (Source, Dest : char_array) return int
     with Import, Convention => C, External_Name => "link";
   function Chmod (Path : char_array; Mode : unsigned) return int
     with Import, Convention => C, External_Name => "chmod";
   function Open (Path : char_array; Flags : int) return int
     with Import, Convention => C, External_Name => "open";
   function Flock (Fd : int; Op : int) return int
     with Import, Convention => C, External_Name => "flock";
   function Close_Fd (Fd : int) return int
     with Import, Convention => C, External_Name => "close";
   function Raw_Read (Fd : int; Buffer : System.Address; N : size_t) return long
     with Import, Convention => C, External_Name => "read";
   function Raw_Write (Fd : int; Buffer : System.Address; N : size_t) return long
     with Import, Convention => C, External_Name => "write";
   function Setx (Path, Name : char_array; Buffer : System.Address;
                  N : size_t; Flags : int) return int
     with Import, Convention => C, External_Name => "setxattr";
   function Getx (Path, Name : char_array; Buffer : System.Address;
                  N : size_t) return long
     with Import, Convention => C, External_Name => "getxattr";
   C : Context;
   Root : constant String := "/tmp/sorry-dave-esc-storage-test-" &
     Ada.Calendar.Formatting.Image (Ada.Calendar.Clock, Include_Time_Fraction => True);
   Keys : constant String := Root & "/etc/security/sorry-dave-esc/touch.keys";
   A, B : Snapshot;
   First, Second : Transaction_Id;
   Rejected : Boolean := False;
   procedure Write_File (Path, Data : String) is
      F : Ada.Text_IO.File_Type;
   begin
      Ada.Text_IO.Create (F, Ada.Text_IO.Out_File, Path);
      Ada.Text_IO.Put (F, Data);
      Ada.Text_IO.Close (F);
   end Write_File;
   procedure Reject_Read is
   begin
      Rejected := False;
      begin
         A := Read (C, Touch_Keys);
      exception when Refus => Rejected := True; end;
      pragma Assert (Rejected);
   end Reject_Read;
begin
   Ada.Directories.Create_Directory (Root);
   Stockage_Protege.Tests.Open (C, Root, Getuid);
   pragma Assert (Latest (C) = "");
   A := Read (C, Touch_Keys);
   pragma Assert (not Exists (A));
   declare
      Id : constant Transaction_Id := Apply (C, Touch_Keys, A, "");
      Empty : constant Snapshot := Read (C, Touch_Keys);
   begin
      pragma Assert (Hash (A) = Hash (Empty));
      pragma Assert (Fingerprint (A) /= Fingerprint (Empty));
      Rollback (C, Id);
   end;
   First := Apply (C, Touch_Keys, A, "first");
   pragma Assert (Latest (C) = First);
   B := Read (C, Touch_Keys);
   pragma Assert (Content (B) = "first");
   Second := Apply (C, Touch_Keys, B, "second");
   begin
      Rollback (C, First);
   exception when Refus => Rejected := True; end;
   pragma Assert (Rejected);
   Rollback (C, Second);
   pragma Assert (Content (Read (C, Touch_Keys)) = "first");
   Close (C);
   Stockage_Protege.Tests.Open (C, Root, Getuid);
   Rollback (C, First);
   pragma Assert (not Exists (Read (C, Touch_Keys)));
   --  An external write cannot be erased by rolling back our older transaction.
   First := Apply (C, Touch_Keys, Read (C, Touch_Keys), "managed");
   Write_File (Keys, "external");
   Rejected := False;
   begin Rollback (C, First);
   exception when Refus => Rejected := True; end;
   pragma Assert (Rejected);
   pragma Assert (Ada.Strings.Fixed.Index (Content (Read (C, Touch_Keys)), "external") = 1);
   --  Link and group-writable adversaries, all confined to this unique root.
   Ada.Directories.Delete_File (Keys);
   Write_File (Root & "/original", "original");
   pragma Assert (Symlink (To_C (Root & "/original"), To_C (Keys)) = 0);
   Reject_Read;
   Ada.Directories.Delete_File (Keys);
   pragma Assert (Link (To_C (Root & "/original"), To_C (Keys)) = 0);
   Reject_Read;
   Ada.Directories.Delete_File (Keys);
   Write_File (Keys, "mode");
   pragma Assert (Chmod (To_C (Keys), 8#666#) = 0);
   Reject_Read;
   pragma Assert (Chmod (To_C (Keys), 8#600#) = 0);
   declare
      Before_Mode : constant Snapshot := Read (C, Touch_Keys);
   begin
      pragma Assert (Chmod (To_C (Keys), 8#640#) = 0);
      pragma Assert (Hash (Before_Mode) = Hash (Read (C, Touch_Keys)));
      pragma Assert (Fingerprint (Before_Mode) /= Fingerprint (Read (C, Touch_Keys)));
      pragma Assert (Chmod (To_C (Keys), 8#600#) = 0);
   end;
   --  Owner mismatch is checked on the root descriptor itself.
   declare
      Wrong : Context;
   begin
      Rejected := False;
      begin Stockage_Protege.Tests.Open (Wrong, Root, Getuid + 1);
      exception when Refus => Rejected := True; end;
      pragma Assert (Rejected);
   end;
   --  flock contention does not rely on cooperating Ada instances.
   declare
      Fd : constant int := Open
        (To_C (Root & "/var/lib/sorry-dave-esc/transactions/lock"), 2);
   begin
      pragma Assert (Fd >= 0 and then Flock (Fd, 2 + 4) = 0);
      Rejected := False;
      begin Second := Apply (C, Touch_Keys, Read (C, Touch_Keys), "blocked");
      exception when Refus => Rejected := True; end;
      pragma Assert (Rejected);
      pragma Assert (Close_Fd (Fd) = 0);
   end;
   --  Known authselect symlinks are accepted; arbitrary links are rejected.
   Ada.Directories.Create_Path (Root & "/etc/pam.d");
   Ada.Directories.Create_Path (Root & "/etc/authselect");
   Write_File (Root & "/etc/authselect/system-auth", "auth required pam_unix.so");
   pragma Assert (Symlink (To_C ("../authselect/system-auth"),
                 To_C (Root & "/etc/pam.d/system-auth")) = 0);
   pragma Assert (Exists (Read_Inclusion (C, System_Auth)));
   Write_File (Root & "/etc/pam.d/common-account", "account required pam_unix.so");
   Write_File (Root & "/etc/pam.d/common-session", "session required pam_unix.so");
   Write_File (Root & "/etc/pam.d/common-session-noninteractive", "session required pam_limits.so");
   Write_File (Root & "/etc/pam.d/common-password", "password required pam_unix.so");
   pragma Assert (Exists (Read_Inclusion (C, Common_Account)));
   pragma Assert (Exists (Read_Inclusion (C, Common_Session)));
   pragma Assert (Exists (Read_Inclusion (C, Common_Session_Noninteractive)));
   pragma Assert (Exists (Read_Inclusion (C, Common_Password)));
   Ada.Directories.Delete_File (Root & "/etc/pam.d/system-auth");
   pragma Assert (Symlink (To_C (Root & "/original"),
                 To_C (Root & "/etc/pam.d/system-auth")) = 0);
   Rejected := False;
   begin A := Read_Inclusion (C, System_Auth);
   exception when Refus => Rejected := True; end;
   pragma Assert (Rejected);
   --  Preserve user attributes through replacement and rollback.
   declare
      Value : constant String := "attribute-value";
      Buffer : String (1 .. 64);
      N : long;
      Id : Transaction_Id;
      Before_Attrs : constant Snapshot := Read (C, Touch_Keys);
   begin
      pragma Assert (Setx (To_C (Keys), To_C ("user.sde-test"), Value'Address,
                          Value'Length, 0) = 0);
      pragma Assert (Hash (Before_Attrs) = Hash (Read (C, Touch_Keys)));
      pragma Assert (Fingerprint (Before_Attrs) /= Fingerprint (Read (C, Touch_Keys)));
      Id := Apply (C, Touch_Keys, Read (C, Touch_Keys), "attrs");
      N := Getx (To_C (Keys), To_C ("user.sde-test"), Buffer'Address, Buffer'Length);
      pragma Assert (N = Value'Length and then Buffer (1 .. Natural (N)) = Value);
      Rollback (C, Id);
      N := Getx (To_C (Keys), To_C ("user.sde-test"), Buffer'Address, Buffer'Length);
      pragma Assert (N = Value'Length and then Buffer (1 .. Natural (N)) = Value);
   end;
   --  Simulate interruption after mutation but before marking applied. The
   --  journal is changed only inside the disposable test root.
   declare
      Id : constant Transaction_Id := Apply (C, Pin_Keys, Read (C, Pin_Keys), "pin");
      Path : constant String := Root & "/var/lib/sorry-dave-esc/transactions/" & Id;
      Fd : int := Open (To_C (Path), 0);
      Buffer : String (1 .. 8_192);
      N : long;
      Position : Natural;
   begin
      pragma Assert (Fd >= 0);
      N := Raw_Read (Fd, Buffer'Address, Buffer'Length);
      pragma Assert (N > 0 and then N < Buffer'Length);
      pragma Assert (Close_Fd (Fd) = 0);
      Position := Ada.Strings.Fixed.Index (Buffer (1 .. Natural (N)), "7:applied");
      pragma Assert (Position > 0);
      Buffer (Position + 2 .. Position + 8) := "pending";
      Fd := Open (To_C (Path), 1 + 8#1000#);
      pragma Assert (Fd >= 0 and then Raw_Write (Fd, Buffer'Address, size_t (N)) = N);
      pragma Assert (Close_Fd (Fd) = 0);
      Close (C);
      Stockage_Protege.Tests.Open (C, Root, Getuid);
      Rejected := False;
      begin Second := Apply (C, Pin_Keys, Read (C, Pin_Keys), "must-refuse");
      exception when Refus => Rejected := True; end;
      pragma Assert (Rejected and then Latest (C) = Id);
      Rollback (C, Id);
      pragma Assert (not Exists (Read (C, Pin_Keys)));
   end;
   --  A test may start between the session's preliminary check and an Apply.
   --  Enforce the recovery barrier under the transaction lock as well.
   declare
      Id : constant Transaction_Id := Apply (C, Pam_Test, Read (C, Pam_Test), "test-only");
      Before_Key : constant Snapshot := Read (C, Pin_Keys);
   begin
      Rejected := False;
      begin Second := Apply (C, Pin_Keys, Before_Key, "must-refuse");
      exception when Refus => Rejected := True; end;
      pragma Assert (Rejected and then Latest (C) = Id);
      pragma Assert (Fingerprint (Read (C, Pin_Keys)) = Fingerprint (Before_Key));
      Rollback (C, Id);
      Second := Apply (C, Pin_Keys, Before_Key, "after-recovery");
      Rollback (C, Second);
   end;
   Close (C);
   Ada.Text_IO.Put_Line ("storage: create/replace/reopen/latest rollback/external change/links/modes/owner/flock/inclusions/xattrs/pending and PAM-test recovery passed");
end Stockage_Tests;
