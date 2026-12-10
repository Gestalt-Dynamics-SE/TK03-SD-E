with Interfaces.C;
with System;
package Session_Fixture_Pam is
   --  Module dangereux hors du rootfs fictif : jamais distribuer/installer.
   function Authentifier
     (Handle : System.Address; Flags, Nombre : Interfaces.C.int;
      Arguments : System.Address) return Interfaces.C.int
     with Export, Convention => C, External_Name => "pam_sm_authenticate";
   function Compte
     (Handle : System.Address; Flags, Nombre : Interfaces.C.int;
      Arguments : System.Address) return Interfaces.C.int
     with Export, Convention => C, External_Name => "pam_sm_acct_mgmt";
end Session_Fixture_Pam;
