with Interfaces.C;
with System;

package Conversation_Fixture is
   --  Module PAM exclusivement fictif. Ne jamais installer ni distribuer.
   function Authentifier
     (Handle : System.Address; Flags, Nombre : Interfaces.C.int;
      Arguments : System.Address) return Interfaces.C.int
     with Export, Convention => C, External_Name => "pam_sm_authenticate";
   function Compte
     (Handle : System.Address; Flags, Nombre : Interfaces.C.int;
      Arguments : System.Address) return Interfaces.C.int
     with Export, Convention => C, External_Name => "pam_sm_acct_mgmt";
end Conversation_Fixture;
