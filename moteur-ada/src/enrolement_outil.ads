with Enregistrements_Cles;
with Ada.Strings.Unbounded;
package Enrolement_Outil is
   type Resultat is record
      Reussi : Boolean := False;
      Enregistrement : Ada.Strings.Unbounded.Unbounded_String;
   end record;
   function Executer (Utilisateur : String; Profil : Enregistrements_Cles.Profil)
     return Resultat;
private
   --  Test seam reachable only from a separately compiled child package.
   function Executer_Programme
     (Utilisateur : String; Profil : Enregistrements_Cles.Profil;
      Programme : String; Delai_MS : Positive := 180_000) return Resultat;
end Enrolement_Outil;
