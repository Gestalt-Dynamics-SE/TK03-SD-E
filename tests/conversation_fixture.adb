with Ada.Unchecked_Conversion;
with Interfaces.C.Strings;

package body Conversation_Fixture is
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
   function Vers_Dialogue is new Ada.Unchecked_Conversion
     (System.Address, Dialogue_Access);
   type Message_Pam is record
      Style : C.int;
      Texte : CS.chars_ptr;
   end record with Convention => C;
   type Reponse_Pam is record
      Texte : CS.chars_ptr;
      Code : C.int;
   end record with Convention => C;
   type Liste_Reponses is array (1 .. 32) of Reponse_Pam;
   type Reponses_Access is access all Liste_Reponses;
   function Vers_Reponses is new Ada.Unchecked_Conversion
     (System.Address, Reponses_Access);
   type Premier_Argument is access all CS.chars_ptr;
   function Vers_Argument is new Ada.Unchecked_Conversion
     (System.Address, Premier_Argument);
   function Vers_Adresse is new Ada.Unchecked_Conversion
     (CS.chars_ptr, System.Address);
   function Item (Handle : System.Address; Type_Item : C.int;
                  Valeur : access System.Address) return C.int
     with Import, Convention => C, External_Name => "pam_get_item";
   procedure Liberer (Adresse : System.Address)
     with Import, Convention => C, External_Name => "free";
   procedure Effacer (Adresse : System.Address; Nombre : C.size_t)
     with Import, Convention => C, External_Name => "explicit_bzero";

   function Scenario (Nombre : C.int; Arguments : System.Address) return String is
   begin
      if Nombre /= 1 or else Arguments = System.Null_Address
        or else Vers_Argument (Arguments).all = CS.Null_Ptr
      then
         return "invalide";
      end if;
      return CS.Value (Vers_Argument (Arguments).all);
   end Scenario;

   function Authentifier
     (Handle : System.Address; Flags, Nombre : C.int;
      Arguments : System.Address) return C.int
   is
      Cas : constant String := Scenario (Nombre, Arguments);
      Adresse_Dialogue : aliased System.Address := System.Null_Address;
      Sorties : aliased System.Address := System.Null_Address;
      Messages : array (1 .. 32) of aliased Message_Pam :=
        [others => (4, CS.Null_Ptr)];
      Adresses : array (1 .. 32) of System.Address :=
        [others => System.Null_Address];
      Taille : C.int := 1;
      Code : C.int;
      Entrees_Nulles : Boolean := False;
      Sorties_Nulles : Boolean := False;
      Texte : CS.chars_ptr := CS.New_String ("Information fictive");
      Secret : CS.chars_ptr := CS.New_String ("Secret fictif demande");
      Public : CS.chars_ptr := CS.New_String ("Identifiant fictif demande");
      Long_Texte : CS.chars_ptr := CS.Null_Ptr;

      procedure Nettoyer is
      begin
         if Sorties /= System.Null_Address then
            for I in 1 .. Integer'Min (Integer'Max (Integer (Taille), 0), 32) loop
               declare
                  P : constant CS.chars_ptr := Vers_Reponses (Sorties) (I).Texte;
               begin
                  if P /= CS.Null_Ptr then
                     Effacer (Vers_Adresse (P), CS.Strlen (P));
                     Liberer (Vers_Adresse (P));
                  end if;
               end;
            end loop;
            Liberer (Sorties);
            Sorties := System.Null_Address;
         end if;
         CS.Free (Texte);
         CS.Free (Secret);
         CS.Free (Public);
         CS.Free (Long_Texte);
      end Nettoyer;
   begin
      --  Vérifie également que le moteur demande PAM_DISALLOW_NULL_AUTHTOK.
      if Flags /= 1 then
         Nettoyer;
         return 4;
      elsif Cas = "auth_error" then
         Nettoyer;
         return 7;
      end if;
      Code := Item (Handle, 5, Adresse_Dialogue'Access);
      if Code /= 0 or else Adresse_Dialogue = System.Null_Address
        or else Vers_Dialogue (Adresse_Dialogue).Fonction = null
      then
         Nettoyer;
         return 4;
      end if;
      for I in Messages'Range loop
         Messages (I).Texte := Texte;
         Adresses (I) := Messages (I)'Address;
      end loop;
      if Cas = "success" then
         Taille := 5;
         Messages (2) := (1, Secret);
         Messages (3) := (2, Public);
         Messages (4).Style := 3;
         Messages (5) := (1, Secret);
      elsif Cas = "secret" then
         Messages (1) := (1, Secret);
      elsif Cas = "zero" then
         Taille := 0;
      elsif Cas = "negative" then
         Taille := -1;
      elsif Cas = "too_many" then
         Taille := 33;
      elsif Cas = "max_messages" then
         Taille := 32;
      elsif Cas = "null_entries" then
         Entrees_Nulles := True;
      elsif Cas = "null_response" then
         Sorties_Nulles := True;
      elsif Cas = "null_message" then
         Adresses (1) := System.Null_Address;
      elsif Cas = "null_text" then
         Messages (1).Texte := CS.Null_Ptr;
      elsif Cas = "bad_style" then
         Messages (1).Style := 99;
      elsif Cas = "bad_after_secret" then
         Taille := 2;
         Messages (1) := (1, Secret);
         Messages (2).Style := 99;
      elsif Cas in "long_text" | "max_text" then
         declare
            Long : constant String (1 .. (if Cas = "max_text" then 4_096 else 4_097)) :=
              [others => 'x'];
         begin
            Long_Texte := CS.New_String (Long);
            Messages (1).Texte := Long_Texte;
         end;
      elsif Cas /= "info" then
         Nettoyer;
         return 4;
      end if;
      Code := Vers_Dialogue (Adresse_Dialogue).Fonction
        (Taille, (if Entrees_Nulles then System.Null_Address else Adresses'Address),
         (if Sorties_Nulles then null else Sorties'Access),
         Vers_Dialogue (Adresse_Dialogue).Contexte);
      if Code = 0 then
         if Sorties = System.Null_Address then
            Nettoyer;
            return 4;
         end if;
         for I in 1 .. Integer (Taille) loop
            declare
               R : constant Reponse_Pam := Vers_Reponses (Sorties) (I);
            begin
               if R.Code /= 0 then
                  Nettoyer;
                  return 4;
               end if;
               if Messages (I).Style = 1 then
                  if R.Texte = CS.Null_Ptr or else CS.Value (R.Texte) /= "FICTIF-PIN-89731" then
                     Nettoyer;
                     return 7;
                  end if;
               elsif Messages (I).Style = 2 then
                  if R.Texte = CS.Null_Ptr or else CS.Value (R.Texte) /= "fictif-identifiant" then
                     Nettoyer;
                     return 7;
                  end if;
               elsif R.Texte /= CS.Null_Ptr then
                  Nettoyer;
                  return 4;
               end if;
            end;
         end loop;
      elsif Sorties /= System.Null_Address then
         --  Une conversation refusée ne doit jamais publier de réponses partielles.
         Nettoyer;
         return 4;
      end if;
      Nettoyer;
      return Code;
   exception
      when others =>
         Nettoyer;
         return 4;
   end Authentifier;

   function Compte
     (Handle : System.Address; Flags, Nombre : C.int;
      Arguments : System.Address) return C.int
   is
      pragma Unreferenced (Handle);
      Cas : constant String := Scenario (Nombre, Arguments);
   begin
      if Flags /= 0 then
         return 4;
      elsif Cas = "account_ok" then
         return 0;
      elsif Cas = "account_deny" then
         return 6;
      else
         return 4;
      end if;
   end Compte;
end Conversation_Fixture;
