pragma SPARK_Mode (Off);

package Lunar_AI_Hook is

   --  Verifies binary vtable and parameter table fingerprints at runtime,
   --  snapshots vanilla values, and installs combat ghost AI hooks.
   --  Aborts safely with zero memory writes if the executable version differs.
   procedure Install_AI_Hooks;

end Lunar_AI_Hook;
