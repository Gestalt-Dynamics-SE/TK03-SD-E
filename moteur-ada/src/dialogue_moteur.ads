package Dialogue_Moteur is
   Interrompu : exception;
   function Citer (Texte : String) return String;
   procedure Evenement (Type_Evenement, Texte : String; Champs : String := "");
   function Lire_Commande return String;
   type Lecture_Partielle is record
      Texte : String (1 .. 1_100) := [others => Character'Val (0)];
      Taille : Natural := 0;
   end record;
   procedure Sonder (Lecture : in out Lecture_Partielle; Complete : out Boolean);
   procedure Effacer_Texte (Texte : in out String);
   procedure Interrompre;
   procedure Lire_Reponse
     (Reponse : out String; Dernier : out Natural; Annule : out Boolean;
      Delai_MS : Positive := 180_000);
   procedure Question
     (Message : String; Secret : Boolean; Reponse : out String;
      Dernier : out Natural; Annule : out Boolean);
   procedure Question_Bornee
     (Message : String; Secret : Boolean; Reponse : out String;
      Dernier : out Natural; Annule : out Boolean; Delai_MS : Positive);
   procedure Information (Message : String);
end Dialogue_Moteur;
