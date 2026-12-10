with Interfaces;
with System;
with GNAT.SHA256;
with Ada.Strings.Fixed;
with Interfaces.C.Strings;

package body Stockage_Protege is
   use Interfaces.C;
   use type Interfaces.Unsigned_16;
   use type Interfaces.Unsigned_32;
   use type Interfaces.Unsigned_64;
   use type System.Address;
   --  Linux UAPI statx: fixed 256-byte layout, not libc's architecture-specific
   --  struct stat. Only stable fields in the first 64 bytes are consumed.
   type Tail_Array is array (1 .. 24) of Interfaces.Unsigned_64;
   type Stat_Data is record
      Mask, Block_Size : Interfaces.Unsigned_32;
      Attributes_Bits : Interfaces.Unsigned_64;
      Links, Uid, Gid : Interfaces.Unsigned_32;
      Mode, Spare : Interfaces.Unsigned_16;
      Inode, Size, Blocks, Attribute_Mask : Interfaces.Unsigned_64;
      Tail : Tail_Array;
   end record with Convention => C, Size => 256 * 8;
   function Openat (Dir : int; Name : char_array; Flags : int;
                    Mode : unsigned := 0) return int
     with Import, Convention => C, External_Name => "openat";
   function Statx (Fd : int; Name : char_array; Flags : int; Mask : unsigned;
                   Data : out Stat_Data) return int
     with Import, Convention => C, External_Name => "statx";
   function C_Close (Fd : int) return int
     with Import, Convention => C, External_Name => "close";
   function C_Read (Fd : int; Buffer : System.Address; N : size_t) return long
     with Import, Convention => C, External_Name => "read";
   function C_Write (Fd : int; Buffer : System.Address; N : size_t) return long
     with Import, Convention => C, External_Name => "write";
   function Sync (Fd : int) return int
     with Import, Convention => C, External_Name => "fsync";
   function Mkdirat (Dir : int; Name : char_array; Mode : unsigned) return int
     with Import, Convention => C, External_Name => "mkdirat";
   function Renameat (A : int; Old : char_array; B : int; New_Name : char_array)
                      return int
     with Import, Convention => C, External_Name => "renameat";
   function Unlinkat (Dir : int; Name : char_array; Flags : int) return int
     with Import, Convention => C, External_Name => "unlinkat";
   function Chmod (Fd : int; Mode : unsigned) return int
     with Import, Convention => C, External_Name => "fchmod";
   function Chown (Fd : int; Uid, Gid : unsigned) return int
     with Import, Convention => C, External_Name => "fchown";
   function Flock (Fd : int; Operation : int) return int
     with Import, Convention => C, External_Name => "flock";
   function Listx (Fd : int; Buffer : System.Address; N : size_t) return long
     with Import, Convention => C, External_Name => "flistxattr";
   function Getx (Fd : int; Name : char_array; Buffer : System.Address;
                  N : size_t) return long
     with Import, Convention => C, External_Name => "fgetxattr";
   function Setx (Fd : int; Name : char_array; Buffer : System.Address;
                  N : size_t; Flags : int) return int
     with Import, Convention => C, External_Name => "fsetxattr";
   function Random (Buffer : System.Address; N : size_t; Flags : unsigned)
                    return long
     with Import, Convention => C, External_Name => "getrandom";
   function Errno return access int
     with Import, Convention => C, External_Name => "__errno_location";
   function SELinux_Enabled return int
     with Import, Convention => C, External_Name => "is_selinux_enabled";
   function Label_Open (Backend : unsigned; Options : System.Address;
                        Count : unsigned) return System.Address
     with Import, Convention => C, External_Name => "selabel_open";
   procedure Label_Close (Handle : System.Address)
     with Import, Convention => C, External_Name => "selabel_close";
   function Label_Lookup (Handle : System.Address;
                          Label : out Interfaces.C.Strings.chars_ptr;
                          Path : char_array; Mode : int) return int
     with Import, Convention => C, External_Name => "selabel_lookup_raw";
   procedure Free_Label (Label : Interfaces.C.Strings.chars_ptr)
     with Import, Convention => C, External_Name => "freecon";
   function Set_Label (Fd : int; Label : char_array) return int
     with Import, Convention => C, External_Name => "fsetfilecon_raw";
   No_Follow : constant := 8#400000#;
   Directory : constant := 8#200000#;
   Cloexec : constant := 8#2000000#;
   Nonblock : constant := 8#4000#;
   Create_Excl : constant := 8#100# + 8#200#;
   No_Id : constant Transaction_Id := [others => '0'];
   Journal_Limit : constant := Max_Content * 5;
   procedure Check (OK : Boolean; Message : String) is
   begin
      if not OK then raise Refus with Message; end if;
   end Check;
   procedure Dispose (Fd : in out int) is
      Result : int;
   begin
      if Fd >= 0 then
         Result := C_Close (Fd);
         Fd := -1;
         Check (Result = 0, "close failed");
      end if;
   end Dispose;
   function Info (Fd : int; Owner : unsigned; Is_Dir : Boolean := False)
                  return Stat_Data is
      S : Stat_Data;
   begin
      Check (Statx (Fd, To_C (""), 16#1000#, 16#7FF#, S) = 0, "statx failed");
      Check ((S.Mask and 16#7FF#) = 16#7FF#, "statx incomplete");
      Check (S.Uid = Interfaces.Unsigned_32 (Owner)
             and then (S.Mode and 8#7022#) = 0, "unsafe owner or mode");
      Check ((S.Mode and 8#170000#) =
               (if Is_Dir then 8#40000# else 8#100000#), "wrong file type");
      if not Is_Dir then Check (S.Links = 1, "hard link refused"); end if;
      return S;
   end Info;
   procedure Validate_Dir (Fd : int; Owner : unsigned) is
      S : constant Stat_Data := Info (Fd, Owner, True);
   begin
      Check (S.Links >= 1, "invalid directory");
   end Validate_Dir;
   procedure Open_Root (C : in out Context; Path : String;
                        Owner : unsigned; Test_Mode : Boolean) is
   begin
      Check (C.Root = -1, "context already open");
      C.Root := Openat (-100, To_C (Path), Directory + No_Follow + Cloexec);
      Check (C.Root >= 0, "root open failed");
      C.Owner := Owner;
      C.Test_Mode := Test_Mode;
      C.Root_Path := To_Unbounded_String (Path);
      Validate_Dir (C.Root, Owner);
   exception
      when others => Dispose (C.Root); raise;
   end Open_Root;
   procedure Open_Production (C : in out Context) is
   begin
      Open_Root (C, "/", 0, False);
   end Open_Production;
   procedure Close (C : in out Context) is
   begin
      Dispose (C.Root);
   end Close;
   function Walk (C : Context; Path : String; Create : Boolean := False;
                  Missing_Allowed : Boolean := False)
                  return int is
      Current : int := -1;
      Next : int := -1;
      Start : Positive := Path'First;
   begin
      Check (C.Root >= 0, "closed context");
      Current := Openat (C.Root, To_C ("."), Directory + No_Follow + Cloexec);
      Check (Current >= 0, "directory duplicate failed");
      for I in Path'First .. Path'Last + 1 loop
         if I > Path'Last or else Path (I) = '/' then
            declare
               Part : constant String := Path (Start .. I - 1);
            begin
               Check (Part'Length > 0 and Part /= "." and Part /= "..",
                      "invalid component");
               Next := Openat (Current, To_C (Part), Directory + No_Follow + Cloexec);
               if Next < 0 and then Errno.all = 2 and then Create then
                  Check (Mkdirat (Current, To_C (Part), 8#700#) = 0,
                         "directory creation failed");
                  Check (Sync (Current) = 0, "directory creation sync failed");
                  Next := Openat (Current, To_C (Part), Directory + No_Follow + Cloexec);
               end if;
               if Next < 0 and then Errno.all = 2 and then Missing_Allowed then
                  Dispose (Current);
                  return -1;
               end if;
               Check (Next >= 0, "directory refused: " & Part);
               Validate_Dir (Next, C.Owner);
               Dispose (Current);
               Current := Next;
               Next := -1;
               Start := I + 1;
            end;
         end if;
      end loop;
      return Current;
   exception
      when others => Dispose (Next); Dispose (Current); raise;
   end Walk;
   function Parent (C : Context; T : Target; Create : Boolean := False) return int is
   begin
      return Walk (C, (case T is
         when Touch_Keys | Pin_Keys => "etc/security/sorry-dave-esc",
         when Pam_Sudo | Pam_Test => "etc/pam.d"), Create,
                   Missing_Allowed => not Create);
   end Parent;
   function Name (T : Target) return String is
     (case T is when Touch_Keys => "touch.keys", when Pin_Keys => "pin.keys",
      when Pam_Sudo => "sudo", when Pam_Test => "sorry-dave-esc-test");
   function Load (C : Context; Dir : int; File_Name : String;
                  Limit : Positive := Max_Content) return Snapshot is
      Fd : int := -1;
      S, After : Stat_Data;
      Result : Snapshot;
      Buffer : String (1 .. 8_192);
      Count : long;
      Names : String (1 .. 65_536);
      Last : Natural;
      First : Positive := 1;
      Attribute_Bytes : Natural := 0;
   begin
      Fd := Openat (Dir, To_C (File_Name), No_Follow + Cloexec + Nonblock);
      if Fd < 0 and then Errno.all = 2 then return Result; end if;
      Check (Fd >= 0, "file open refused");
      S := Info (Fd, C.Owner);
      Check (S.Size <= Interfaces.Unsigned_64 (Limit), "file too large");
      Result.Present := True;
      Result.Mode := unsigned (S.Mode and 8#777#);
      Result.Uid := unsigned (S.Uid);
      Result.Gid := unsigned (S.Gid);
      loop
         Count := C_Read (Fd, Buffer'Address, Buffer'Length);
         Check (Count >= 0, "read failed");
         exit when Count = 0;
         Check (Length (Result.Data) + Natural (Count) <= Limit, "read limit");
         Append (Result.Data, Buffer (1 .. Natural (Count)));
      end loop;
      Count := Listx (Fd, Names'Address, Names'Length);
      Check (Count >= 0, "xattr list failed");
      Last := Natural (Count);
      for I in 1 .. Last loop
         if Names (I) = ASCII.NUL then
            declare
               Key : constant String := Names (First .. I - 1);
               Value : String (1 .. 65_536);
               N : long;
            begin
               Check (Key /= "security.ima" and Key /= "security.evm",
                      "IMA/EVM protected file");
               N := Getx (Fd, To_C (Key), Value'Address, Value'Length);
               Check (N >= 0, "xattr read failed");
               Attribute_Bytes := Attribute_Bytes + Key'Length + Natural (N);
               Check (Attribute_Bytes <= 262_144, "xattrs total limit");
               Result.Attrs.Insert (Key, Value (1 .. Natural (N)));
               First := I + 1;
            end;
         end if;
      end loop;
      Check (First = Last + 1, "malformed xattr list");
      After := Info (Fd, C.Owner);
      --  ctime/mtime are in Tail; read-only access may change atime (1..2).
      Check (S.Inode = After.Inode and S.Size = After.Size
             and S.Mode = After.Mode and S.Uid = After.Uid and S.Gid = After.Gid
             and S.Tail (5 .. 8) = After.Tail (5 .. 8), "file changed while read");
      Dispose (Fd);
      return Result;
   exception
      when others => Dispose (Fd); raise;
   end Load;
   function Read (C : Context; T : Target) return Snapshot is
      Dir : int := Parent (C, T);
      Result : Snapshot;
   begin
      if Dir < 0 then return Result; end if;
      Result := Load (C, Dir, Name (T));
      Dispose (Dir);
      return Result;
   exception
      when others => Dispose (Dir); raise;
   end Read;
   function Exists (S : Snapshot) return Boolean is (S.Present);
   function Content (S : Snapshot) return String is (To_String (S.Data));
   function Hash (S : Snapshot) return String is (GNAT.SHA256.Digest (Content (S)));
   function Equal (A, B : Snapshot) return Boolean is
      use type Attributes.Map;
   begin
      return A.Present = B.Present and then
        (not A.Present or else
         (A.Mode = B.Mode and A.Uid = B.Uid and A.Gid = B.Gid
          and A.Data = B.Data and A.Attrs = B.Attrs));
   end Equal;
   function New_Id return Transaction_Id is
      Bytes : String (1 .. 16);
      Hex : constant String := "0123456789abcdef";
      Id : Transaction_Id;
   begin
      Check (Random (Bytes'Address, Bytes'Length, 0) = Bytes'Length,
             "getrandom failed");
      for I in Bytes'Range loop
         Id (2 * I - 1) := Hex (Character'Pos (Bytes (I)) / 16 + 1);
         Id (2 * I) := Hex (Character'Pos (Bytes (I)) mod 16 + 1);
      end loop;
      return Id;
   end New_Id;
   procedure Valid_Id (Id : String) is
   begin
      Check (Id'Length = 32, "invalid transaction id");
      for C of Id loop
         Check (C in '0' .. '9' | 'a' .. 'f', "invalid transaction id");
      end loop;
   end Valid_Id;
   procedure Write_All (Fd : int; Data : String) is
      Offset : Natural := 0;
      N : long;
   begin
      while Offset < Data'Length loop
         N := C_Write (Fd, Data (Data'First + Offset)'Address,
                       size_t (Data'Length - Offset));
         Check (N > 0, "write failed");
         Offset := Offset + Natural (N);
      end loop;
   end Write_All;
   procedure Put (C : Context; Dir : int; File_Name : String; S : Snapshot) is
      Fd : int := -1;
      Tmp : constant String := ".sde-" & New_Id;
      Temp_Exists : Boolean := False;
      Current : Snapshot;
      Removed : int;
   begin
      if not S.Present then
         Removed := Unlinkat (Dir, To_C (File_Name), 0);
         Check (Removed = 0 or else Errno.all = 2, "unlink failed");
         Check (Sync (Dir) = 0, "unlink sync failed");
         return;
      end if;
      Fd := Openat (Dir, To_C (Tmp), 1 + Create_Excl + No_Follow + Cloexec, 8#600#);
      Check (Fd >= 0, "temporary open failed");
      Temp_Exists := True;
      Check (Chown (Fd, S.Uid, S.Gid) = 0, "chown failed");
      Check (Chmod (Fd, S.Mode) = 0, "chmod failed");
      Write_All (Fd, Content (S));
      for Cursor in S.Attrs.Iterate loop
         declare
            Key : constant String := Attributes.Key (Cursor);
            Value : constant String := Attributes.Element (Cursor);
         begin
            if Key = "security.selinux" then
               Check (Value'Length > 0 and then Value (Value'Last) = ASCII.NUL,
                      "SELinux xattr missing terminator");
               Check (Set_Label (Fd, To_C (Value (Value'First .. Value'Last - 1))) = 0,
                      "SELinux label write failed");
            else
               Check (Setx (Fd, To_C (Key), Value'Address, Value'Length, 0) = 0,
                      "xattr write failed");
            end if;
         end;
      end loop;
      Check (Sync (Fd) = 0, "file sync failed");
      Dispose (Fd);
      Current := Load (C, Dir, Tmp, Journal_Limit);
      --  Extra inherited ACLs or SELinux labels must not be silently accepted.
      --  Existing files preserve all xattrs. New labels need a separate reviewed
      --  selabel adapter; this primitive refuses rather than mislabels a file.
      Check (Equal (Current, S), "temporary metadata mismatch (ACL/SELinux): " &
          "mode=" & Current.Mode'Image & "/" & S.Mode'Image &
          " attrs=" & Current.Attrs.Length'Image & "/" & S.Attrs.Length'Image &
          " data=" & Boolean'Image (Current.Data = S.Data) &
          " selinux=" & Boolean'Image (Current.Attrs.Contains ("security.selinux")) &
          "/" & Boolean'Image (S.Attrs.Contains ("security.selinux")));
      Check (Renameat (Dir, To_C (Tmp), Dir, To_C (File_Name)) = 0,
             "atomic rename failed");
      Temp_Exists := False;
      Check (Sync (Dir) = 0, "rename sync failed; recovery required");
   exception
      when others =>
         Dispose (Fd);
         if Temp_Exists then
            Removed := Unlinkat (Dir, To_C (Tmp), 0);
            Check (Removed = 0, "temporary cleanup failed");
         end if;
         raise;
   end Put;
   function Number (N : unsigned) return String is
     (Ada.Strings.Fixed.Trim (N'Image, Ada.Strings.Both));
   procedure Field (Buffer : in out Unbounded_String; Value : String) is
   begin
      Append (Buffer, Number (unsigned (Value'Length)) & ":" & Value);
   end Field;
   procedure Encode (Buffer : in out Unbounded_String; S : Snapshot) is
   begin
      Field (Buffer, (if S.Present then "1" else "0"));
      Field (Buffer, Number (S.Mode));
      Field (Buffer, Number (S.Uid));
      Field (Buffer, Number (S.Gid));
      Field (Buffer, Content (S));
      Field (Buffer, Hash (S));
      Field (Buffer, Number (unsigned (S.Attrs.Length)));
      for Cursor in S.Attrs.Iterate loop
         Field (Buffer, Attributes.Key (Cursor));
         Field (Buffer, Attributes.Element (Cursor));
      end loop;
   end Encode;
   function Fingerprint (S : Snapshot) return String is
      Buffer : Unbounded_String;
   begin
      Encode (Buffer, S);
      return GNAT.SHA256.Digest (To_String (Buffer));
   end Fingerprint;
   function Take (Buffer : String; Offset : in out Positive) return String is
      First : constant Positive := Offset;
      N : Natural := 0;
   begin
      while Offset <= Buffer'Last and then Buffer (Offset) /= ':' loop
         Check (Offset - First < 9 and then Buffer (Offset) in '0' .. '9',
                "journal length invalid");
         N := N * 10 + Character'Pos (Buffer (Offset)) - Character'Pos ('0');
         Offset := Offset + 1;
      end loop;
      Check (Offset > First and Offset <= Buffer'Last, "journal truncated");
      Offset := Offset + 1;
      Check (N <= Buffer'Last - Offset + 1, "journal field truncated");
      declare
         Result : constant String := Buffer (Offset .. Offset + N - 1);
      begin
         Offset := Offset + N;
         return Result;
      end;
   end Take;
   function Decode (C : Context; Buffer : String; Offset : in out Positive)
                    return Snapshot is
      S : Snapshot;
      Present : constant String := Take (Buffer, Offset);
      Count : Natural;
      Total : Natural := 0;
   begin
      Check (Present = "0" or Present = "1", "journal presence invalid");
      S.Present := Present = "1";
      S.Mode := unsigned'Value (Take (Buffer, Offset));
      S.Uid := unsigned'Value (Take (Buffer, Offset));
      S.Gid := unsigned'Value (Take (Buffer, Offset));
      Check ((not S.Present or else S.Uid = C.Owner)
             and S.Mode <= 8#777# and (S.Mode and 8#22#) = 0,
             "journal metadata invalid");
      S.Data := To_Unbounded_String (Take (Buffer, Offset));
      Check (Length (S.Data) <= Max_Content, "journal content too large");
      Check (Take (Buffer, Offset) = Hash (S), "journal hash mismatch");
      Count := Natural'Value (Take (Buffer, Offset));
      Check (Count <= 1_024, "journal attrs limit");
      for I in 1 .. Count loop
         declare
            Key : constant String := Take (Buffer, Offset);
            Value : constant String := Take (Buffer, Offset);
         begin
            Total := Total + Key'Length + Value'Length;
            Check (Total <= 262_144 and Key'Length > 0 and Key'Length <= 255
                   and Key /= "security.ima" and Key /= "security.evm",
                   "journal xattr invalid");
            for Char of Key loop
               Check (Char /= ASCII.NUL, "journal xattr NUL");
            end loop;
            S.Attrs.Insert (Key, Value);
         end;
      end loop;
      return S;
   end Decode;
   procedure Set_New_Label (C : Context; Logical : String; S : in out Snapshot) is
      use Interfaces.C.Strings;
      Handle : System.Address := System.Null_Address;
      Label : chars_ptr := Null_Ptr;
      Enabled : constant int := SELinux_Enabled;
      Root_Label : String (1 .. 4_096);
      Label_Size : long;
      Path : constant String :=
        (if C.Test_Mode then To_String (C.Root_Path) & Logical else Logical);
      Lookup_Result : int;
   begin
      Check (Enabled >= 0, "SELinux state unknown");
      if Enabled = 0 then
         --  A mount namespace may hide selinuxfs while the filesystem still
         --  carries/enforces labels. Do not infer absence from selinuxfs alone.
         Label_Size := Getx (C.Root, To_C ("security.selinux"),
                            Root_Label'Address, Root_Label'Length);
         if Label_Size < 0 and then Errno.all in 61 | 95 then return; end if;
         Check (Label_Size > 0, "SELinux label state unknown");
      end if;
      Handle := Label_Open (0, System.Null_Address, 0);
      Check (Handle /= System.Null_Address, "SELinux policy unavailable");
      Lookup_Result := Label_Lookup (Handle, Label, To_C (Path), int (8#100000# + S.Mode));
      if Lookup_Result /= 0 and C.Test_Mode then
         --  Fedora policy deliberately labels /tmp with <<none>> (inherit).
         --  This branch exists only in the separately compiled test context.
         Label_Size := Getx (C.Root, To_C ("security.selinux"),
                            Root_Label'Address, Root_Label'Length);
         Check (Label_Size > 0, "test root label unavailable");
         S.Attrs.Insert ("security.selinux", Root_Label (1 .. Natural (Label_Size)));
         Label_Close (Handle);
         Handle := System.Null_Address;
         return;
      end if;
      Check (Lookup_Result = 0, "SELinux path label lookup failed");
      S.Attrs.Insert ("security.selinux", Value (Label) & ASCII.NUL);
      Free_Label (Label);
      Label := Null_Ptr;
      Label_Close (Handle);
      Handle := System.Null_Address;
   exception
      when others =>
         if Label /= Null_Ptr then Free_Label (Label); end if;
         if Handle /= System.Null_Address then Label_Close (Handle); end if;
         raise;
   end Set_New_Label;
   function System_File (C : Context; Data : String; Logical : String)
                         return Snapshot is
      S : Snapshot;
   begin
      S.Present := True;
      S.Uid := C.Owner;
      S.Gid := C.Owner;
      S.Data := To_Unbounded_String (Data);
      Set_New_Label (C, Logical, S);
      return S;
   end System_File;
   function Head (C : Context; Dir : int) return Transaction_Id is
      S : constant Snapshot := Load (C, Dir, "HEAD");
   begin
      if not S.Present then return No_Id; end if;
      Valid_Id (Content (S));
      return Content (S);
   end Head;
   function Latest (C : Context) return String is
      Dir : int := -1;
      Id : Transaction_Id;
   begin
      Dir := Walk (C, "var/lib/sorry-dave-esc/transactions", Missing_Allowed => True);
      if Dir < 0 then return ""; end if;
      Id := Head (C, Dir);
      Dispose (Dir);
      return (if Id = No_Id then "" else Id);
   exception
      when others => Dispose (Dir); raise;
   end Latest;
   function Read_Inclusion (C : Context; Item : Inclusion) return Snapshot is
      function Readlinkat (Dir : int; File_Name : char_array;
                           Buffer : System.Address; Size : size_t) return long
        with Import, Convention => C, External_Name => "readlinkat";
      File_Name : constant String := (case Item is
         when System_Auth => "system-auth", when Password_Auth => "password-auth",
         when Common_Auth => "common-auth", when Common_Account => "common-account",
         when Common_Session => "common-session",
         when Common_Session_Noninteractive => "common-session-noninteractive",
         when Common_Password => "common-password", when Vendor_Sudo => "sudo");
      Dir : int := -1;
      Result : Snapshot;
      Link : String (1 .. 256);
      Count : long;
   begin
      if Item = Vendor_Sudo then
         Dir := Walk (C, "usr/lib/pam.d", Missing_Allowed => True);
      else Dir := Walk (C, "etc/pam.d", Missing_Allowed => True);
      end if;
      if Dir < 0 then
         if Item = Vendor_Sudo then return Result; end if;
         Dir := Walk (C, "usr/lib/pam.d", Missing_Allowed => True);
         if Dir < 0 then return Result; end if;
         Result := Load (C, Dir, File_Name);
         Dispose (Dir);
         return Result;
      end if;
      Count := Readlinkat (Dir, To_C (File_Name), Link'Address, Link'Length);
      if Count >= 0 then
         Check (Item in System_Auth | Password_Auth
                and then (Link (1 .. Natural (Count)) = "../authselect/" & File_Name
                          or Link (1 .. Natural (Count)) = "/etc/authselect/" & File_Name),
                "PAM symlink target refused");
         Dispose (Dir);
         Dir := Walk (C, "etc/authselect");
      else
         Check (Errno.all = 22 or Errno.all = 2, "PAM readlink failed");
      end if;
      Result := Load (C, Dir, File_Name);
      Dispose (Dir);
      if not Result.Present and Item /= Vendor_Sudo then
         Dir := Walk (C, "usr/lib/pam.d", Missing_Allowed => True);
         if Dir < 0 then return Result; end if;
         Result := Load (C, Dir, File_Name);
         Dispose (Dir);
      end if;
      return Result;
   exception
      when others => Dispose (Dir); raise;
   end Read_Inclusion;
   function Journal (C : Context; T : Target; Previous : Transaction_Id;
                     Before, After : Snapshot; Applied : Boolean;
                     Id : Transaction_Id) return Snapshot is
      Buffer : Unbounded_String;
   begin
      Field (Buffer, "SDE1");
      Field (Buffer, T'Image);
      Field (Buffer, Previous);
      Field (Buffer, (if Applied then "applied" else "pending"));
      Encode (Buffer, Before);
      Encode (Buffer, After);
      return System_File (C, To_String (Buffer),
                          "/var/lib/sorry-dave-esc/transactions/" & Id);
   end Journal;
   procedure Parse (C : Context; S : Snapshot; T : out Target;
                    Previous : out Transaction_Id; Before, After : out Snapshot;
                    Applied : out Boolean) is
      Buffer : constant String := Content (S);
      Offset : Positive := 1;
   begin
      Check (S.Present and then Take (Buffer, Offset) = "SDE1", "journal absent/version");
      T := Target'Value (Take (Buffer, Offset));
      declare
         P : constant String := Take (Buffer, Offset);
         Status : constant String := Take (Buffer, Offset);
      begin
         Valid_Id (P);
         Previous := P;
         Check (Status = "applied" or Status = "pending", "journal status");
         Applied := Status = "applied";
      end;
      Before := Decode (C, Buffer, Offset);
      After := Decode (C, Buffer, Offset);
      Check (Offset = Buffer'Last + 1, "journal trailing data");
   exception
      when Constraint_Error => raise Refus with "invalid journal fields";
   end Parse;
   procedure Lock (C : Context; Dir, Fd : out int) is
      S : Stat_Data;
   begin
      Dir := Walk (C, "var/lib/sorry-dave-esc/transactions", True);
      Fd := Openat (Dir, To_C ("lock"), 2 + 8#100# + No_Follow + Cloexec + Nonblock,
                    8#600#);
      Check (Fd >= 0, "lock open failed");
      S := Info (Fd, C.Owner);
      Check (S.Size = 0, "lock not empty");
      Check (Flock (Fd, 2 + 4) = 0, "another transaction is active");
   end Lock;
   function Apply (C : in out Context; T : Target; Expected : Snapshot;
                   Data : String) return Transaction_Id is
      Dir, Lfd, Dest : int := -1;
      Id : constant Transaction_Id := New_Id;
      Previous, Ignored_Previous : Transaction_Id;
      Ignored_Target : Target;
      Before, After, Old_Before, Old_After : Snapshot;
      Applied : Boolean;
   begin
      Check (Data'Length <= Max_Content, "content too large");
      Lock (C, Dir, Lfd);
      --  Recheck under the write lock: another session may have created its
      --  temporary PAM service after the caller's preliminary recovery check.
      if T /= Pam_Test then
         Check (not Exists (Read (C, Pam_Test)),
                "PAM test must finish or be recovered before another write");
      end if;
      Previous := Head (C, Dir);
      if Previous /= No_Id then
         Parse (C, Load (C, Dir, Previous, Journal_Limit), Ignored_Target,
                Ignored_Previous, Old_Before, Old_After, Applied);
         Check (Applied, "pending transaction must be recovered");
      end if;
      Dest := Parent (C, T, True);
      Before := Load (C, Dest, Name (T));
      Check (Equal (Before, Expected), "target changed since preview");
      After := Before;
      if not After.Present then
         After := System_File (C, Data,
            (if T in Touch_Keys | Pin_Keys then "/etc/security/sorry-dave-esc/"
             else "/etc/pam.d/") & Name (T));
         After.Mode := 8#644#;
      else After.Data := To_Unbounded_String (Data);
      end if;
      Put (C, Dir, Id, Journal (C, T, Previous, Before, After, False, Id));
      Put (C, Dir, "HEAD", System_File (C, Id, "/var/lib/sorry-dave-esc/transactions/HEAD"));
      --  Crash after HEAD becomes durable leaves a pending transaction. Caller
      --  must recover; no new transaction can pass the pending guard.
      Check (Equal (Load (C, Dest, Name (T)), Before), "target changed before write");
      Put (C, Dest, Name (T), After);
      Check (Equal (Load (C, Dest, Name (T)), After), "post-write mismatch");
      Put (C, Dir, Id, Journal (C, T, Previous, Before, After, True, Id));
      Dispose (Dest); Dispose (Lfd); Dispose (Dir);
      return Id;
   exception
      when others => Dispose (Dest); Dispose (Lfd); Dispose (Dir); raise;
   end Apply;
   procedure Rollback (C : in out Context; Id : Transaction_Id) is
      Dir, Lfd, Dest : int := -1;
      Previous : Transaction_Id;
      T : Target;
      Before, After, Current : Snapshot;
      Applied : Boolean;
   begin
      Valid_Id (Id);
      Lock (C, Dir, Lfd);
      Check (Head (C, Dir) = Id, "only latest active transaction may roll back");
      Parse (C, Load (C, Dir, Id, Journal_Limit), T, Previous, Before, After, Applied);
      Dest := Parent (C, T);
      Current := Load (C, Dest, Name (T));
      Check (Equal (Current, Before) or Equal (Current, After), "rollback external change");
      if not Equal (Current, Before) then Put (C, Dest, Name (T), Before); end if;
      Check (Equal (Load (C, Dest, Name (T)), Before), "rollback verification failed");
      Put (C, Dir, "HEAD", System_File (C, Previous,
           "/var/lib/sorry-dave-esc/transactions/HEAD"));
      Dispose (Dest); Dispose (Lfd); Dispose (Dir);
   exception
      when others => Dispose (Dest); Dispose (Lfd); Dispose (Dir); raise;
   end Rollback;
end Stockage_Protege;
