with Ada.Unchecked_Conversion;
with Interfaces.C.Strings;
with Ada.Directories;
with Ada.Text_IO;
package body Session_Fixture_Pam is
   package C renames Interfaces.C;
   package CS renames Interfaces.C.Strings;
   use type C.int;
   use type CS.chars_ptr;
   use type System.Address;
   type Fonction_Conversation is access function
     (Nombre : C.int; Entrees : System.Address;
      Sorties : access System.Address; Contexte : System.Address) return C.int
     with Convention => C;
   type Dialogue is record
      Fonction : Fonction_Conversation;
      Contexte : System.Address;
   end record with Convention => C;
   type Dialogue_Access is access all Dialogue;
   function Vers_Dialogue is new Ada.Unchecked_Conversion (System.Address, Dialogue_Access);
   type Message_Pam is record
      Style : C.int;
      Texte : CS.chars_ptr;
   end record with Convention => C;
   type Reponse_Pam is record
      Texte : CS.chars_ptr;
      Code : C.int;
   end record with Convention => C;
   type Reponse_Access is access all Reponse_Pam;
   function Vers_Reponse is new Ada.Unchecked_Conversion (System.Address, Reponse_Access);
   function Vers_Adresse is new Ada.Unchecked_Conversion (CS.chars_ptr, System.Address);
   function Item (Handle : System.Address; Type_Item : C.int;
                  Valeur : access System.Address) return C.int
     with Import, Convention => C, External_Name => "pam_get_item";
   procedure Liberer (Adresse : System.Address)
     with Import, Convention => C, External_Name => "free";
   procedure Effacer (Adresse : System.Address; Nombre : C.size_t)
     with Import, Convention => C, External_Name => "explicit_bzero";
   function Authentifier
     (Handle : System.Address; Flags, Nombre : C.int;
      Arguments : System.Address) return C.int
   is
      pragma Unreferenced (Arguments);
      D : aliased System.Address := System.Null_Address;
      Sortie : aliased System.Address := System.Null_Address;
      Texte : CS.chars_ptr := CS.New_String
        ((if Nombre = 0 then "Mot de passe FICTIF" else "Cle FICTIVE acceptee"));
      Message : aliased Message_Pam := ((if Nombre = 0 then 1 else 4), Texte);
      Adresse : aliased System.Address := Message'Address;
      Code : C.int;
      procedure Nettoyer is
      begin
         if Sortie /= System.Null_Address then
            declare
               R : constant Reponse_Pam := Vers_Reponse (Sortie).all;
            begin
               if R.Texte /= CS.Null_Ptr then
                  Effacer (Vers_Adresse (R.Texte), CS.Strlen (R.Texte));
                  Liberer (Vers_Adresse (R.Texte));
               end if;
            end;
            Liberer (Sortie);
            Sortie := System.Null_Address;
         end if;
         CS.Free (Texte);
      end Nettoyer;
   begin
      if Ada.Directories.Exists ("/run/pam-silencieux") then
         declare
            Marque : Ada.Text_IO.File_Type;
         begin
            Ada.Text_IO.Create (Marque, Ada.Text_IO.Out_File, "/run/pam-demarre");
            Ada.Text_IO.Put_Line (Marque, "Module PAM fictif en attente native silencieuse");
            Ada.Text_IO.Close (Marque);
            delay 300.0;
         end;
      end if;
      if Flags /= 1 then
         Nettoyer;
         return 4;
      end if;
      Code := Item (Handle, 5, D'Access);
      if Code /= 0 or else D = System.Null_Address or else Vers_Dialogue (D).Fonction = null then
         Nettoyer;
         return 4;
      end if;
      Code := Vers_Dialogue (D).Fonction (1, Adresse'Address, Sortie'Access, Vers_Dialogue (D).Contexte);
      if Code = 0 then
         if Sortie = System.Null_Address then
            Code := 4;
         elsif Nombre = 0 then
            if Vers_Reponse (Sortie).Texte = CS.Null_Ptr or else
              CS.Value (Vers_Reponse (Sortie).Texte) /= "MOT-DE-PASSE-FICTIF-9347"
            then
               Code := 7;
            end if;
         end if;
      end if;
      Nettoyer;
      return Code;
   exception
      when others => Nettoyer; return 4;
   end Authentifier;
   function Compte
     (Handle : System.Address; Flags, Nombre : C.int;
      Arguments : System.Address) return C.int
   is
      pragma Unreferenced (Handle, Nombre, Arguments);
   begin
      return (if Flags = 0 then 0 else 4);
   end Compte;
end Session_Fixture_Pam;
