with Ada.Real_Time;
package Pam_Supervise is
   Recolte_Impossible : exception;
   type Fin_Appel is (Rapport_Natif, Annulation, Delai_Ecoule, Protocole_Refuse);
   type Rapport is record
      Fin : Fin_Appel := Protocole_Refuse;
      Authentifie : Boolean := False;
      Compte_Autorise : Boolean := False;
      Questions_Secretes : Natural := 0;
      Code : Integer := 4;
   end record;
   function Authentifier (Limite : Ada.Real_Time.Time) return Rapport;
   procedure Executer_Worker (Utilisateur : String);
end Pam_Supervise;
