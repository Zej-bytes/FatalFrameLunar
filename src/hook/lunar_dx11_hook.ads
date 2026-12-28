pragma SPARK_Mode (Off);

package Lunar_DX11_Hook is

   --  Installs IAT hooks on dxgi.dll!CreateDXGIFactory and d3d11.dll!D3D11CreateDevice.
   --  Provides:
   --    #5 Native 16-bit scRGB HDR Remastering (respecting Hybrid Yield toggle)
   --    #6 Forced 16x Anisotropic Filtering + FXAA -> SMAA/CAS pixel shader swap
   --    #7 Reversed-Depth GTAO + Black-Floor Calibration (respecting Hybrid Yield toggle)
   procedure Install_DX11_Hooks;

end Lunar_DX11_Hook;
