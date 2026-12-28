pragma SPARK_Mode (Off);

with Lunar_Config; use Lunar_Config;

package Lunar_Extras_Hook is

   --  Verifies binary fingerprints and installs memory-only in-game progression
   --  Costume/Accessory/Bonus unlocks (#11), Nightmare Mode unlock (#18),
   --  and high-FPS cloth/physics timestep stabilization (#14).
   --  Never touches SAVEDATA and never touches paid DLC entitlement checks.
   procedure Install_Extras_Hooks;

   --  Live-syncs #11/#14/#18 memory-only state whenever configuration reloads.
   procedure Sync_Extras_Hot_Config (Cfg : Mod_Config);

end Lunar_Extras_Hook;
