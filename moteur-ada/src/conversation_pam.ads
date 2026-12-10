--  Frontière Linux-PAM synchrone. Aucun secret dans les arguments ou journaux.
generic
   Repertoire_Configuration : String := "";
   with procedure Question
     (Message : String; Secret : Boolean; Reponse : out String;
      Dernier : out Natural; Annule : out Boolean);
   with procedure Information (Message : String);
package Conversation_Pam is
   type Rapport is record
      Authentifie : Boolean := False;
      Compte_Autorise : Boolean := False;
      Questions_Secretes : Natural := 0;
      Code : Integer := 4;
   end record;
   function Authentifier (Service, Utilisateur : String) return Rapport;
end Conversation_Pam;
