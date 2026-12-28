pragma SPARK_Mode (Off);

with Ada.Unchecked_Conversion;
with Interfaces;              use Interfaces;
with Interfaces.C;            use Interfaces.C;
with System;                  use System;
with System.Storage_Elements; use System.Storage_Elements;
with Lunar_Types;             use Lunar_Types;
with Lunar_Config;            use Lunar_Config;
with Lunar_KSLT_Core;         use Lunar_KSLT_Core;
with Lunar_FPS_Core;          use Lunar_FPS_Core;
with Lunar_HDR_Core;          use Lunar_HDR_Core;
with Lunar_Win32_FFI;         use Lunar_Win32_FFI;
with Lunar_Hook_State;        use Lunar_Hook_State;
with Lunar_Extras_Hook;       use Lunar_Extras_Hook;
with Lunar_Telemetry;         use Lunar_Telemetry;
with Lunar_Render_Hook;       use Lunar_Render_Hook;

package body Lunar_DX11_Hook is

   --  DXGI / D3D11 constants (verified against Windows SDK / MinGW x64 headers)
   DXGI_FORMAT_R16G16B16A16_FLOAT : constant Unsigned_32 := 10;
   DXGI_FORMAT_R32_TYPELESS       : constant Unsigned_32 := 39;
   DXGI_FORMAT_D32_FLOAT          : constant Unsigned_32 := 40;
   DXGI_FORMAT_R32_FLOAT          : constant Unsigned_32 := 41;
   DXGI_FORMAT_R24G8_TYPELESS     : constant Unsigned_32 := 44;
   DXGI_FORMAT_D24_UNORM_S8_UINT  : constant Unsigned_32 := 45;
   DXGI_FORMAT_R24_UNORM_X8_TYPELESS : constant Unsigned_32 := 46;

   DXGI_COLOR_SPACE_RGB_FULL_G10_NONE_P709 : constant Unsigned_32 := 12; --  scRGB HDR

   D3D11_BIND_SHADER_RESOURCE : constant Unsigned_32 := 16#08#;
   D3D11_BIND_DEPTH_STENCIL   : constant Unsigned_32 := 16#40#;
   D3D11_BIND_CONSTANT_BUFFER : constant Unsigned_32 := 16#04#;

   D3D11_FILTER_MIN_MAG_MIP_LINEAR : constant Unsigned_32 := 16#15#;
   D3D11_FILTER_ANISOTROPIC        : constant Unsigned_32 := 16#55#;

   D3D11_PRIMITIVE_TOPOLOGY_TRIANGLELIST : constant Unsigned_32 := 4;

   --  IID_ID3D11Device = {db6f6ddb-ac77-4e88-8253-819df9bbf140}
   IID_ID3D11Device : aliased constant GUID :=
     (Data1 => 16#DB6F_6DDB#,
      Data2 => 16#AC77#,
      Data3 => 16#4E88#,
      Data4 => [char'Val (16#82#), char'Val (16#53#), char'Val (16#81#), char'Val (16#9D#),
                char'Val (16#F9#), char'Val (16#BB#), char'Val (16#F1#), char'Val (16#40#)]);

   --  IID_ID3D11Texture2D = {6f15aaf2-d208-4e89-9ab4-489535d34f9c}
   IID_ID3D11Texture2D : aliased constant GUID :=
     (Data1 => 16#6F15_AAF2#,
      Data2 => 16#D208#,
      Data3 => 16#4E89#,
      Data4 => [char'Val (16#9A#), char'Val (16#B4#), char'Val (16#48#), char'Val (16#95#),
                char'Val (16#35#), char'Val (16#D3#), char'Val (16#4F#), char'Val (16#9C#)]);

   --  IID_IDXGISwapChain3 = {94d99bdb-f1f8-4ab0-b236-7da0170edab1}
   IID_IDXGISwapChain3 : aliased constant GUID :=
     (Data1 => 16#94D9_9BDB#,
      Data2 => 16#F1F8#,
      Data3 => 16#4AB0#,
      Data4 => [char'Val (16#B2#), char'Val (16#36#), char'Val (16#7D#), char'Val (16#A0#),
                char'Val (16#17#), char'Val (16#0E#), char'Val (16#DA#), char'Val (16#B1#)]);

   type Float_4 is array (0 .. 3) of Interfaces.C.C_float with Convention => C;

   type D3D11_SAMPLER_DESC is record
      Filter         : Unsigned_32;
      AddressU       : Unsigned_32;
      AddressV       : Unsigned_32;
      AddressW       : Unsigned_32;
      MipLODBias     : Interfaces.C.C_float;
      MaxAnisotropy  : Unsigned_32;
      ComparisonFunc : Unsigned_32;
      BorderColor    : Float_4;
      MinLOD         : Interfaces.C.C_float;
      MaxLOD         : Interfaces.C.C_float;
   end record with Convention => C;

   type DXGI_SAMPLE_DESC is record
      Count   : Unsigned_32;
      Quality : Unsigned_32;
   end record with Convention => C;

   type D3D11_TEXTURE2D_DESC is record
      Width          : Unsigned_32;
      Height         : Unsigned_32;
      MipLevels      : Unsigned_32;
      ArraySize      : Unsigned_32;
      Format         : Unsigned_32;
      SampleDesc     : DXGI_SAMPLE_DESC;
      Usage          : Unsigned_32;
      BindFlags      : Unsigned_32;
      CPUAccessFlags : Unsigned_32;
      MiscFlags      : Unsigned_32;
   end record with Convention => C;

   type D3D11_BUFFER_DESC is record
      ByteWidth           : Unsigned_32;
      Usage               : Unsigned_32;
      BindFlags           : Unsigned_32;
      CPUAccessFlags      : Unsigned_32;
      MiscFlags           : Unsigned_32;
      StructureByteStride : Unsigned_32;
   end record with Convention => C;

   type D3D11_SHADER_RESOURCE_VIEW_DESC_Tex2D is record
      Format            : Unsigned_32;
      ViewDimension     : Unsigned_32; --  4 = D3D11_SRV_DIMENSION_TEXTURE2D
      MostDetailedMip   : Unsigned_32;
      MipLevels         : Unsigned_32;
      Pad0              : Unsigned_32 := 0;
      Pad1              : Unsigned_32 := 0;
   end record with Convention => C;

   type D3D11_DEPTH_STENCIL_VIEW_DESC_Tex2D is record
      Format        : Unsigned_32;
      ViewDimension : Unsigned_32; --  3 = D3D11_DSV_DIMENSION_TEXTURE2D
      Flags         : Unsigned_32;
      MipSlice      : Unsigned_32;
      Pad0          : Unsigned_32 := 0;
      Pad1          : Unsigned_32 := 0;
   end record with Convention => C;

   type DXGI_RATIONAL is record
      Numerator   : Unsigned_32;
      Denominator : Unsigned_32;
   end record with Convention => C;

   type DXGI_MODE_DESC is record
      Width            : Unsigned_32;
      Height           : Unsigned_32;
      RefreshRate      : DXGI_RATIONAL;
      Format           : Unsigned_32;
      ScanlineOrdering : Unsigned_32;
      Scaling          : Unsigned_32;
   end record with Convention => C;

   type DXGI_SWAP_CHAIN_DESC is record
      BufferDesc   : DXGI_MODE_DESC;
      SampleDesc   : DXGI_SAMPLE_DESC;
      BufferUsage  : Unsigned_32;
      BufferCount  : Unsigned_32;
      OutputWindow : Win_HWND;
      Windowed     : Win_BOOL;
      SwapEffect   : Unsigned_32;
      Flags        : Unsigned_32;
   end record with Convention => C;

   type D3D11_VIEWPORT is record
      TopLeftX : Interfaces.C.C_float;
      TopLeftY : Interfaces.C.C_float;
      Width    : Interfaces.C.C_float;
      Height   : Interfaces.C.C_float;
      MinDepth : Interfaces.C.C_float;
      MaxDepth : Interfaces.C.C_float;
   end record with Convention => C;

   type PostFX_CB_Data is record
      AO_Strength     : Interfaces.C.C_float;
      Black_Lift      : Interfaces.C.C_float;
      Contrast        : Interfaces.C.C_float;
      CAS_Sharp       : Interfaces.C.C_float;
      HDR_Paper_White : Interfaces.C.C_float;
      HDR_Peak_Scale  : Interfaces.C.C_float;
      Enable_HDR      : Interfaces.C.C_float;
      Has_Depth       : Interfaces.C.C_float;
      Inv_Width       : Interfaces.C.C_float;
      Inv_Height      : Interfaces.C.C_float;
      Is_SRGB         : Interfaces.C.C_float;
      Pad1            : Interfaces.C.C_float;
   end record with Convention => C;

   --  Function pointer types for IAT & COM calls
   type CreateDXGIFactory_Fn is access function
     (RIID    : Address;
      Factory : access Address) return Win_HRESULT with Convention => Stdcall;

   type D3D11CreateDevice_Fn is access function
     (Adapter         : Address;
      DriverType      : Unsigned_32;
      Software        : Win_HModule;
      Flags           : Unsigned_32;
      FeatureLevels   : Address;
      NumLevels       : Unsigned_32;
      SDKVersion      : Unsigned_32;
      OutDevice       : access Address;
      OutFeatureLevel : Address;
      OutContext      : access Address) return Win_HRESULT with Convention => Stdcall;

   type D3D11CreateDeviceAndSwapChain_Fn is access function
     (Adapter         : Address;
      DriverType      : Unsigned_32;
      Software        : Win_HModule;
      Flags           : Unsigned_32;
      FeatureLevels   : Address;
      NumLevels       : Unsigned_32;
      SDKVersion      : Unsigned_32;
      SwapChainDesc   : access DXGI_SWAP_CHAIN_DESC;
      OutSwapChain    : access Address;
      OutDevice       : access Address;
      OutFeatureLevel : Address;
      OutContext      : access Address) return Win_HRESULT with Convention => Stdcall;

   type SC_GetDevice_Fn is access function
     (This   : Address;
      RIID   : Address;
      OutDev : access Address) return Win_HRESULT with Convention => Stdcall;

   function CreateWindowExA
     (ExStyle    : Win_DWORD;
      ClassName  : char_array;
      WinName    : char_array;
      Style      : Win_DWORD;
      X, Y, W, H : Integer_32;
      Parent     : Win_HWND;
      Menu       : Win_Handle;
      Inst       : Win_HModule;
      Param      : Address) return Win_HWND
     with Import, Convention => Stdcall, External_Name => "CreateWindowExA";

   function DestroyWindow (W : Win_HWND) return Win_BOOL
     with Import, Convention => Stdcall, External_Name => "DestroyWindow";

   type CreateSwapChain_Fn is access function
     (This         : Address;
      Device       : Address;
      Desc         : access DXGI_SWAP_CHAIN_DESC;
      OutSwapChain : access Address) return Win_HRESULT with Convention => Stdcall;

   type Present_Fn is access function
     (This      : Address;
      SyncInt   : Unsigned_32;
      Flags     : Unsigned_32) return Win_HRESULT with Convention => Stdcall;

   type ResizeBuffers_Fn is access function
     (This        : Address;
      BufferCount : Unsigned_32;
      Width       : Unsigned_32;
      Height      : Unsigned_32;
      NewFormat   : Unsigned_32;
      SwapFlags   : Unsigned_32) return Win_HRESULT with Convention => Stdcall;

   type GetBuffer_Fn is access function
     (This   : Address;
      Index  : Unsigned_32;
      RIID   : Address;
      OutBuf : access Address) return Win_HRESULT with Convention => Stdcall;

   type QueryInterface_Fn is access function
     (This : Address;
      RIID : Address;
      OutP : access Address) return Win_HRESULT with Convention => Stdcall;

   type Release_Fn is access function (This : Address) return Unsigned_32
     with Convention => Stdcall;

   type SetColorSpace1_Fn is access function
     (This       : Address;
      ColorSpace : Unsigned_32) return Win_HRESULT with Convention => Stdcall;

   type CreateBuffer_Fn is access function
     (This   : Address;
      Desc   : access D3D11_BUFFER_DESC;
      Init   : Address;
      OutBuf : access Address) return Win_HRESULT with Convention => Stdcall;

   type CreateTexture2D_Fn is access function
     (This   : Address;
      Desc   : access D3D11_TEXTURE2D_DESC;
      Init   : Address;
      OutTex : access Address) return Win_HRESULT with Convention => Stdcall;

   type CreateSRV_Fn is access function
     (This   : Address;
      Res    : Address;
      Desc   : Address;
      OutSRV : access Address) return Win_HRESULT with Convention => Stdcall;

   type CreateRTV_Fn is access function
     (This   : Address;
      Res    : Address;
      Desc   : Address;
      OutRTV : access Address) return Win_HRESULT with Convention => Stdcall;

   type CreateDSV_Fn is access function
     (This   : Address;
      Res    : Address;
      Desc   : Address;
      OutDSV : access Address) return Win_HRESULT with Convention => Stdcall;

   type CreateVS_Fn is access function
     (This  : Address;
      Code  : Address;
      Len   : size_t;
      Link  : Address;
      OutVS : access Address) return Win_HRESULT with Convention => Stdcall;

   type CreatePS_Fn is access function
     (This  : Address;
      Code  : Address;
      Len   : size_t;
      Link  : Address;
      OutPS : access Address) return Win_HRESULT with Convention => Stdcall;

   type GetImmediateContext_Fn is access procedure
     (This   : Address;
      OutCtx : access Address) with Convention => Stdcall;

   type CreateSampler_Fn is access function
     (This   : Address;
      Desc   : access D3D11_SAMPLER_DESC;
      OutSmp : access Address) return Win_HRESULT with Convention => Stdcall;

   type PSSetShader_Fn is access procedure
     (This     : Address;
      Shader   : Address;
      ClassIns : Address;
      NumClass : Unsigned_32) with Convention => Stdcall;

   type VSSetShader_Fn is access procedure
     (This     : Address;
      Shader   : Address;
      ClassIns : Address;
      NumClass : Unsigned_32) with Convention => Stdcall;

   type PSSetSRVs_Fn is access procedure
     (This      : Address;
      StartSlot : Unsigned_32;
      NumViews  : Unsigned_32;
      SRVs      : Address) with Convention => Stdcall;

   type PSSetSamplers_Fn is access procedure
     (This      : Address;
      StartSlot : Unsigned_32;
      NumSmps   : Unsigned_32;
      Samplers  : Address) with Convention => Stdcall;

   type PSSetCBs_Fn is access procedure
     (This      : Address;
      StartSlot : Unsigned_32;
      NumBufs   : Unsigned_32;
      Bufs      : Address) with Convention => Stdcall;

   type OMSetRTs_Fn is access procedure
     (This   : Address;
      NumRTs : Unsigned_32;
      RTVs   : Address;
      DSV    : Address) with Convention => Stdcall;

   type OMGetRTs_Fn is access procedure
     (This   : Address;
      NumRTs : Unsigned_32;
      RTVs   : Address;
      DSV    : Address) with Convention => Stdcall;

   type IASetTopo_Fn is access procedure
     (This : Address;
      Topo : Unsigned_32) with Convention => Stdcall;

   type IAGetTopo_Fn is access procedure
     (This : Address;
      Topo : access Unsigned_32) with Convention => Stdcall;

   type Draw_Fn is access procedure
     (This        : Address;
      VertexCount : Unsigned_32;
      StartVertex : Unsigned_32) with Convention => Stdcall;

   type RSSetViewports_Fn is access procedure
     (This  : Address;
      NumVP : Unsigned_32;
      VPs   : access D3D11_VIEWPORT) with Convention => Stdcall;

   type RSGetViewports_Fn is access procedure
     (This  : Address;
      NumVP : access Unsigned_32;
      VPs   : access D3D11_VIEWPORT) with Convention => Stdcall;

   type IASetInputLayout_Fn is access procedure
     (This   : Address;
      Layout : Address) with Convention => Stdcall;

   type IAGetInputLayout_Fn is access procedure
     (This   : Address;
      Layout : access Address) with Convention => Stdcall;

   type OMSetBlend_Fn is access procedure
     (This       : Address;
      BlendState : Address;
      Factor     : Address;
      SampleMask : Unsigned_32) with Convention => Stdcall;

   type OMGetBlend_Fn is access procedure
     (This       : Address;
      BlendState : access Address;
      Factor     : Address;
      SampleMask : access Unsigned_32) with Convention => Stdcall;

   type OMSetDS_Fn is access procedure
     (This    : Address;
      DSState : Address;
      Stencil : Unsigned_32) with Convention => Stdcall;

   type OMGetDS_Fn is access procedure
     (This    : Address;
      DSState : access Address;
      Stencil : access Unsigned_32) with Convention => Stdcall;

   type RSSetState_Fn is access procedure
     (This    : Address;
      RSState : Address) with Convention => Stdcall;

   type RSGetState_Fn is access procedure
     (This    : Address;
      RSState : access Address) with Convention => Stdcall;

   type PSGetShader_Fn is access procedure
     (This   : Address;
      Shader : access Address;
      Cls    : Address;
      NumCls : Address) with Convention => Stdcall;

   type VSGetShader_Fn is access procedure
     (This   : Address;
      Shader : access Address;
      Cls    : Address;
      NumCls : Address) with Convention => Stdcall;

   type CopyResource_Fn is access procedure
     (This : Address;
      Dst  : Address;
      Src  : Address) with Convention => Stdcall;

   type UpdateSubresource_Fn is access procedure
     (This     : Address;
      DstRes   : Address;
      SubRes   : Unsigned_32;
      DstBox   : Address;
      SrcData  : Address;
      RowPitch : Unsigned_32;
      DepPitch : Unsigned_32) with Convention => Stdcall;

   type D3DCompile_Fn is access function
     (SrcData     : Address;
      SrcLen      : size_t;
      SrcName     : Address;
      Defines     : Address;
      Include     : Address;
      EntryPoint  : char_array;
      Target      : char_array;
      Flags1      : Unsigned_32;
      Flags2      : Unsigned_32;
      CodeBlob    : access Address;
      ErrBlob     : access Address) return Win_HRESULT with Convention => Stdcall;

   type Blob_GetPtr_Fn is access function (This : Address) return Address
     with Convention => Stdcall;
   type Blob_GetSize_Fn is access function (This : Address) return size_t
     with Convention => Stdcall;

   --  Saved original IAT / COM function pointers
   Orig_CreateDXGIFactory : CreateDXGIFactory_Fn := null;
   Orig_D3D11CreateDevice : D3D11CreateDevice_Fn := null;
   Orig_CreateSwapChain   : CreateSwapChain_Fn   := null;
   Orig_Present           : Present_Fn           := null;
   Orig_ResizeBuffers     : ResizeBuffers_Fn     := null;
   Orig_CreateTexture2D   : CreateTexture2D_Fn   := null;
   Orig_CreateDSV         : CreateDSV_Fn         := null;
   Orig_CreatePixelShader : CreatePS_Fn          := null;
   Orig_CreateSampler     : CreateSampler_Fn     := null;
   Orig_PSSetShader       : PSSetShader_Fn       := null;

   --  Verified FXAA pixel shader hashes extracted from binary\post_effect\*.kps
   FXAA_Hash_InGame : constant Unsigned_64 := 16#376C_DB53_DC69_033B#; --  ingame/photo_mode
   FXAA_Hash_RTM    : constant Unsigned_64 := 16#026F_9B08_0947_BF64#; --  rtm/cctv

   --  #14 High-precision monotonic QPC frame pacer & telemetry timing state
   procedure Win_Sleep (Ms : Win_DWORD)
     with Import, Convention => Stdcall, External_Name => "Sleep";

   G_QPC_Freq           : aliased Integer_64 := 0;
   G_Last_Present_QPC   : aliased Integer_64 := 0;
   G_Last_Telemetry_QPC : aliased Integer_64 := 0;
   G_Logged_FPS_Unlock  : Boolean := False;

   Max_FXAA_Slots : constant := 8;
   type Shader_Addr_Array is array (1 .. Max_FXAA_Slots) of Address;

   --  Live DX11 objects & Post-FX resources
   G_Device          : Address := Null_Address;
   G_Context         : Address := Null_Address;
   G_SwapChain       : Address := Null_Address;
   G_Depth_Tex       : Address := Null_Address;
   G_Depth_Orig_Fmt  : Unsigned_32 := 0;
   G_Depth_SRV       : aliased Address := Null_Address;
   G_Copy_Tex        : aliased Address := Null_Address;
   G_Copy_SRV        : aliased Address := Null_Address;
   G_Back_RTV        : aliased Address := Null_Address;
   G_Post_VS         : aliased Address := Null_Address;
   G_Post_PS         : aliased Address := Null_Address;
   G_Post_CB         : aliased Address := Null_Address;
   G_Post_Sampler    : aliased Address := Null_Address;
   G_FXAA_Passthru   : aliased Address := Null_Address;
   G_FXAA_Shaders    : Shader_Addr_Array := [others => Null_Address];
   G_FXAA_Count      : Natural := 0;
   G_Back_W          : Unsigned_32 := 0;
   G_Back_H          : Unsigned_32 := 0;
   G_Back_Fmt        : Unsigned_32 := 0;
   G_HDR_Active      : Boolean := False;
   G_Post_Compiled   : Boolean := False;
   G_Logged_AF       : Boolean := False;
   G_Logged_PostFX   : Boolean := False;
   G_Logged_FXAA_Sub : Boolean := False;

   --  Helper conversions
   function To_CreateFactory is new Ada.Unchecked_Conversion (Address, CreateDXGIFactory_Fn);
   function To_CreateDevice  is new Ada.Unchecked_Conversion (Address, D3D11CreateDevice_Fn);
   function To_CreateSC      is new Ada.Unchecked_Conversion (Address, CreateSwapChain_Fn);
   function To_Present       is new Ada.Unchecked_Conversion (Address, Present_Fn);
   function To_Resize        is new Ada.Unchecked_Conversion (Address, ResizeBuffers_Fn);
   function To_CreateTex2D   is new Ada.Unchecked_Conversion (Address, CreateTexture2D_Fn);
   function To_CreateDSV     is new Ada.Unchecked_Conversion (Address, CreateDSV_Fn);
   function To_CreatePS      is new Ada.Unchecked_Conversion (Address, CreatePS_Fn);
   function To_CreateSampler is new Ada.Unchecked_Conversion (Address, CreateSampler_Fn);
   function To_PSSetShader   is new Ada.Unchecked_Conversion (Address, PSSetShader_Fn);

   function Get_VTable_Entry (Obj : Address; Slot : Natural) return Address is
      VT   : Address with Import, Address => Obj;
      Func : Address with Import, Address => VT + Storage_Offset (Slot) * 8;
   begin
      return Func;
   end Get_VTable_Entry;

   procedure Safe_Release (Obj : in out Address) is
      function To_Rel is new Ada.Unchecked_Conversion (Address, Release_Fn);
      Ignored : Unsigned_32;
      pragma Unreferenced (Ignored);
   begin
      if Obj /= Null_Address then
         Ignored := To_Rel (Get_VTable_Entry (Obj, 2)) (Obj);
         Obj := Null_Address;
      end if;
   end Safe_Release;

   --  Embedded HLSL 5.0 shaders compiled at runtime via d3dcompiler_47.dll
   VS_Fullscreen_HLSL : constant String :=
     "struct VSOut { float4 pos : SV_Position; float2 uv : TEXCOORD0; };" & ASCII.LF &
     "VSOut main(uint id : SV_VertexID) {" & ASCII.LF &
     "  VSOut o;" & ASCII.LF &
     "  o.uv = float2((id << 1) & 2, id & 2);" & ASCII.LF &
     "  o.pos = float4(o.uv * float2(2.0, -2.0) + float2(-1.0, 1.0), 0.0, 1.0);" & ASCII.LF &
     "  return o;" & ASCII.LF &
     "}" & ASCII.LF;

   --  Unified Post-FX HLSL: sRGB-safe CAS + Symmetric Paired Depth-AO +
   --  Zero-Preserving Smooth Black-Floor & S-Curve Contrast + scRGB HDR
   PS_PostFX_HLSL : constant String :=
     "Texture2D<float4> tColor : register(t0);" & ASCII.LF &
     "Texture2D<float>  tDepth : register(t1);" & ASCII.LF &
     "SamplerState      sLin   : register(s0);" & ASCII.LF &
     "cbuffer CB0 : register(b0) {" & ASCII.LF &
     "  float aoStrength, blackLift, contrast, casSharp;" & ASCII.LF &
     "  float hdrPaperWhite, hdrPeakScale, enableHDR, hasDepth;" & ASCII.LF &
     "  float invW, invH, isSRGB, pad1;" & ASCII.LF &
     "};" & ASCII.LF &
     "float3 srgbToLin(float3 c) { return pow(max(c, 0.0), 2.2); }" & ASCII.LF &
     "float3 linToSrgb(float3 c) { return pow(max(c, 0.0), 1.0 / 2.2); }" & ASCII.LF &
     "float3 fetchPerceptual(float2 uv) {" & ASCII.LF &
     "  float3 s = tColor.Sample(sLin, uv).rgb;" & ASCII.LF &
     "  return (isSRGB > 0.5) ? linToSrgb(s) : s;" & ASCII.LF &
     "}" & ASCII.LF &
     "float4 main(float4 pos : SV_Position, float2 uv : TEXCOORD0) : SV_Target {" & ASCII.LF &
     "  float4 col = tColor.Sample(sLin, uv);" & ASCII.LF &
     "  float3 c = (isSRGB > 0.5) ? linToSrgb(col.rgb) : col.rgb;" & ASCII.LF &
     "  if (casSharp > 0.001) {" & ASCII.LF &
     "    float3 n = fetchPerceptual(uv + float2(0, -invH));" & ASCII.LF &
     "    float3 s = fetchPerceptual(uv + float2(0,  invH));" & ASCII.LF &
     "    float3 e = fetchPerceptual(uv + float2( invW, 0));" & ASCII.LF &
     "    float3 w = fetchPerceptual(uv + float2(-invW, 0));" & ASCII.LF &
     "    float3 mn = min(c, min(min(n, s), min(e, w)));" & ASCII.LF &
     "    float3 mx = max(c, max(max(n, s), max(e, w)));" & ASCII.LF &
     "    float3 amp = saturate(min(mn, 1.0 - mx) / max(mx, 1e-4));" & ASCII.LF &
     "    float3 dlt = mx - mn;" & ASCII.LF &
     "    float edgeMask = smoothstep(0.025, 0.10, max(dlt.r, max(dlt.g, dlt.b)));" & ASCII.LF &
     "    float3 wt = -sqrt(amp) * (0.15 * casSharp) * edgeMask;" & ASCII.LF &
     "    c = saturate((c + (n + s + e + w) * wt) / (1.0 + 4.0 * wt));" & ASCII.LF &
     "  }" & ASCII.LF &
     "  if (aoStrength > 0.001 && hasDepth > 0.5) {" & ASCII.LF &
     "    float d0 = tDepth.Sample(sLin, uv);" & ASCII.LF &
     "    if (d0 > 0.0001 && d0 < 0.9999) {" & ASCII.LF &
     "      float2 dirs[4] = {" & ASCII.LF &
     "        float2(2, 0), float2(0, 2), float2(3, 3), float2(-3, 3)" & ASCII.LF &
     "      };" & ASCII.LF &
     "      float occ = 0.0;" & ASCII.LF &
     "      [unroll] for (int i = 0; i < 4; ++i) {" & ASCII.LF &
     "        float2 dUV = dirs[i] * float2(invW, invH);" & ASCII.LF &
     "        float dp = tDepth.Sample(sLin, uv + dUV) - d0;" & ASCII.LF &
     "        float dn = tDepth.Sample(sLin, uv - dUV) - d0;" & ASCII.LF &
     "        float avgConcave = (dp + dn) * 0.5;" & ASCII.LF &
     "        if (avgConcave > 0.00008 && abs(dp) < 0.015 && abs(dn) < 0.015) {" & ASCII.LF &
     "          occ += saturate(avgConcave * 140.0);" & ASCII.LF &
     "        }" & ASCII.LF &
     "      }" & ASCII.LF &
     "      c *= (1.0 - saturate(occ * 0.25) * aoStrength * 0.35);" & ASCII.LF &
     "    }" & ASCII.LF &
     "  }" & ASCII.LF &
     "  if (blackLift > 0.001) {" & ASCII.LF &
     "    float luma = dot(c, float3(0.2126, 0.7152, 0.0722));" & ASCII.LF &
     "    float shadowW = 1.0 - smoothstep(0.0, 0.35, luma);" & ASCII.LF &
     "    float toeExp = 1.0 + blackLift * 0.35;" & ASCII.LF &
     "    c = lerp(c, pow(max(c, 1e-6), toeExp), shadowW);" & ASCII.LF &
     "  }" & ASCII.LF &
     "  if (abs(contrast - 1.0) > 0.005) {" & ASCII.LF &
     "    float3 sCurve = c * c * (3.0 - 2.0 * c);" & ASCII.LF &
     "    float cAmt = clamp(contrast - 1.0, -0.5, 0.8);" & ASCII.LF &
     "    if (cAmt >= 0.0) {" & ASCII.LF &
     "      c = lerp(c, sCurve, cAmt * 0.65);" & ASCII.LF &
     "    } else {" & ASCII.LF &
     "      c = lerp(c, float3(0.5, 0.5, 0.5), -cAmt * 0.5);" & ASCII.LF &
     "    }" & ASCII.LF &
     "  }" & ASCII.LF &
     "  if (enableHDR > 0.5) {" & ASCII.LF &
     "    float3 lin = srgbToLin(c);" & ASCII.LF &
     "    float lum = dot(lin, float3(0.2126, 0.7152, 0.0722));" & ASCII.LF &
     "    float boost = 1.0 + pow(saturate(lum), 2.0) * max(hdrPeakScale / max(hdrPaperWhite, 1.0) - 1.0, 0.0);" & ASCII.LF &
     "    c = lin * hdrPaperWhite * boost;" & ASCII.LF &
     "  } else if (isSRGB > 0.5) {" & ASCII.LF &
     "    c = srgbToLin(c);" & ASCII.LF &
     "  }" & ASCII.LF &
     "  return float4(c, col.a);" & ASCII.LF &
     "}" & ASCII.LF;

   PS_Passthru_HLSL : constant String :=
     "Texture2D<float4> t0 : register(t0);" & ASCII.LF &
     "SamplerState s0 : register(s0);" & ASCII.LF &
     "float4 main(float4 pos : SV_Position, float2 uv : TEXCOORD0) : SV_Target {" & ASCII.LF &
     "  return t0.Sample(s0, uv);" & ASCII.LF &
     "}" & ASCII.LF;

   function Compile_Shader_Blob
     (Source : String;
      Target : String) return Address
   is
      HMod : constant Win_HModule := LoadLibraryA (To_C ("d3dcompiler_47.dll"));
      Fn_A : Address;
      Code : aliased Address := Null_Address;
      Err  : aliased Address := Null_Address;
      HR   : Win_HRESULT;
      function To_Comp is new Ada.Unchecked_Conversion (Address, D3DCompile_Fn);
   begin
      if HMod = Null_Module then
         return Null_Address;
      end if;
      Fn_A := GetProcAddress (HMod, To_C ("D3DCompile"));
      if Fn_A = Null_Address then
         return Null_Address;
      end if;

      HR := To_Comp (Fn_A)
        (Source (Source'First)'Address,
         size_t (Source'Length),
         Null_Address, Null_Address, Null_Address,
         To_C ("main"), To_C (Target),
         0, 0, Code'Access, Err'Access);
      Safe_Release (Err);
      if HR < 0 then
         Safe_Release (Code);
         return Null_Address;
      end if;
      return Code;
   end Compile_Shader_Blob;

   procedure Ensure_PostFX_Shaders is
      function To_CVS is new Ada.Unchecked_Conversion (Address, CreateVS_Fn);
      function To_CBuf is new Ada.Unchecked_Conversion (Address, CreateBuffer_Fn);
      function To_Ptr  is new Ada.Unchecked_Conversion (Address, Blob_GetPtr_Fn);
      function To_Sz   is new Ada.Unchecked_Conversion (Address, Blob_GetSize_Fn);
      VS_Blob, PS_Blob, Pass_Blob : Address;
      HR : Win_HRESULT;
   begin
      if G_Post_Compiled or else G_Device = Null_Address then
         return;
      end if;
      G_Post_Compiled := True;

      VS_Blob := Compile_Shader_Blob (VS_Fullscreen_HLSL, "vs_5_0");
      if VS_Blob /= Null_Address then
         HR := To_CVS (Get_VTable_Entry (G_Device, 12))
           (G_Device,
            To_Ptr (Get_VTable_Entry (VS_Blob, 3)) (VS_Blob),
            To_Sz  (Get_VTable_Entry (VS_Blob, 4)) (VS_Blob),
            Null_Address, G_Post_VS'Access);
         Safe_Release (VS_Blob);
         if HR < 0 then
            Log_Line ("DX11: CreateVertexShader failed for PostFX");
         end if;
      end if;

      PS_Blob := Compile_Shader_Blob (PS_PostFX_HLSL, "ps_5_0");
      if PS_Blob /= Null_Address then
         HR := Orig_CreatePixelShader
           (G_Device,
            To_Ptr (Get_VTable_Entry (PS_Blob, 3)) (PS_Blob),
            To_Sz  (Get_VTable_Entry (PS_Blob, 4)) (PS_Blob),
            Null_Address, G_Post_PS'Access);
         Safe_Release (PS_Blob);
         if HR < 0 then
            Log_Line ("DX11: CreatePixelShader failed for PostFX");
         end if;
      end if;

      Pass_Blob := Compile_Shader_Blob (PS_Passthru_HLSL, "ps_5_0");
      if Pass_Blob /= Null_Address then
         HR := Orig_CreatePixelShader
           (G_Device,
            To_Ptr (Get_VTable_Entry (Pass_Blob, 3)) (Pass_Blob),
            To_Sz  (Get_VTable_Entry (Pass_Blob, 4)) (Pass_Blob),
            Null_Address, G_FXAA_Passthru'Access);
         Safe_Release (Pass_Blob);
      end if;

      declare
         CB_Desc : aliased D3D11_BUFFER_DESC :=
           (ByteWidth           => PostFX_CB_Data'Size / 8,
            Usage               => 0, --  D3D11_USAGE_DEFAULT
            BindFlags           => D3D11_BIND_CONSTANT_BUFFER,
            CPUAccessFlags      => 0,
            MiscFlags           => 0,
            StructureByteStride => 0);
         Smp_Desc : aliased D3D11_SAMPLER_DESC :=
           (Filter         => D3D11_FILTER_MIN_MAG_MIP_LINEAR,
            AddressU       => 3, --  CLAMP
            AddressV       => 3,
            AddressW       => 3,
            MipLODBias     => 0.0,
            MaxAnisotropy  => 1,
            ComparisonFunc => 1,
            BorderColor    => [0.0, 0.0, 0.0, 0.0],
            MinLOD         => 0.0,
            MaxLOD         => 3.4e38);
      begin
         HR := To_CBuf (Get_VTable_Entry (G_Device, 3))
           (G_Device, CB_Desc'Access, Null_Address, G_Post_CB'Access);
         if HR < 0 then
            Log_Line ("DX11: CreateBuffer failed for PostFX CB");
         end if;
         HR := Orig_CreateSampler (G_Device, Smp_Desc'Access, G_Post_Sampler'Access);
         if HR < 0 then
            Log_Line ("DX11: CreateSamplerState failed for PostFX");
         end if;
      end;
   end Ensure_PostFX_Shaders;

   procedure Release_Backbuffer_Resources is
   begin
      Safe_Release (G_Back_RTV);
      Safe_Release (G_Copy_SRV);
      Safe_Release (G_Copy_Tex);
      G_Back_W := 0;
      G_Back_H := 0;
   end Release_Backbuffer_Resources;

   procedure Run_PostFX_On_Present (SC : Address; Cfg : Mod_Config) is
      function To_GetBuf is new Ada.Unchecked_Conversion (Address, GetBuffer_Fn);
      function To_CRTV   is new Ada.Unchecked_Conversion (Address, CreateRTV_Fn);
      function To_CSRV   is new Ada.Unchecked_Conversion (Address, CreateSRV_Fn);
      function To_Copy   is new Ada.Unchecked_Conversion (Address, CopyResource_Fn);
      function To_Upd    is new Ada.Unchecked_Conversion (Address, UpdateSubresource_Fn);
      function To_VSSet  is new Ada.Unchecked_Conversion (Address, VSSetShader_Fn);
      function To_SRVs   is new Ada.Unchecked_Conversion (Address, PSSetSRVs_Fn);
      function To_Smps   is new Ada.Unchecked_Conversion (Address, PSSetSamplers_Fn);
      function To_CBs    is new Ada.Unchecked_Conversion (Address, PSSetCBs_Fn);
      function To_OMSet  is new Ada.Unchecked_Conversion (Address, OMSetRTs_Fn);
      function To_OMGet  is new Ada.Unchecked_Conversion (Address, OMGetRTs_Fn);
      function To_IASet  is new Ada.Unchecked_Conversion (Address, IASetTopo_Fn);
      function To_IAGet  is new Ada.Unchecked_Conversion (Address, IAGetTopo_Fn);
      function To_Draw   is new Ada.Unchecked_Conversion (Address, Draw_Fn);
      function To_RSSetV is new Ada.Unchecked_Conversion (Address, RSSetViewports_Fn);
      function To_RSGetV is new Ada.Unchecked_Conversion (Address, RSGetViewports_Fn);
      function To_IASetL is new Ada.Unchecked_Conversion (Address, IASetInputLayout_Fn);
      function To_IAGetL is new Ada.Unchecked_Conversion (Address, IAGetInputLayout_Fn);
      function To_OMSetB is new Ada.Unchecked_Conversion (Address, OMSetBlend_Fn);
      function To_OMGetB is new Ada.Unchecked_Conversion (Address, OMGetBlend_Fn);
      function To_OMSetD is new Ada.Unchecked_Conversion (Address, OMSetDS_Fn);
      function To_OMGetD is new Ada.Unchecked_Conversion (Address, OMGetDS_Fn);
      function To_RSSetS is new Ada.Unchecked_Conversion (Address, RSSetState_Fn);
      function To_RSGetS is new Ada.Unchecked_Conversion (Address, RSGetState_Fn);
      function To_PSGet  is new Ada.Unchecked_Conversion (Address, PSGetShader_Fn);
      function To_VSGet  is new Ada.Unchecked_Conversion (Address, VSGetShader_Fn);

      type Tex2D_GetDesc_Fn is access procedure
        (This : Address; Desc : access D3D11_TEXTURE2D_DESC) with Convention => Stdcall;
      function To_GetDesc is new Ada.Unchecked_Conversion (Address, Tex2D_GetDesc_Fn);

      Back_Tex : aliased Address := Null_Address;
      B_Desc   : aliased D3D11_TEXTURE2D_DESC;
      HR       : Win_HRESULT;
   begin
      if G_Device = Null_Address or else G_Context = Null_Address then
         return;
      end if;

      Ensure_PostFX_Shaders;
      if G_Post_VS = Null_Address or else G_Post_PS = Null_Address or else G_Post_CB = Null_Address then
         return;
      end if;

      HR := To_GetBuf (Get_VTable_Entry (SC, 9))
        (SC, 0, IID_ID3D11Texture2D'Address, Back_Tex'Access);
      if HR < 0 or else Back_Tex = Null_Address then
         return;
      end if;

      To_GetDesc (Get_VTable_Entry (Back_Tex, 10)) (Back_Tex, B_Desc'Access);

      if B_Desc.Width /= G_Back_W or else B_Desc.Height /= G_Back_H
        or else B_Desc.Format /= G_Back_Fmt or else G_Back_RTV = Null_Address
      then
         Release_Backbuffer_Resources;
         G_Back_W   := B_Desc.Width;
         G_Back_H   := B_Desc.Height;
         G_Back_Fmt := B_Desc.Format;

         declare
            Copy_Desc : aliased D3D11_TEXTURE2D_DESC := B_Desc;
         begin
            Copy_Desc.BindFlags := D3D11_BIND_SHADER_RESOURCE;
            Copy_Desc.Usage     := 0;
            Copy_Desc.CPUAccessFlags := 0;
            Copy_Desc.MiscFlags := 0;
            HR := Orig_CreateTexture2D (G_Device, Copy_Desc'Access, Null_Address, G_Copy_Tex'Access);
            if HR >= 0 and then G_Copy_Tex /= Null_Address then
               HR := To_CSRV (Get_VTable_Entry (G_Device, 7))
                 (G_Device, G_Copy_Tex, Null_Address, G_Copy_SRV'Access);
            end if;
            HR := To_CRTV (Get_VTable_Entry (G_Device, 9))
              (G_Device, Back_Tex, Null_Address, G_Back_RTV'Access);
            if HR < 0 then
               Log_Line ("DX11: CreateRenderTargetView failed for BackBuffer");
            end if;
         end;
      end if;

      if G_Copy_Tex /= Null_Address and then G_Copy_SRV /= Null_Address and then G_Back_RTV /= Null_Address then
         --  Copy current backbuffer into readable SRV texture
         To_Copy (Get_VTable_Entry (G_Context, 47)) (G_Context, G_Copy_Tex, Back_Tex);

         declare
            CB : aliased PostFX_CB_Data :=
              (AO_Strength     => (if Cfg.Enable_Depth_AO
                                   then Interfaces.C.C_float (Cfg.AO_Strength_Pct) / 100.0
                                   else 0.0),
               Black_Lift      => (if Cfg.Enable_Black_Floor_Cal
                                   then Interfaces.C.C_float (Cfg.Black_Floor_Lift_Pct) / 100.0
                                   else 0.0),
               Contrast        => (if Cfg.Enable_Black_Floor_Cal
                                   then Interfaces.C.C_float (Cfg.Contrast_Pct) / 100.0
                                   else 1.0),
               CAS_Sharp       => (if Cfg.AA_Mode = AA_SMAA_CAS
                                   then Interfaces.C.C_float (Cfg.CAS_Sharpening_Pct) / 100.0
                                   else 0.0),
               HDR_Paper_White => Interfaces.C.C_float (Cfg.HDR_Paper_White_Nits) / 80.0,
               HDR_Peak_Scale  => Interfaces.C.C_float (Cfg.HDR_Peak_Nits) / 80.0,
               Enable_HDR      => (if G_HDR_Active and then Should_Run_Native_HDR (Cfg) then 1.0 else 0.0),
               Has_Depth       => (if G_Depth_SRV /= Null_Address then 1.0 else 0.0),
               Inv_Width       => (if G_Back_W > 0 then 1.0 / Interfaces.C.C_float (G_Back_W) else 0.0),
               Inv_Height      => (if G_Back_H > 0 then 1.0 / Interfaces.C.C_float (G_Back_H) else 0.0),
               Is_SRGB         => (if G_Back_Fmt = 29 or else G_Back_Fmt = 91 then 1.0 else 0.0),
               Pad1            => 0.0);
            SRVs     : aliased array (0 .. 1) of Address := [G_Copy_SRV, G_Depth_SRV];
            NullSRVs : aliased array (0 .. 1) of Address := [Null_Address, Null_Address];
            Smps     : aliased array (0 .. 0) of Address := [G_Post_Sampler];
            CBs      : aliased array (0 .. 0) of Address := [G_Post_CB];
            RTVs     : aliased array (0 .. 0) of Address := [G_Back_RTV];
            Prev_RT    : aliased Address := Null_Address;
            Prev_DSV   : aliased Address := Null_Address;
            Prev_Top   : aliased Unsigned_32 := D3D11_PRIMITIVE_TOPOLOGY_TRIANGLELIST;
            Prev_IL    : aliased Address := Null_Address;
            Prev_Blend : aliased Address := Null_Address;
            Prev_BFac  : aliased Float_4 := [0.0, 0.0, 0.0, 0.0];
            Prev_Mask  : aliased Unsigned_32 := 16#FFFF_FFFF#;
            Prev_DSS   : aliased Address := Null_Address;
            Prev_SRef  : aliased Unsigned_32 := 0;
            Prev_RS    : aliased Address := Null_Address;
            Prev_PS    : aliased Address := Null_Address;
            Prev_VS    : aliased Address := Null_Address;
            Prev_GS    : aliased Address := Null_Address;
            Prev_HS    : aliased Address := Null_Address;
            Prev_DS    : aliased Address := Null_Address;
            Prev_VP_N  : aliased Unsigned_32 := 1;
            Prev_VP    : aliased D3D11_VIEWPORT := (0.0, 0.0, 0.0, 0.0, 0.0, 1.0);
            Full_VP    : aliased D3D11_VIEWPORT :=
              (TopLeftX => 0.0, TopLeftY => 0.0,
               Width    => Interfaces.C.C_float (G_Back_W),
               Height   => Interfaces.C.C_float (G_Back_H),
               MinDepth => 0.0, MaxDepth => 1.0);
            Zero_BFac  : aliased Float_4 := [0.0, 0.0, 0.0, 0.0];
         begin
            --  Save full pipeline state (vtable slots verified against d3d11.h)
            To_OMGet  (Get_VTable_Entry (G_Context, 89)) (G_Context, 1, Prev_RT'Address, Prev_DSV'Address);
            To_IAGet  (Get_VTable_Entry (G_Context, 83)) (G_Context, Prev_Top'Access);
            To_IAGetL (Get_VTable_Entry (G_Context, 78)) (G_Context, Prev_IL'Access);
            To_OMGetB (Get_VTable_Entry (G_Context, 91)) (G_Context, Prev_Blend'Access, Prev_BFac'Address, Prev_Mask'Access);
            To_OMGetD (Get_VTable_Entry (G_Context, 92)) (G_Context, Prev_DSS'Access, Prev_SRef'Access);
            To_RSGetS (Get_VTable_Entry (G_Context, 94)) (G_Context, Prev_RS'Access);
            To_RSGetV (Get_VTable_Entry (G_Context, 95)) (G_Context, Prev_VP_N'Access, Prev_VP'Access);
            To_PSGet  (Get_VTable_Entry (G_Context, 74)) (G_Context, Prev_PS'Access, Null_Address, Null_Address);
            To_VSGet  (Get_VTable_Entry (G_Context, 76)) (G_Context, Prev_VS'Access, Null_Address, Null_Address);
            To_VSGet  (Get_VTable_Entry (G_Context, 82)) (G_Context, Prev_GS'Access, Null_Address, Null_Address);
            To_VSGet  (Get_VTable_Entry (G_Context, 98)) (G_Context, Prev_HS'Access, Null_Address, Null_Address);
            To_VSGet  (Get_VTable_Entry (G_Context, 102)) (G_Context, Prev_DS'Access, Null_Address, Null_Address);

            To_Upd    (Get_VTable_Entry (G_Context, 48))
              (G_Context, G_Post_CB, 0, Null_Address, CB'Address, 0, 0);
            To_OMSet  (Get_VTable_Entry (G_Context, 33)) (G_Context, 1, RTVs (0)'Address, Null_Address);
            To_OMSetB (Get_VTable_Entry (G_Context, 35)) (G_Context, Null_Address, Zero_BFac'Address, 16#FFFF_FFFF#);
            To_OMSetD (Get_VTable_Entry (G_Context, 36)) (G_Context, Null_Address, 0);
            To_RSSetS (Get_VTable_Entry (G_Context, 43)) (G_Context, Null_Address);
            To_RSSetV (Get_VTable_Entry (G_Context, 44)) (G_Context, 1, Full_VP'Access);
            To_IASetL (Get_VTable_Entry (G_Context, 17)) (G_Context, Null_Address);
            To_IASet  (Get_VTable_Entry (G_Context, 24)) (G_Context, D3D11_PRIMITIVE_TOPOLOGY_TRIANGLELIST);
            To_VSSet  (Get_VTable_Entry (G_Context, 11)) (G_Context, G_Post_VS, Null_Address, 0);
            To_VSSet  (Get_VTable_Entry (G_Context, 23)) (G_Context, Null_Address, Null_Address, 0); --  GS
            To_VSSet  (Get_VTable_Entry (G_Context, 60)) (G_Context, Null_Address, Null_Address, 0); --  HS
            To_VSSet  (Get_VTable_Entry (G_Context, 64)) (G_Context, Null_Address, Null_Address, 0); --  DS
            Orig_PSSetShader (G_Context, G_Post_PS, Null_Address, 0);
            To_SRVs   (Get_VTable_Entry (G_Context, 8))  (G_Context, 0, 2, SRVs (0)'Address);
            To_Smps   (Get_VTable_Entry (G_Context, 10)) (G_Context, 0, 1, Smps (0)'Address);
            To_CBs    (Get_VTable_Entry (G_Context, 16)) (G_Context, 0, 1, CBs (0)'Address);

            To_Draw   (Get_VTable_Entry (G_Context, 13)) (G_Context, 3, 0);

            if not G_Logged_PostFX then
               G_Logged_PostFX := True;
               Log_Line ("DX11: PostFX pass active ("
                         & Unsigned_32'Image (G_Back_W) & "x" & Unsigned_32'Image (G_Back_H)
                         & " Fmt=" & DXGI_Format_Name (G_Back_Fmt)
                         & "(" & Unsigned_32'Image (G_Back_Fmt) & ")"
                         & " HDR=" & Boolean'Image (G_HDR_Active and then Should_Run_Native_HDR (Cfg))
                         & " DepthSRV=" & Boolean'Image (G_Depth_SRV /= Null_Address)
                         & " CAS=" & Boolean'Image (Cfg.AA_Mode = AA_SMAA_CAS)
                         & " AO=" & Boolean'Image (Cfg.Enable_Depth_AO)
                         & " BlackCal=" & Boolean'Image (Cfg.Enable_Black_Floor_Cal) & ")");
            end if;

            --  Restore full pipeline state cleanly
            To_SRVs   (Get_VTable_Entry (G_Context, 8))  (G_Context, 0, 2, NullSRVs (0)'Address);
            To_OMSet  (Get_VTable_Entry (G_Context, 33)) (G_Context, 1, Prev_RT'Address, Prev_DSV);
            To_OMSetB (Get_VTable_Entry (G_Context, 35)) (G_Context, Prev_Blend, Prev_BFac'Address, Prev_Mask);
            To_OMSetD (Get_VTable_Entry (G_Context, 36)) (G_Context, Prev_DSS, Prev_SRef);
            To_RSSetS (Get_VTable_Entry (G_Context, 43)) (G_Context, Prev_RS);
            if Prev_VP_N > 0 then
               To_RSSetV (Get_VTable_Entry (G_Context, 44)) (G_Context, 1, Prev_VP'Access);
            end if;
            To_IASetL (Get_VTable_Entry (G_Context, 17)) (G_Context, Prev_IL);
            To_IASet  (Get_VTable_Entry (G_Context, 24)) (G_Context, Prev_Top);
            To_VSSet  (Get_VTable_Entry (G_Context, 11)) (G_Context, Prev_VS, Null_Address, 0);
            To_VSSet  (Get_VTable_Entry (G_Context, 23)) (G_Context, Prev_GS, Null_Address, 0);
            To_VSSet  (Get_VTable_Entry (G_Context, 60)) (G_Context, Prev_HS, Null_Address, 0);
            To_VSSet  (Get_VTable_Entry (G_Context, 64)) (G_Context, Prev_DS, Null_Address, 0);
            Orig_PSSetShader (G_Context, Prev_PS, Null_Address, 0);

            Safe_Release (Prev_RT);
            Safe_Release (Prev_DSV);
            Safe_Release (Prev_IL);
            Safe_Release (Prev_Blend);
            Safe_Release (Prev_DSS);
            Safe_Release (Prev_RS);
            Safe_Release (Prev_PS);
            Safe_Release (Prev_VS);
            Safe_Release (Prev_GS);
            Safe_Release (Prev_HS);
            Safe_Release (Prev_DS);
         end;
      end if;

      Safe_Release (Back_Tex);
   exception
      when others =>
         Safe_Release (Back_Tex);
   end Run_PostFX_On_Present;

   --  #6: Force 16x Anisotropic Filtering on linear/aniso samplers
   function Hooked_CreateSamplerState
     (This   : Address;
      Desc   : access D3D11_SAMPLER_DESC;
      OutSmp : access Address) return Win_HRESULT
     with Convention => Stdcall;

   function Hooked_CreateSamplerState
     (This   : Address;
      Desc   : access D3D11_SAMPLER_DESC;
      OutSmp : access Address) return Win_HRESULT
   is
      Cfg : constant Mod_Config := Current_Config;
   begin
      if Cfg.Enable_Aniso_Override and then Desc /= null then
         --  Upgrade standard linear/trilinear/anisotropic samplers while
         --  leaving point samplers (0) and shadow comparison samplers (>=0x80) untouched.
         if Desc.Filter = D3D11_FILTER_MIN_MAG_MIP_LINEAR
           or else Desc.Filter = D3D11_FILTER_ANISOTROPIC
         then
            declare
               Mod_Desc : aliased D3D11_SAMPLER_DESC := Desc.all;
            begin
               Mod_Desc.Filter        := D3D11_FILTER_ANISOTROPIC;
               Mod_Desc.MaxAnisotropy := Unsigned_32 (Cfg.Aniso_Level);
               if not G_Logged_AF then
                  G_Logged_AF := True;
                  Log_Line ("DX11: Anisotropic Filtering override active ("
                            & Positive'Image (Cfg.Aniso_Level) & "x)");
               end if;
               return Orig_CreateSampler (This, Mod_Desc'Access, OutSmp);
            end;
         end if;
      end if;
      return Orig_CreateSampler (This, Desc, OutSmp);
   end Hooked_CreateSamplerState;

   --  #7: Capture reversed depth buffer texture as shader-readable SRV
   function Hooked_CreateTexture2D
     (This   : Address;
      Desc   : access D3D11_TEXTURE2D_DESC;
      Init   : Address;
      OutTex : access Address) return Win_HRESULT
     with Convention => Stdcall;

   function Hooked_CreateTexture2D
     (This   : Address;
      Desc   : access D3D11_TEXTURE2D_DESC;
      Init   : Address;
      OutTex : access Address) return Win_HRESULT
   is
      Cfg : constant Mod_Config := Current_Config;
      HR  : Win_HRESULT;
   begin
      --  #20/#21 Log exact live shadow/depth/RT CreateTexture2D creation dimensions
      if Desc /= null
        and then (Cfg.Log_Shadow_Allocs or else Cfg.Enable_Telemetry)
        and then Should_Log_Texture_Alloc
          (Desc.Width, Desc.Height, Desc.Format, Desc.BindFlags)
      then
         Record_Texture_Allocation
           (Cfg          => Cfg,
            Width        => Desc.Width,
            Height       => Desc.Height,
            Format       => Desc.Format,
            Bind_Flags   => Desc.BindFlags,
            Mip_Levels   => Desc.MipLevels,
            Sample_Count => Desc.SampleDesc.Count);
      end if;

      if Cfg.Enable_Depth_AO
        and then not Cfg.Yield_To_External_Overlay
        and then Desc /= null
        and then (Desc.BindFlags and D3D11_BIND_DEPTH_STENCIL) /= 0
        and then Desc.Width >= 1280 and then Desc.Height >= 720
        and then Desc.SampleDesc.Count <= 1
      then
         declare
            Mod_Desc : aliased D3D11_TEXTURE2D_DESC := Desc.all;
            SRV_Fmt  : Unsigned_32 := 0;
            DSV_Fmt  : Unsigned_32 := 0;
         begin
            if Mod_Desc.Format = DXGI_FORMAT_D24_UNORM_S8_UINT
              or else Mod_Desc.Format = DXGI_FORMAT_R24G8_TYPELESS
            then
               Mod_Desc.Format    := DXGI_FORMAT_R24G8_TYPELESS;
               Mod_Desc.BindFlags := Mod_Desc.BindFlags or D3D11_BIND_SHADER_RESOURCE;
               SRV_Fmt            := DXGI_FORMAT_R24_UNORM_X8_TYPELESS;
               DSV_Fmt            := DXGI_FORMAT_D24_UNORM_S8_UINT;
            elsif Mod_Desc.Format = DXGI_FORMAT_D32_FLOAT
              or else Mod_Desc.Format = DXGI_FORMAT_R32_TYPELESS
            then
               Mod_Desc.Format    := DXGI_FORMAT_R32_TYPELESS;
               Mod_Desc.BindFlags := Mod_Desc.BindFlags or D3D11_BIND_SHADER_RESOURCE;
               SRV_Fmt            := DXGI_FORMAT_R32_FLOAT;
               DSV_Fmt            := DXGI_FORMAT_D32_FLOAT;
            end if;

            if SRV_Fmt /= 0 then
               HR := Orig_CreateTexture2D (This, Mod_Desc'Access, Init, OutTex);
               if HR >= 0 and then OutTex /= null and then OutTex.all /= Null_Address then
                  declare
                     function To_CSRV is new Ada.Unchecked_Conversion (Address, CreateSRV_Fn);
                     SRV_Desc : aliased D3D11_SHADER_RESOURCE_VIEW_DESC_Tex2D :=
                       (Format          => SRV_Fmt,
                        ViewDimension   => 4,
                        MostDetailedMip => 0,
                        MipLevels       => 1,
                        Pad0            => 0,
                        Pad1            => 0);
                     New_SRV : aliased Address := Null_Address;
                     HR2     : Win_HRESULT;
                  begin
                     HR2 := To_CSRV (Get_VTable_Entry (This, 7))
                       (This, OutTex.all, SRV_Desc'Address, New_SRV'Access);
                     if HR2 >= 0 and then New_SRV /= Null_Address then
                        Safe_Release (G_Depth_SRV);
                        G_Depth_Tex      := OutTex.all;
                        G_Depth_Orig_Fmt := DSV_Fmt;
                        G_Depth_SRV      := New_SRV;
                        Log_Line ("DX11: Captured reversed depth SRV ("
                                  & Unsigned_32'Image (Desc.Width) & "x"
                                  & Unsigned_32'Image (Desc.Height) & ")");
                     end if;
                  end;
                  return HR;
               end if;
            end if;
         end;
      end if;

      return Orig_CreateTexture2D (This, Desc, Init, OutTex);
   end Hooked_CreateTexture2D;

   --  Supply concrete DSV format when game passes pDesc = NULL for our typeless depth texture
   function Hooked_CreateDepthStencilView
     (This   : Address;
      Res    : Address;
      Desc   : Address;
      OutDSV : access Address) return Win_HRESULT
     with Convention => Stdcall;

   function Hooked_CreateDepthStencilView
     (This   : Address;
      Res    : Address;
      Desc   : Address;
      OutDSV : access Address) return Win_HRESULT
   is
   begin
      if Desc = Null_Address
        and then Res /= Null_Address
        and then Res = G_Depth_Tex
        and then G_Depth_Orig_Fmt /= 0
      then
         declare
            DSV_Desc : aliased D3D11_DEPTH_STENCIL_VIEW_DESC_Tex2D :=
              (Format        => G_Depth_Orig_Fmt,
               ViewDimension => 3, --  D3D11_DSV_DIMENSION_TEXTURE2D
               Flags         => 0,
               MipSlice      => 0,
               Pad0          => 0,
               Pad1          => 0);
         begin
            return Orig_CreateDSV (This, Res, DSV_Desc'Address, OutDSV);
         end;
      end if;
      return Orig_CreateDSV (This, Res, Desc, OutDSV);
   end Hooked_CreateDepthStencilView;

   --  #6: Hash loaded DXBC pixel shaders & auto-match verified FXAA passes
   function Hooked_CreatePixelShader
     (This  : Address;
      Code  : Address;
      Len   : size_t;
      Link  : Address;
      OutPS : access Address) return Win_HRESULT
     with Convention => Stdcall;

   function Hooked_CreatePixelShader
     (This  : Address;
      Code  : Address;
      Len   : size_t;
      Link  : Address;
      OutPS : access Address) return Win_HRESULT
   is
      HR  : constant Win_HRESULT := Orig_CreatePixelShader (This, Code, Len, Link, OutPS);
      Cfg : constant Mod_Config  := Current_Config;
   begin
      if HR >= 0 and then Code /= Null_Address and then Len > 0 and then Len <= 262_144
        and then OutPS /= null and then OutPS.all /= Null_Address
      then
         declare
            View : Byte_Array (0 .. Natural (Len) - 1) with Import, Address => Code;
            H    : constant Unsigned_64 := Hash_FNV1a_64 (View);
            Is_FXAA : constant Boolean :=
              H = FXAA_Hash_InGame
              or else H = FXAA_Hash_RTM
              or else (Cfg.FXAA_Shader_Hash /= 0 and then H = Cfg.FXAA_Shader_Hash);
         begin
            if Cfg.Log_Shader_Hashes then
               Log_Line ("PS Hash=0x" & Unsigned_64'Image (H) & " len=" & size_t'Image (Len));
            end if;
            if Is_FXAA and then G_FXAA_Count < Max_FXAA_Slots then
               G_FXAA_Count := G_FXAA_Count + 1;
               G_FXAA_Shaders (G_FXAA_Count) := OutPS.all;
               Log_Line ("DX11: Matched FXAA pixel shader #" & Natural'Image (G_FXAA_Count));
            end if;
         end;
      end if;
      return HR;
   end Hooked_CreatePixelShader;

   function Is_Tracked_FXAA (Shader : Address) return Boolean is
   begin
      for I in 1 .. G_FXAA_Count loop
         if G_FXAA_Shaders (I) = Shader then
            return True;
         end if;
      end loop;
      return False;
   end Is_Tracked_FXAA;

   procedure Hooked_PSSetShader
     (This     : Address;
      Shader   : Address;
      ClassIns : Address;
      NumClass : Unsigned_32)
     with Convention => Stdcall;

   procedure Hooked_PSSetShader
     (This     : Address;
      Shader   : Address;
      ClassIns : Address;
      NumClass : Unsigned_32)
   is
      Cfg : constant Mod_Config := Current_Config;
   begin
      if Shader /= Null_Address
        and then G_FXAA_Count > 0
        and then not Is_AB_Bypass_Active
        and then Cfg.AA_Mode /= AA_Vanilla_FXAA
        and then Is_Tracked_FXAA (Shader)
      then
         Ensure_PostFX_Shaders;
         if G_FXAA_Passthru /= Null_Address then
            if not G_Logged_FXAA_Sub then
               G_Logged_FXAA_Sub := True;
               Log_Line ("DX11: Replaced game FXAA pass with clean passthrough");
            end if;
            Orig_PSSetShader (This, G_FXAA_Passthru, Null_Address, 0);
            return;
         end if;
      end if;
      Orig_PSSetShader (This, Shader, ClassIns, NumClass);
   end Hooked_PSSetShader;

   function Hooked_Present
     (This    : Address;
      SyncInt : Unsigned_32;
      Flags   : Unsigned_32) return Win_HRESULT
     with Convention => Stdcall;

   function Hooked_Present
     (This    : Address;
      SyncInt : Unsigned_32;
      Flags   : Unsigned_32) return Win_HRESULT
   is
      Cfg         : Mod_Config;
      Eff_Sync    : Unsigned_32 := SyncInt;
      HR          : Win_HRESULT;
      Dt_Ms_Milli : Natural := 0;
      FPS_Tenth   : Natural := 0;
   begin
      --  If the game created D3D11Device + SwapChain before DirectInput8Create,
      --  adopt the live SwapChain/Device/Context on the very first Present!
      if This /= Null_Address and then (G_SwapChain = Null_Address or else G_Device = Null_Address) then
         if G_SwapChain = Null_Address then
            G_SwapChain := This;
         end if;
         if G_Device = Null_Address then
            declare
               function To_GetDev is new Ada.Unchecked_Conversion (Address, SC_GetDevice_Fn);
               function To_GetCtx is new Ada.Unchecked_Conversion (Address, GetImmediateContext_Fn);
               Live_Dev : aliased Address := Null_Address;
               Live_Ctx : aliased Address := Null_Address;
               HR_Dev   : Win_HRESULT;
            begin
               --  IDXGIDeviceSubObject::GetDevice is IDXGISwapChain vtable slot 7
               HR_Dev := To_GetDev (Get_VTable_Entry (This, 7))
                 (This, IID_ID3D11Device'Address, Live_Dev'Access);
               if HR_Dev >= 0 and then Live_Dev /= Null_Address then
                  G_Device := Live_Dev;
                  if G_Context = Null_Address then
                     To_GetCtx (Get_VTable_Entry (G_Device, 40)) (G_Device, Live_Ctx'Access);
                     if Live_Ctx /= Null_Address then
                        G_Context := Live_Ctx;
                        if Orig_PSSetShader = null then
                           declare
                              O_SetPS : Address;
                           begin
                              if Hook_VTable_Slot
                                   (G_Context, 9, Hooked_PSSetShader'Address, O_SetPS)
                              then
                                 Orig_PSSetShader := To_PSSetShader (O_SetPS);
                                 Log_Line ("DX11: Hooked live ID3D11DeviceContext::PSSetShader");
                              end if;
                           end;
                        end if;
                     end if;
                  end if;
                  Log_Line ("DX11: Adopted live SwapChain/Device/Context on first Present");
               end if;
            exception
               when others =>
                  null;
            end;
         end if;
      end if;

      Maybe_Reload_Config;
      Cfg := Current_Config;
      Poll_Dev_Hotkeys (Cfg);
      Cfg := Current_Config;
      Sync_Telemetry_Dir;
      Sync_Extras_Hot_Config (Cfg);
      Sync_Render_Hot_Config (Cfg);

      if not Is_AB_Bypass_Active
        and then (Should_Run_Native_PostFX (Cfg) or else Cfg.AA_Mode = AA_SMAA_CAS)
      then
         if not Cfg.Yield_To_External_Overlay then
            Run_PostFX_On_Present (This, Cfg);
         end if;
      end if;

      if Cfg.Enable_FPS_Unlock then
         Eff_Sync := 0;
         if not G_Logged_FPS_Unlock then
            G_Logged_FPS_Unlock := True;
            Log_Line ("DXGI: FPS unlock active (target="
                      & Natural'Image (Cfg.Target_FPS) & " FPS)");
         end if;
      else
         G_Logged_FPS_Unlock := False;
      end if;

      HR := Orig_Present (This, Eff_Sync, Flags);

      if G_QPC_Freq = 0 then
         declare
            Ign_F : constant Win_BOOL := QueryPerformanceFrequency (G_QPC_Freq'Access);
            pragma Unreferenced (Ign_F);
         begin
            null;
         end;
      end if;

      --  #14 Precision monotonic QPC frame pacer (coarse Sleep + bounded spin-tail)
      if Cfg.Enable_FPS_Unlock then
         if G_QPC_Freq > 0 then
            declare
               Now_QPC : aliased Integer_64 := 0;
               Ign_Q   : Win_BOOL;
               pragma Unreferenced (Ign_Q);
            begin
               Ign_Q := QueryPerformanceCounter (Now_QPC'Access);
               if G_Last_Present_QPC > 0 and then Now_QPC >= G_Last_Present_QPC
                 and then Unsigned_64 (G_QPC_Freq) >= 1_000
                 and then Unsigned_64 (G_QPC_Freq) <= 10_000_000_000
               then
                  declare
                     Freq_U    : constant Unsigned_64 := Unsigned_64 (G_QPC_Freq);
                     Target_T  : constant Unsigned_64 :=
                       Compute_Frame_Ticks (Freq_U, Cfg.Target_FPS);
                     Elapsed_T : constant Unsigned_64 :=
                       Unsigned_64 (Now_QPC - G_Last_Present_QPC);
                  begin
                     if Target_T > 0 and then Elapsed_T < Target_T then
                        declare
                           Rem_T    : constant Unsigned_64 := Target_T - Elapsed_T;
                           Sleep_Ms : constant Natural :=
                             (if Rem_T <= Freq_U
                              then Compute_Coarse_Sleep_Ms (Rem_T, Freq_U)
                              else 0);
                           Deadline : constant Integer_64 :=
                             G_Last_Present_QPC + Integer_64 (Target_T);
                        begin
                           if Sleep_Ms > 0 then
                              Win_Sleep (Win_DWORD (Sleep_Ms));
                           end if;
                           for Spin in 1 .. 500_000 loop
                              Ign_Q := QueryPerformanceCounter (Now_QPC'Access);
                              exit when Now_QPC >= Deadline;
                           end loop;
                        end;
                     end if;
                  end;
               end if;
               G_Last_Present_QPC := Now_QPC;
            end;
         end if;
      else
         G_Last_Present_QPC := 0;
      end if;

      --  #21 Compute exact frame delta & publish periodic CSV telemetry
      if G_QPC_Freq > 0 then
         declare
            Tel_QPC : aliased Integer_64 := 0;
            Ign_T   : constant Win_BOOL := QueryPerformanceCounter (Tel_QPC'Access);
            pragma Unreferenced (Ign_T);
         begin
            if G_Last_Telemetry_QPC > 0 and then Tel_QPC > G_Last_Telemetry_QPC then
               declare
                  Delta_T  : constant Unsigned_64 :=
                    Unsigned_64 (Tel_QPC - G_Last_Telemetry_QPC);
                  Freq_U   : constant Unsigned_64 := Unsigned_64 (G_QPC_Freq);
                  Dt_U64   : constant Unsigned_64 :=
                    (if Delta_T <= 10 * Freq_U
                     then (Delta_T * 1_000_000) / Freq_U
                     else 10_000_000);
               begin
                  if Dt_U64 <= 10_000_000 then
                     Dt_Ms_Milli := Natural (Dt_U64);
                  else
                     Dt_Ms_Milli := 10_000_000;
                  end if;
                  if Dt_Ms_Milli > 0 then
                     declare
                        FPS_U64 : constant Unsigned_64 :=
                          10_000_000 / Unsigned_64 (Dt_Ms_Milli);
                     begin
                        FPS_Tenth := Natural (Unsigned_64'Min (FPS_U64, 99_999));
                     end;
                  end if;
               end;
            end if;
            G_Last_Telemetry_QPC := Tel_QPC;
         end;
      end if;

      Record_Present_Frame
        (Cfg         => Cfg,
         Dt_Ms_Milli => Dt_Ms_Milli,
         FPS_Tenth   => FPS_Tenth,
         HDR_Active  => G_HDR_Active and then Should_Run_Native_HDR (Cfg));

      return HR;
   end Hooked_Present;

   function Hooked_ResizeBuffers
     (This        : Address;
      BufferCount : Unsigned_32;
      Width       : Unsigned_32;
      Height      : Unsigned_32;
      NewFormat   : Unsigned_32;
      SwapFlags   : Unsigned_32) return Win_HRESULT
     with Convention => Stdcall;

   function Hooked_ResizeBuffers
     (This        : Address;
      BufferCount : Unsigned_32;
      Width       : Unsigned_32;
      Height      : Unsigned_32;
      NewFormat   : Unsigned_32;
      SwapFlags   : Unsigned_32) return Win_HRESULT
   is
      Cfg : constant Mod_Config := Current_Config;
      Fmt : Unsigned_32 := NewFormat;
   begin
      Release_Backbuffer_Resources;
      if G_HDR_Active and then Should_Run_Native_HDR (Cfg) then
         Fmt := DXGI_FORMAT_R16G16B16A16_FLOAT;
      end if;
      return Orig_ResizeBuffers (This, BufferCount, Width, Height, Fmt, SwapFlags);
   end Hooked_ResizeBuffers;

   procedure Attach_Device_And_Context_Hooks (Dev : Address; Ctx_In : Address) is
      function To_GetCtx is new Ada.Unchecked_Conversion (Address, GetImmediateContext_Fn);
      Ctx : aliased Address := Ctx_In;
   begin
      if Dev /= Null_Address and then G_Device = Null_Address then
         G_Device := Dev;
         declare
            O_Tex, O_DSV, O_PS, O_Smp : Address;
         begin
            if Orig_CreateTexture2D = null
              and then Hook_VTable_Slot (G_Device, 5, Hooked_CreateTexture2D'Address, O_Tex)
            then
               Orig_CreateTexture2D := To_CreateTex2D (O_Tex);
            end if;
            if Orig_CreateDSV = null
              and then Hook_VTable_Slot (G_Device, 10, Hooked_CreateDepthStencilView'Address, O_DSV)
            then
               Orig_CreateDSV := To_CreateDSV (O_DSV);
            end if;
            if Orig_CreatePixelShader = null
              and then Hook_VTable_Slot (G_Device, 15, Hooked_CreatePixelShader'Address, O_PS)
            then
               Orig_CreatePixelShader := To_CreatePS (O_PS);
            end if;
            if Orig_CreateSampler = null
              and then Hook_VTable_Slot (G_Device, 23, Hooked_CreateSamplerState'Address, O_Smp)
            then
               Orig_CreateSampler := To_CreateSampler (O_Smp);
            end if;
         end;
         Log_Line ("DX11: Hooked ID3D11Device (Tex2D/DSV/PS/Sampler)");

         if Ctx = Null_Address then
            --  ID3D11Device::GetImmediateContext is vtable slot 40 (verified in d3d11.h)
            To_GetCtx (Get_VTable_Entry (G_Device, 40)) (G_Device, Ctx'Access);
         end if;
      end if;

      if Ctx /= Null_Address and then G_Context = Null_Address then
         G_Context := Ctx;
         declare
            O_SetPS : Address;
         begin
            if Orig_PSSetShader = null
              and then Hook_VTable_Slot (G_Context, 9, Hooked_PSSetShader'Address, O_SetPS)
            then
               Orig_PSSetShader := To_PSSetShader (O_SetPS);
               Log_Line ("DX11: Hooked ID3D11DeviceContext::PSSetShader");
            end if;
         end;
      end if;
   end Attach_Device_And_Context_Hooks;

   function Hooked_CreateSwapChain
     (This         : Address;
      Device       : Address;
      Desc         : access DXGI_SWAP_CHAIN_DESC;
      OutSwapChain : access Address) return Win_HRESULT
     with Convention => Stdcall;

   function Hooked_CreateSwapChain
     (This         : Address;
      Device       : Address;
      Desc         : access DXGI_SWAP_CHAIN_DESC;
      OutSwapChain : access Address) return Win_HRESULT
   is
      Cfg : constant Mod_Config := Current_Config;
      HR  : Win_HRESULT;
   begin
      --  FATAL_FRAME_MOL creates D3D11Device before DirectInput8Create; attach
      --  device & immediate context hooks right here using the live Device ptr!
      if Device /= Null_Address then
         Attach_Device_And_Context_Hooks (Device, Null_Address);
      end if;
      if Desc /= null and then Should_Run_Native_HDR (Cfg) then
         declare
            HDR_Desc : aliased DXGI_SWAP_CHAIN_DESC := Desc.all;
         begin
            --  DXGI mandates FLIP_DISCARD (4) and BufferCount >= 2 for R16G16B16A16_FLOAT
            HDR_Desc.BufferDesc.Format := DXGI_FORMAT_R16G16B16A16_FLOAT;
            HDR_Desc.SwapEffect        := 4; --  DXGI_SWAP_EFFECT_FLIP_DISCARD
            if HDR_Desc.BufferCount < 2 then
               HDR_Desc.BufferCount := 2;
            end if;
            if Cfg.Enable_FPS_Unlock and then Cfg.Target_FPS > 60 then
               HDR_Desc.BufferDesc.RefreshRate.Numerator   := Unsigned_32 (Cfg.Target_FPS);
               HDR_Desc.BufferDesc.RefreshRate.Denominator := 1;
            end if;
            HR := Orig_CreateSwapChain (This, Device, HDR_Desc'Access, OutSwapChain);
            if HR >= 0 and then OutSwapChain /= null and then OutSwapChain.all /= Null_Address then
               declare
                  function To_QI  is new Ada.Unchecked_Conversion (Address, QueryInterface_Fn);
                  function To_CS1 is new Ada.Unchecked_Conversion (Address, SetColorSpace1_Fn);
                  SC3 : aliased Address := Null_Address;
                  HR2 : Win_HRESULT;
               begin
                  HR2 := To_QI (Get_VTable_Entry (OutSwapChain.all, 0))
                    (OutSwapChain.all, IID_IDXGISwapChain3'Address, SC3'Access);
                  if HR2 >= 0 and then SC3 /= Null_Address then
                     HR2 := To_CS1 (Get_VTable_Entry (SC3, 38))
                       (SC3, DXGI_COLOR_SPACE_RGB_FULL_G10_NONE_P709);
                     if HR2 >= 0 then
                        G_HDR_Active := True;
                        Log_Line ("DXGI: Native 16-bit scRGB HDR swapchain enabled");
                     else
                        Log_Line ("DXGI: SetColorSpace1(scRGB) rejected HR=" & Win_HRESULT'Image (HR2));
                     end if;
                     Safe_Release (SC3);
                  end if;
               end;
            else
               Log_Line ("DXGI: 16-bit HDR swapchain fallback to SDR (HR=" & Win_HRESULT'Image (HR) & ")");
               HR := Orig_CreateSwapChain (This, Device, Desc, OutSwapChain);
            end if;
         end;
      elsif Desc /= null and then Cfg.Enable_FPS_Unlock and then Cfg.Target_FPS > 60 then
         declare
            SDR_Desc : aliased DXGI_SWAP_CHAIN_DESC := Desc.all;
         begin
            SDR_Desc.BufferDesc.RefreshRate.Numerator   := Unsigned_32 (Cfg.Target_FPS);
            SDR_Desc.BufferDesc.RefreshRate.Denominator := 1;
            HR := Orig_CreateSwapChain (This, Device, SDR_Desc'Access, OutSwapChain);
            if HR < 0 then
               HR := Orig_CreateSwapChain (This, Device, Desc, OutSwapChain);
            end if;
         end;
      else
         HR := Orig_CreateSwapChain (This, Device, Desc, OutSwapChain);
      end if;

      if HR >= 0 and then OutSwapChain /= null and then OutSwapChain.all /= Null_Address then
         G_SwapChain := OutSwapChain.all;
         declare
            Orig_P, Orig_R : Address;
         begin
            if Orig_Present = null
              and then Hook_VTable_Slot (G_SwapChain, 8, Hooked_Present'Address, Orig_P)
            then
               Orig_Present := To_Present (Orig_P);
            end if;
            if Orig_ResizeBuffers = null
              and then Hook_VTable_Slot (G_SwapChain, 13, Hooked_ResizeBuffers'Address, Orig_R)
            then
               Orig_ResizeBuffers := To_Resize (Orig_R);
            end if;
         end;
      end if;

      return HR;
   end Hooked_CreateSwapChain;

   function Hooked_CreateDXGIFactory
     (RIID    : Address;
      Factory : access Address) return Win_HRESULT
     with Convention => Stdcall;

   function Hooked_CreateDXGIFactory
     (RIID    : Address;
      Factory : access Address) return Win_HRESULT
   is
      HR : constant Win_HRESULT := Orig_CreateDXGIFactory (RIID, Factory);
   begin
      if HR >= 0 and then Factory /= null and then Factory.all /= Null_Address then
         declare
            Orig_SC : Address;
         begin
            if Orig_CreateSwapChain = null
              and then Hook_VTable_Slot (Factory.all, 10, Hooked_CreateSwapChain'Address, Orig_SC)
            then
               Orig_CreateSwapChain := To_CreateSC (Orig_SC);
               Log_Line ("DXGI: Hooked IDXGIFactory::CreateSwapChain");
            end if;
         end;
      end if;
      return HR;
   end Hooked_CreateDXGIFactory;

   function Hooked_D3D11CreateDevice
     (Adapter         : Address;
      DriverType      : Unsigned_32;
      Software        : Win_HModule;
      Flags           : Unsigned_32;
      FeatureLevels   : Address;
      NumLevels       : Unsigned_32;
      SDKVersion      : Unsigned_32;
      OutDevice       : access Address;
      OutFeatureLevel : Address;
      OutContext      : access Address) return Win_HRESULT
     with Convention => Stdcall;

   function Hooked_D3D11CreateDevice
     (Adapter         : Address;
      DriverType      : Unsigned_32;
      Software        : Win_HModule;
      Flags           : Unsigned_32;
      FeatureLevels   : Address;
      NumLevels       : Unsigned_32;
      SDKVersion      : Unsigned_32;
      OutDevice       : access Address;
      OutFeatureLevel : Address;
      OutContext      : access Address) return Win_HRESULT
   is
      HR : constant Win_HRESULT :=
        Orig_D3D11CreateDevice
          (Adapter, DriverType, Software, Flags, FeatureLevels, NumLevels,
           SDKVersion, OutDevice, OutFeatureLevel, OutContext);
   begin
      if HR >= 0 and then OutDevice /= null and then OutDevice.all /= Null_Address then
         declare
            Ctx_Val : constant Address :=
              (if OutContext /= null then OutContext.all else Null_Address);
         begin
            Attach_Device_And_Context_Hooks (OutDevice.all, Ctx_Val);
         end;
      end if;

      return HR;
   end Hooked_D3D11CreateDevice;

   --  Hook shared DXGI/D3D11 COM vtables directly via a temporary dummy swapchain
   --  so we intercept the game's ALREADY-CREATED SwapChain, Device, and Context
   --  even when FATAL_FRAME_MOL initializes D3D11 before DirectInput8Create.
   procedure Install_COM_VTable_Hooks_Via_Dummy is
      function To_CreateDevSC is new Ada.Unchecked_Conversion
        (Address, D3D11CreateDeviceAndSwapChain_Fn);
      H_D3D11 : constant Win_HModule := LoadLibraryA (To_C ("d3d11.dll"));
      Fn_Addr : Address;
      Dummy_W : Win_HWND;
      Tmp_SC  : aliased Address := Null_Address;
      Tmp_Dev : aliased Address := Null_Address;
      Tmp_Ctx : aliased Address := Null_Address;
      HR      : Win_HRESULT := -1;
      Ign_B   : Win_BOOL;
      pragma Unreferenced (Ign_B);
   begin
      if H_D3D11 = Null_Module then
         return;
      end if;
      Fn_Addr := GetProcAddress (H_D3D11, To_C ("D3D11CreateDeviceAndSwapChain"));
      if Fn_Addr = Null_Address then
         return;
      end if;

      Dummy_W := CreateWindowExA
        (0, To_C ("STATIC"), To_C ("LunarDummyDX11"), 0,
         0, 0, 8, 8, 0, Null_Handle, Null_Module, Null_Address);
      if Dummy_W = 0 then
         Log_Line ("DX11: Dummy window creation failed for COM vtable hook");
         return;
      end if;

      declare
         Desc : aliased DXGI_SWAP_CHAIN_DESC :=
           (BufferDesc   => (Width            => 8,
                             Height           => 8,
                             RefreshRate      => (Numerator => 60, Denominator => 1),
                             Format           => 28, --  DXGI_FORMAT_R8G8B8A8_UNORM
                             ScanlineOrdering => 0,
                             Scaling          => 0),
            SampleDesc   => (Count => 1, Quality => 0),
            BufferUsage  => 16#20#, --  DXGI_USAGE_RENDER_TARGET_OUTPUT
            BufferCount  => 1,
            OutputWindow => Dummy_W,
            Windowed     => 1,
            SwapEffect   => 0, --  DXGI_SWAP_EFFECT_DISCARD
            Flags        => 0);
         Create_Fn : constant D3D11CreateDeviceAndSwapChain_Fn := To_CreateDevSC (Fn_Addr);
      begin
         --  Try Hardware driver (1), fallback to WARP (5)
         HR := Create_Fn
           (Null_Address, 1, Null_Module, 0, Null_Address, 0, 7,
            Desc'Access, Tmp_SC'Access, Tmp_Dev'Access, Null_Address, Tmp_Ctx'Access);
         if HR < 0 then
            HR := Create_Fn
              (Null_Address, 5, Null_Module, 0, Null_Address, 0, 7,
               Desc'Access, Tmp_SC'Access, Tmp_Dev'Access, Null_Address, Tmp_Ctx'Access);
         end if;
      end;

      if HR >= 0 and then Tmp_SC /= Null_Address and then Tmp_Dev /= Null_Address then
         declare
            O_P, O_R, O_Tex, O_DSV, O_PS, O_Smp : Address;
         begin
            if Orig_Present = null
              and then Hook_VTable_Slot (Tmp_SC, 8, Hooked_Present'Address, O_P)
            then
               Orig_Present := To_Present (O_P);
            end if;
            if Orig_ResizeBuffers = null
              and then Hook_VTable_Slot (Tmp_SC, 13, Hooked_ResizeBuffers'Address, O_R)
            then
               Orig_ResizeBuffers := To_Resize (O_R);
            end if;
            if Orig_CreateTexture2D = null
              and then Hook_VTable_Slot (Tmp_Dev, 5, Hooked_CreateTexture2D'Address, O_Tex)
            then
               Orig_CreateTexture2D := To_CreateTex2D (O_Tex);
            end if;
            if Orig_CreateDSV = null
              and then Hook_VTable_Slot (Tmp_Dev, 10, Hooked_CreateDepthStencilView'Address, O_DSV)
            then
               Orig_CreateDSV := To_CreateDSV (O_DSV);
            end if;
            if Orig_CreatePixelShader = null
              and then Hook_VTable_Slot (Tmp_Dev, 15, Hooked_CreatePixelShader'Address, O_PS)
            then
               Orig_CreatePixelShader := To_CreatePS (O_PS);
            end if;
            if Orig_CreateSampler = null
              and then Hook_VTable_Slot (Tmp_Dev, 23, Hooked_CreateSamplerState'Address, O_Smp)
            then
               Orig_CreateSampler := To_CreateSampler (O_Smp);
            end if;
            --  Note: ID3D11DeviceContext uses a per-instance heap vtable on Windows,
            --  so PSSetShader is hooked on the real live G_Context in Hooked_Present.
         end;
         Log_Line ("DX11: Armed shared COM vtable hooks (Present/Resize/Tex2D/DSV/PS/Sampler)");
      else
         Log_Line ("DX11: Dummy SwapChain creation failed (HR=" & Win_HRESULT'Image (HR) & ")");
      end if;

      Safe_Release (Tmp_Ctx);
      Safe_Release (Tmp_Dev);
      Safe_Release (Tmp_SC);
      Ign_B := DestroyWindow (Dummy_W);
   exception
      when others =>
         Safe_Release (Tmp_Ctx);
         Safe_Release (Tmp_Dev);
         Safe_Release (Tmp_SC);
         if Dummy_W /= 0 then
            Ign_B := DestroyWindow (Dummy_W);
         end if;
   end Install_COM_VTable_Hooks_Via_Dummy;

   procedure Install_DX11_Hooks is
      Orig_F, Orig_D : Address;
   begin
      if Hook_IAT_By_Name
        ("dxgi.dll", "CreateDXGIFactory", Hooked_CreateDXGIFactory'Address, Orig_F)
      then
         Orig_CreateDXGIFactory := To_CreateFactory (Orig_F);
         Log_Line ("DXGI IAT hook installed on dxgi.dll!CreateDXGIFactory");
      end if;

      if Hook_IAT_By_Name
        ("d3d11.dll", "D3D11CreateDevice", Hooked_D3D11CreateDevice'Address, Orig_D)
      then
         Orig_D3D11CreateDevice := To_CreateDevice (Orig_D);
         Log_Line ("DX11 IAT hook installed on d3d11.dll!D3D11CreateDevice");
      end if;

      Install_COM_VTable_Hooks_Via_Dummy;
   end Install_DX11_Hooks;

end Lunar_DX11_Hook;
