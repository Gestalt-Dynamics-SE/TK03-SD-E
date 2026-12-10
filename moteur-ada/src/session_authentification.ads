package Session_Authentification is
   Echec_Rapporte : exception;
   procedure Executer (Restaurer_Seulement : Boolean := False);
   procedure Executer_Worker;
end Session_Authentification;
