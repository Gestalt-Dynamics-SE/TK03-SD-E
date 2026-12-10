package body Enrolement_Outil.Tests is
   function Lancer (Programme : String; PIN : Boolean; Delai_MS : Positive := 2_000)
     return Resultat is
   begin
      return Executer_Programme ("testuser",
         (if PIN then Enregistrements_Cles.Appui_PIN else Enregistrements_Cles.Appui),
         Programme, Delai_MS);
   end Lancer;
end Enrolement_Outil.Tests;
