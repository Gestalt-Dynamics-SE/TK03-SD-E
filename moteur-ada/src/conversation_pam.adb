with Ada.Unchecked_Conversion;
with Interfaces.C;
with Interfaces.C.Strings;
with System;

package body Conversation_Pam is
   package C renames Interfaces.C;
   package CS renames Interfaces.C.Strings;
   use type C.int;
   use type C.size_t;
   use type CS.chars_ptr;
   use type System.Address;
   pragma Linker_Options ("-lpam");

   -- Linux-PAM owns successful responses and releases them with libc free.
   -- All casts are confined here; counts and strings are checked before access.
   type Message_Pam is record
      Style : C.int;
      Texte : CS.chars_ptr;
   end record with Convention => C;
   type Message_Access is access all Message_Pam;
   type Reponse_Pam is record
      Texte : CS.chars_ptr;
      Code : C.int;
   end record with Convention => C;
   type Messages is array (1 .. 32) of System.Address;
   type Messages_Access is access all Messages;
   type Reponses is array (1 .. 32) of Reponse_Pam;
   type Reponses_Access is access all Reponses;
   function Vers_Messages is new Ada.Unchecked_Conversion
     (System.Address, Messages_Access);
   function Vers_Message is new Ada.Unchecked_Conversion
     (System.Address, Message_Access);
   function Vers_Reponses is new Ada.Unchecked_Conversion
     (System.Address, Reponses_Access);
   function Vers_Adresse is new Ada.Unchecked_Conversion
     (CS.chars_ptr, System.Address);
   function Allouer (N, Taille : C.size_t) return System.Address
     with Import, Convention => C, External_Name => "calloc";
   procedure Liberer (P : System.Address)
     with Import, Convention => C, External_Name => "free";
   function Copier (S : C.char_array) return CS.chars_ptr
     with Import, Convention => C, External_Name => "strdup";
   function Longueur (S : CS.chars_ptr; Maximum : C.size_t) return C.size_t
     with Import, Convention => C, External_Name => "strnlen";
   procedure Effacer (P : System.Address; N : C.size_t)
     with Import, Convention => C, External_Name => "explicit_bzero";
   type Dialogue is record
      Fonction : System.Address;
      Contexte : System.Address;
   end record with Convention => C;
   function Demarrer
     (Service, Utilisateur : C.char_array; Conv : access Dialogue;
      Handle : access System.Address) return C.int
     with Import, Convention => C, External_Name => "pam_start";
   function Tester (Handle : System.Address; Flags : C.int) return C.int
     with Import, Convention => C, External_Name => "pam_authenticate";
   function Demarrer_Dans_Dossier
     (Service, Utilisateur : C.char_array; Conv : access Dialogue;
      Dossier : C.char_array; Handle : access System.Address) return C.int
     with Import, Convention => C, External_Name => "pam_start_confdir";
   function Tester_Compte (Handle : System.Address; Flags : C.int) return C.int
     with Import, Convention => C, External_Name => "pam_acct_mgmt";
   function Finir (Handle : System.Address; Statut : C.int) return C.int
     with Import, Convention => C, External_Name => "pam_end";
   Questions : Natural := 0;

   function Conversation
     (Nombre : C.int; Entrees : System.Address;
      Sorties : access System.Address; Contexte : System.Address) return C.int
     with Convention => C;

   function Conversation
     (Nombre : C.int; Entrees : System.Address;
      Sorties : access System.Address; Contexte : System.Address) return C.int
   is
      pragma Unreferenced (Contexte);
      Memoire : System.Address := System.Null_Address;
      Buffer : String (1 .. 1_024) := [others => Character'Val (0)];
      Dernier : Natural := 0;
      Annule : Boolean;
      procedure Nettoyer is
      begin
         Effacer (Buffer'Address, C.size_t (Buffer'Length));
         if Memoire /= System.Null_Address then
            for I in 1 .. Integer (Nombre) loop
               declare
                  P : constant CS.chars_ptr := Vers_Reponses (Memoire) (I).Texte;
               begin
                  if P /= CS.Null_Ptr then
                     Effacer (Vers_Adresse (P), Longueur (P, 1_025));
                     Liberer (Vers_Adresse (P));
                  end if;
               end;
            end loop;
            Liberer (Memoire);
            Memoire := System.Null_Address;
         end if;
      end Nettoyer;
   begin
      if Sorties = null then
         return 19;
      end if;
      Sorties.all := System.Null_Address;
      if Nombre < 1 or Nombre > 32 or Entrees = System.Null_Address then
         return 19;
      end if;
      Memoire := Allouer
        (C.size_t (Nombre), Reponses'Component_Size / System.Storage_Unit);
      if Memoire = System.Null_Address then
         return 5;
      end if;
      for I in 1 .. Integer (Nombre) loop
         declare
            Adresse : constant System.Address := Vers_Messages (Entrees) (I);
         begin
            if Adresse = System.Null_Address then
               Nettoyer;
               return 19;
            end if;
            declare
               M : constant Message_Pam := Vers_Message (Adresse).all;
            begin
               if M.Texte = CS.Null_Ptr or else Longueur (M.Texte, 4_097) > 4_096 then
                  Nettoyer;
                  return 19;
               end if;
               case M.Style is
                  when 1 | 2 =>
                     Question (CS.Value (M.Texte), M.Style = 1,
                               Buffer, Dernier, Annule);
                     if Annule or Dernier > Buffer'Length then
                        Nettoyer;
                        return 19;
                     end if;
                     for K in 1 .. Dernier loop
                        if Buffer (K) = Character'Val (0) then
                           Nettoyer;
                           return 19;
                        end if;
                     end loop;
                     Vers_Reponses (Memoire) (I).Texte :=
                       Copier (C.To_C (Buffer (1 .. Dernier)));
                     Effacer (Buffer'Address, C.size_t (Buffer'Length));
                     if Vers_Reponses (Memoire) (I).Texte = CS.Null_Ptr then
                        Nettoyer;
                        return 5;
                     end if;
                     if M.Style = 1 then
                        Questions := Questions + 1;
                     end if;
                  when 3 | 4 => Information (CS.Value (M.Texte));
                  when others =>
                     Nettoyer;
                     return 19;
               end case;
            end;
         end;
      end loop;
      Sorties.all := Memoire;
      return 0;
   exception
      when others =>
         Nettoyer;
         return 19;
   end Conversation;

   function Authentifier (Service, Utilisateur : String) return Rapport is
      Conv : aliased Dialogue := (Conversation'Address, System.Null_Address);
      Handle : aliased System.Address := System.Null_Address;
      Code : C.int;
      Fin : C.int;
      Resultat : Rapport;
   begin
      if Service /= "sorry-dave-esc-test" and Service /= "sudo" then
         return Resultat;
      end if;
      if Utilisateur'Length not in 1 .. 64 then
         return Resultat;
      end if;
      for Lettre of Utilisateur loop
         if Lettre not in 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '_' | '-' | '.' then
            return Resultat;
         end if;
      end loop;
      Questions := 0;
      if Repertoire_Configuration = "" then
         Code := Demarrer (C.To_C (Service), C.To_C (Utilisateur), Conv'Access, Handle'Access);
      else
         -- Compile-time test/configuration binding, never a GUI or CLI path.
         Code := Demarrer_Dans_Dossier
           (C.To_C (Service), C.To_C (Utilisateur), Conv'Access,
            C.To_C (Repertoire_Configuration), Handle'Access);
      end if;
      if Code = 0 then
         Code := Tester (Handle, 1); -- PAM_DISALLOW_NULL_AUTHTOK
         Resultat.Authentifie := Code = 0;
         if Code = 0 then
            Code := Tester_Compte (Handle, 0);
            Resultat.Compte_Autorise := Code = 0;
         end if;
      end if;
      Resultat.Questions_Secretes := Questions;
      if Handle /= System.Null_Address then
         Fin := Finir (Handle, Code);
         Handle := System.Null_Address;
         if Fin /= 0 then
            Code := Fin;
            Resultat.Authentifie := False;
            Resultat.Compte_Autorise := False;
         end if;
      end if;
      Resultat.Code := Integer (Code);
      return Resultat;
   exception
      when others =>
         if Handle /= System.Null_Address then
            Fin := Finir (Handle, 4);
         end if;
         return (False, False, Questions, 4);
   end Authentifier;
end Conversation_Pam;
