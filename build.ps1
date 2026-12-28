param(
    [switch]$Prove,
    [switch]$Test,
    [switch]$PrivacyCheck
)

$ErrorActionPreference = 'Stop'

# Discover local toolchain dynamically (never hardcode user-specific paths)
function Add-ToolDirToPath {
    param([string]$Pattern)
    $cacheRoot = Join-Path $env:LOCALAPPDATA 'alire\cache'
    foreach ($sub in @('toolchains', 'releases')) {
        $dir = Join-Path $cacheRoot $sub
        if (Test-Path $dir) {
            $match = Get-ChildItem $dir -Directory -Filter $Pattern -ErrorAction SilentlyContinue |
                Sort-Object FullName -Descending | Select-Object -First 1
            if ($match) {
                $binDir = Join-Path $match.FullName 'bin'
                if (Test-Path $binDir) {
                    $env:PATH = "$binDir;$env:PATH"
                    return
                }
            }
        }
    }
}

if (-not (Get-Command gnat -ErrorAction SilentlyContinue)) {
    Add-ToolDirToPath 'gnat_native_*'
}
if (-not (Get-Command gprbuild -ErrorAction SilentlyContinue)) {
    Add-ToolDirToPath 'gprbuild_*'
}
if ($Prove -and -not (Get-Command gnatprove -ErrorAction SilentlyContinue)) {
    Add-ToolDirToPath 'gnatprove_*'
}

Write-Host "=== 1. Building Core ==="
gprbuild -P lunar_core.gpr -p
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

Write-Host "=== 2. Building x64 Hook DLL (dinput8.dll) ==="
gprbuild -P lunar_hook.gpr -p
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
Copy-Item 'bin\liblunar_dinput8.dll' 'bin\dinput8.dll' -Force

Write-Host "=== 3. Building Asset CLI (lunar_ktgl.exe) ==="
gprbuild -P lunar_ktgl.gpr -p
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

Write-Host "=== 4. Building Win32 Mod Manager GUI (lunar_manager.exe) ==="
gprbuild -P lunar_manager.gpr -p
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

# Strip local symbol/debug metadata and zero .GPR.linker_options in-place
# (never use objcopy --remove-section on a middle PE section, which shifts RVAs)
$stripCmd = Get-Command strip -ErrorAction SilentlyContinue
if ($stripCmd) {
    Write-Host "=== Stripping release binaries ==="
    foreach ($f in @('bin\dinput8.dll', 'bin\lunar_ktgl.exe', 'bin\lunar_manager.exe')) {
        if (Test-Path $f) {
            & $stripCmd.Source --strip-all $f
            if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
        }
    }
}

if (Test-Path 'bin\dinput8.dll') {
    $dllPath = (Resolve-Path 'bin\dinput8.dll').Path
    $bytes = [System.IO.File]::ReadAllBytes($dllPath)
    $peOff = [BitConverter]::ToInt32($bytes, 0x3C)
    $nSec  = [BitConverter]::ToUInt16($bytes, $peOff + 6)
    $optSz = [BitConverter]::ToUInt16($bytes, $peOff + 20)
    $secOff = $peOff + 24 + $optSz
    for ($i = 0; $i -lt $nSec; $i++) {
        $o = $secOff + $i * 40
        $rawSz  = [BitConverter]::ToUInt32($bytes, $o + 16)
        $rawPtr = [BitConverter]::ToUInt32($bytes, $o + 20)
        if ($rawSz -gt 0 -and $rawPtr + $rawSz -le $bytes.Length) {
            $slice = [System.Text.Encoding]::ASCII.GetString($bytes, $rawPtr, [Math]::Min($rawSz, 512))
            if ($slice -match '-L[A-Za-z]:[\\/]' -or $slice -match 'adalib') {
                [Array]::Clear($bytes, $rawPtr, $rawSz)
                Write-Host "Zeroed linker-options metadata section ($rawSz bytes) in bin\dinput8.dll"
            }
        }
    }
    [System.IO.File]::WriteAllBytes($dllPath, $bytes)
}

if ($Test) {
    Write-Host "=== 5. Building & Executing Contract Tests ==="
    gprbuild -P lunar_tests.gpr -p
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    & .\bin\run_tests.exe
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
}

if ($Prove) {
    Write-Host "=== 6. Running Formal Verification ==="
    gnatprove -P lunar_core.gpr --mode=prove --level=1 -j0 --timeout=5 --checks-as-errors=on
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
}

if ($PrivacyCheck) {
    Write-Host "=== 7. Auditing Distributable Binaries for Private Paths & Language Strings ==="
    $userName = [Regex]::Escape($env:USERNAME)
    $patterns = @(
        "(?i)users[\\/]$userName",
        "(?i)appdata[\\/]local",
        "(?i)alire[\\/]cache",
        "(?i)[a-z]:[\\/]projects[\\/]",
        "(?i)(Ada Mod|Ada dinput8|Pure-Ada|Ada Binaural|Ada KTGL|SPARK Q24)"
    )
    $leaks = 0
    foreach ($f in @('bin\dinput8.dll', 'bin\lunar_ktgl.exe', 'bin\lunar_manager.exe')) {
        $bytes = [System.IO.File]::ReadAllBytes((Resolve-Path $f))
        $ascii = [System.Text.Encoding]::ASCII.GetString($bytes)
        foreach ($rx in $patterns) {
            if ([Regex]::IsMatch($ascii, $rx)) {
                Write-Warning "PRIVACY LEAK in $f matching $rx"
                $leaks++
            }
        }
    }
    if ($leaks -gt 0) {
        Write-Error "Privacy audit failed with $leaks finding(s)."
        exit 1
    }
    Write-Host "[PRIVACY AUDIT PASS] Zero user paths or UI language strings in distributable binaries."
}

Write-Host "=== Build Complete ==="
Get-ChildItem bin -Include 'dinput8.dll','lunar_ktgl.exe','lunar_manager.exe' -Recurse |
    Select-Object Name, Length | Format-Table -AutoSize
