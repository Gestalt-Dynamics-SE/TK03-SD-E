package Diagnostics is
   --  Discovery only: presence never implies operational compatibility.
   type Observation is (Present, Absent, Unknown);
   type Report is record
      OS_Release : Observation;
      PAM_Directory : Observation;
      Fido_Tool : Observation;
      Enrolment_Tool : Observation;
      PAM_Tester : Observation;
   end record;
   function Inspect return Report;
   procedure Display (Result : Report; JSON : Boolean; Explain : Boolean);
end Diagnostics;
