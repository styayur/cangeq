# Optional process-local confinement. Never learn new roots from imported data.
function Get-CangeqVolumeProof([string]$Letter) {
    if ($Letter -notmatch '\A[A-Z]\z') { throw 'Invalid drive.' }
    if (!('Cangeq.LocalMount' -as [type])) {
        Add-Type -TypeDefinition @"
using System;
using System.Text;
using System.Runtime.InteropServices;
using Microsoft.Win32.SafeHandles;
namespace Cangeq {
 public static class LocalMount {
    [DllImport("kernel32.dll",CharSet=CharSet.Unicode)]
    static extern bool GetVolumeNameForVolumeMountPoint(string root, StringBuilder name,int length);
    [DllImport("kernel32.dll",CharSet=CharSet.Unicode)]
    static extern uint QueryDosDevice(string name, StringBuilder target,int length);
    [DllImport("kernel32.dll",CharSet=CharSet.Unicode)]
    static extern SafeFileHandle CreateFile(string p,uint access,uint sharing,IntPtr sec,uint mode,uint flags,IntPtr tpl);
    [DllImport("kernel32.dll")]
    static extern bool DeviceIoControl(SafeFileHandle f,uint code,byte[] input,int n,byte[] output,int m,out int read,IntPtr overlapped);
    public static string[] Identity(string letter) {
        var target=new StringBuilder(512);
        var name=new StringBuilder(128);
        if(QueryDosDevice(letter+":",target,512)==0 ||
           !System.Text.RegularExpressions.Regex.IsMatch(target.ToString(),@"^\\Device\\HarddiskVolume\d+$") ||
           !GetVolumeNameForVolumeMountPoint(letter+@":\",name,128))
           throw new InvalidOperationException("Not a directly mounted local volume.");
        using(var f=CreateFile(name.ToString().TrimEnd('\\'),0,7,IntPtr.Zero,3,0,IntPtr.Zero)) {
            byte[] data=new byte[4096]; int n;
            if(f.IsInvalid || !DeviceIoControl(f,0x560000,null,0,data,data.Length,out n,IntPtr.Zero) ||
               n<32 || BitConverter.ToUInt32(data,0)!=1) throw new InvalidOperationException("Ambiguous disk mapping.");
            string number=BitConverter.ToUInt32(data,8).ToString();
            string start=BitConverter.ToInt64(data,16).ToString();
            string serial="";
            if(DeviceIoControl(f,0x2D1400,new byte[12],12,data,data.Length,out n,IntPtr.Zero) && n>=36) {
                int offset=BitConverter.ToInt32(data,24);
                if(offset>=36 && offset<n) serial=Encoding.ASCII.GetString(data,offset,n-offset).Split('\0')[0].Trim();
            }
            return new string[]{name.ToString(),number,start,serial};
        }
    }
 }
}
"@
    }
    $proof=[Cangeq.LocalMount]::Identity($Letter.ToUpperInvariant())
    $sha=[Security.Cryptography.SHA256]::Create()
    try {
        $id=[BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes(($proof -join '|')))).Replace('-','')
        $diskId=if ($proof[3]) { [BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($proof[3]))).Replace('-','') }
        [pscustomobject]@{ Binding=$id; CurrentDisk=$proof[1]; Device=$diskId }
    } finally { $sha.Dispose() }
}

function Get-CangeqAccessMap {
    $map=@{}
    if ($null -ne [Environment]::GetEnvironmentVariable('CANGEQ_ACCESS_BINDINGS')) {
        foreach ($pair in $env:CANGEQ_ACCESS_BINDINGS.Split(';')) {
            if ($pair -notmatch '\A([A-Z])=([0-9a-f]{64})\z' -or $map.ContainsKey($Matches[1]) -or $map.Values -contains $Matches[2]) {
                throw 'Invalid or ambiguous private volume bindings.'
            }
            $map[$Matches[1]]=$Matches[2]
        }
    }
    $map
}

function Assert-CangeqAccess([string]$Path) {
    if ($Path -notmatch '\A([A-Z]):[\\/]') { throw 'Expected a local drive.' }
    $letter=$Matches[1]
    $map=Get-CangeqAccessMap
    if ($map.Count) {
        if (!$map.ContainsKey($letter)) { throw 'Drive outside private scope.' }
        $live=Get-CangeqVolumeProof $letter
        if (!$live.Device -or $live.Binding -ne $map[$letter]) { throw 'Volume binding changed or device identity unavailable.' }
    }
}

function Get-CangeqRoots {
    $map=Get-CangeqAccessMap
    if ($map.Count) {
        foreach ($letter in $map.Keys) {
            $root=$letter+':\'
            Assert-CangeqAccess $root
            $root
        }
    } else { [Environment]::GetLogicalDrives() }
}
