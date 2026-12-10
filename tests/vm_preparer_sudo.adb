with Ada.Command_Line;
with Ada.Text_IO;
with Ada.Strings.Unbounded;
with Politique_Pam;
with Stockage_Protege;

-- Test setup only: deliberately no FIDO authentication assertion. Never ship.
procedure VM_Preparer_Sudo is
   use Ada.Strings.Unbounded;
   use type Politique_Pam.Code_Resultat;
   package Stock renames Stockage_Protege;
   C : Stock.Context;
   Ouvert : Boolean := False;
   function Ligne (Chemin : String) return String is
      F : Ada.Text_IO.File_Type;
      Buffer : String (1 .. 128);
      Dernier : Natural;
   begin
      Ada.Text_IO.Open (F, Ada.Text_IO.In_File, Chemin);
      Ada.Text_IO.Get_Line (F, Buffer, Dernier);
      Ada.Text_IO.Close (F);
      return Buffer (1 .. Dernier);
   end Ligne;
   function Inclusion (Nom : String) return Politique_Pam.Lecture_Pam is
      Item : Stock.Inclusion;
   begin
      if Nom = "common-auth" then Item := Stock.Common_Auth;
      elsif Nom = "common-account" then Item := Stock.Common_Account;
      elsif Nom = "common-session" then Item := Stock.Common_Session;
      elsif Nom = "common-session-noninteractive" then Item := Stock.Common_Session_Noninteractive;
      elsif Nom = "common-password" then Item := Stock.Common_Password;
      else return (False, Null_Unbounded_String);
      end if;
      declare
         S : constant Stock.Snapshot := Stock.Read_Inclusion (C, Item);
      begin
         return (Stock.Exists (S), To_Unbounded_String (Stock.Content (S)));
      end;
   end Inclusion;
begin
   if Ada.Command_Line.Command_Name /= "/root/sorry-dave-tests/vm_preparer_sudo"
     or else Ligne ("/etc/SORRY-DAVE-VM-QUALIFICATION") /=
       "sorry-dave-debian12-qemu-qualification-2026-12-10"
     or else Ligne ("/sys/class/dmi/id/sys_vendor") /= "QEMU"
   then
      raise Program_Error with "Fixture exclusivement pour la VM QEMU de qualification.";
   end if;
   Stock.Open_Production (C);
   Ouvert := True;
   declare
      Avant : constant Stock.Snapshot := Stock.Read (C, Stock.Pam_Sudo);
      R : constant Politique_Pam.Resultat := Politique_Pam.Preparer
        ("sudo", Stock.Content (Avant), Politique_Pam.Touch, Inclusion'Access);
   begin
      if not Stock.Exists (Avant) or else R.Code /= Politique_Pam.Plan_Prepare
        or else Stock.Content (Avant) = To_String (R.Texte)
      then
         raise Program_Error with "Pile sudo initiale refusee ou deja configuree.";
      end if;
      declare
         Id : constant Stock.Transaction_Id := Stock.Apply
           (C, Stock.Pam_Sudo, Avant, To_String (R.Texte));
      begin
         Ada.Text_IO.Put_Line ("FIXTURE: configuration de test appliquee, aucune preuve cle. Transaction " & Id);
      end;
   end;
   Stock.Close (C);
exception
   when others =>
      if Ouvert then Stock.Close (C); end if;
      raise;
end VM_Preparer_Sudo;
