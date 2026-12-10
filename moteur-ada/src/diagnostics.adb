with Ada.Directories;
with Ada.Text_IO;
with GNAT.OS_Lib;

package body Diagnostics is
   function Path_State
     (Name : String; Expected : Ada.Directories.File_Kind) return Observation
   is
      use type Ada.Directories.File_Kind;
   begin
      if not Ada.Directories.Exists (Name) then
         return Absent;
      elsif Ada.Directories.Kind (Name) = Expected then
         return Present;
      else
         return Unknown;
      end if;
   exception
      when Ada.Directories.Name_Error | Ada.Directories.Use_Error =>
         return Unknown;
   end Path_State;

   function Tool_State (Name : String) return Observation is
      use type GNAT.OS_Lib.String_Access;
      Location : GNAT.OS_Lib.String_Access :=
        GNAT.OS_Lib.Locate_Exec_On_Path (Name);
   begin
      if Location = null then
         return Absent;
      end if;
      GNAT.OS_Lib.Free (Location);
      return Present;
   end Tool_State;

   function Inspect return Report is
   begin
      return
        (OS_Release => Path_State ("/etc/os-release", Ada.Directories.Ordinary_File),
         PAM_Directory => Path_State ("/etc/pam.d", Ada.Directories.Directory),
         Fido_Tool => Tool_State ("fido2-token"),
         Enrolment_Tool => Tool_State ("pamu2fcfg"),
         PAM_Tester => Tool_State ("pamtester"));
   end Inspect;

   function Label (Value : Observation) return String is
   begin
      case Value is
         when Present => return "present";
         when Absent => return "absent";
         when Unknown => return "unknown";
      end case;
   end Label;

   procedure Display (Result : Report; JSON : Boolean; Explain : Boolean) is
      use Ada.Text_IO;
      procedure Field (Name : String; Value : Observation; Last : Boolean := False) is
      begin
         if JSON then
            Put ("""" & Name & """:""" & Label (Value) & """");
            if not Last then
               Put (",");
            end if;
         else
            Put_Line (Name & " : " & Label (Value));
         end if;
      end Field;
   begin
      if JSON then
         Put ("{""protocol_version"":1,""module"":""fido2"","
              & """command"":""diagnose"",""mode"":""read_only"","
              & """status"":""partial"",""checks"":{");
      else
         Put_Line ("Gestalt Dynamics / FIDO2 - LECTURE SEULE");
         Put_Line ("Diagnostic preliminaire : aucune authentification testee.");
      end if;
      Field ("os_release", Result.OS_Release);
      Field ("pam_directory", Result.PAM_Directory);
      Field ("fido2_token", Result.Fido_Tool);
      Field ("pamu2fcfg", Result.Enrolment_Tool);
      Field ("pamtester", Result.PAM_Tester, Last => True);
      if JSON then
         Put_Line ("},""authentication"":""not_tested"","
                   & """password_fallback"":""not_verified"","
                   & """hardware"":""not_tested"",""changes_applied"":false}");
      else
         Put_Line ("Cle physique et secours par mot de passe : non verifies.");
         if Explain then
            Put_Line ("present : chemin ou outil trouve, fonctionnement non prouve.");
            Put_Line ("absent : prerequis non trouve dans cet environnement.");
            Put_Line ("unknown : verification impossible ou type de fichier inattendu.");
            Put_Line ("Les outils sont recherches dans PATH, sans etre executes.");
            Put_Line ("Un outil absent doit etre verifie dans les paquets de votre distribution.");
            Put_Line ("Aucun paquet installe, aucune configuration PAM modifiee.");
         end if;
      end if;
   end Display;
end Diagnostics;
