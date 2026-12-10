with Ada.Text_IO;
with Dialogue_Moteur;
procedure Dialogue_Scenarios is
   Reponse : String (1 .. 1_024);
   Dernier : Natural;
   Annule : Boolean;
begin
   Dialogue_Moteur.Question ("Secret fictif", True, Reponse, Dernier, Annule);
   Ada.Text_IO.Put_Line
     ((if Annule then "cancelled" else "accepted") & Natural'Image (Dernier));
   declare
      Suite : constant String := Dialogue_Moteur.Lire_Commande;
   begin
      Ada.Text_IO.Put_Line (if Suite = "status" then "next-status" else "unexpected");
   end;
exception
   when Dialogue_Moteur.Interrompu => Ada.Text_IO.Put_Line ("closed");
end Dialogue_Scenarios;
