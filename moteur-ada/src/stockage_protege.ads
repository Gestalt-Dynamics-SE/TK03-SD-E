with Ada.Strings.Unbounded;
with Ada.Containers.Indefinite_Ordered_Maps;
with Interfaces.C;

--  Linux only. No caller-controlled system paths. Each mutation is one file;
--  journal + target are recoverable, not an atomic multi-file transaction.
package Stockage_Protege is
   Refus : exception;
   Max_Content : constant := 2 * 1_024 * 1_024;
   type Target is (Touch_Keys, Pin_Keys, Pam_Sudo, Pam_Test);
   type Context is limited private;
   type Snapshot is private;
   subtype Transaction_Id is String (1 .. 32);
   procedure Open_Production (C : in out Context);
   procedure Close (C : in out Context);
   function Read (C : Context; T : Target) return Snapshot;
   function Exists (S : Snapshot) return Boolean;
   function Content (S : Snapshot) return String;
   function Hash (S : Snapshot) return String;
   --  Includes existence, content, mode, owner, group and ordered xattrs.
   function Fingerprint (S : Snapshot) return String;
   function Latest (C : Context) return String;
   type Inclusion is
     (System_Auth, Password_Auth, Common_Auth, Common_Account, Common_Session,
      Common_Session_Noninteractive, Common_Password, Vendor_Sudo);
   function Read_Inclusion (C : Context; Item : Inclusion) return Snapshot;
   function Apply (C : in out Context; T : Target; Expected : Snapshot;
                   Data : String) return Transaction_Id;
   procedure Rollback (C : in out Context; Id : Transaction_Id);
private
   use Ada.Strings.Unbounded;
   use type Interfaces.C.int;
   package Attributes is new Ada.Containers.Indefinite_Ordered_Maps
     (String, String);
   type Snapshot is record
      Present : Boolean := False;
      Data : Unbounded_String;
      Mode : Interfaces.C.unsigned := 8#600#;
      Uid, Gid : Interfaces.C.unsigned := 0;
      Attrs : Attributes.Map;
   end record;
   type Context is limited record
      Root : Interfaces.C.int := -1;
      Owner : Interfaces.C.unsigned := 0;
      Test_Mode : Boolean := False;
      Root_Path : Unbounded_String;
   end record;
   procedure Open_Root (C : in out Context; Path : String;
                        Owner : Interfaces.C.unsigned; Test_Mode : Boolean);
end Stockage_Protege;
