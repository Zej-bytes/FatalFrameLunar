pragma SPARK_Mode (Off);

package Lunar_Warp_Hook is

   --  Install fingerprinted RoomManager::Update vtable hook and create the
   --  Local\LunarWarpBridge_v1 shared-memory IPC channel for live warping.
   procedure Install_Warp_Hook;

   --  Unmap shared memory and release handles on DLL_PROCESS_DETACH.
   procedure Shutdown_Warp_Hook;

end Lunar_Warp_Hook;
