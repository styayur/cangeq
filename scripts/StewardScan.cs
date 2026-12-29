// Streaming Windows metadata walker. No file data, following links or automatic cleanup.
using System;
using System.IO;
using System.Text;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Collections;
using System.Collections.Generic;
using Microsoft.Win32.SafeHandles;

namespace Cangeq {
    public sealed class CapacityRow {
        public string Path, Category, Task, Status = "Observed";
        public long Files, LogicalBytes, AllocatedBytes, SingleLinkBytes, SharedLinks, SparseOrCompressed;
    }
    public sealed class CapacityScan {
        const uint Excluded = 0x441400; // reparse, offline, recall on open/access
        const uint Directory = 16;
        const uint Flags = 0x02300000; // BACKUP_SEMANTICS, OPEN_REPARSE_POINT, OPEN_NO_RECALL
        [StructLayout(LayoutKind.Sequential, CharSet=CharSet.Unicode)]
        struct Entry {
            public uint Attr;
            public System.Runtime.InteropServices.ComTypes.FILETIME Creation, Access, Write;
            public uint SizeHigh, SizeLow, Reserved1, Reserved2;
            [MarshalAs(UnmanagedType.ByValTStr,SizeConst=260)] public string Name;
            [MarshalAs(UnmanagedType.ByValTStr,SizeConst=14)] public string Short;
        }
        [StructLayout(LayoutKind.Sequential)]
        struct FileInfo {
            public uint Attr;
            public System.Runtime.InteropServices.ComTypes.FILETIME Creation, Access, Write;
            public uint Serial, High, Low, Links, IdHigh, IdLow;
        }
        [StructLayout(LayoutKind.Sequential)]
        struct StandardInfo {
            public long Allocation, Length;
            public uint Links;
            public byte DeletePending, IsDirectory;
        }
        [DllImport("kernel32.dll", CharSet=CharSet.Unicode, SetLastError=true)]
        static extern SafeFileHandle CreateFile(string path, uint access, uint share, IntPtr sa, uint mode, uint flags, IntPtr template);
        [DllImport("kernel32.dll", CharSet=CharSet.Unicode, SetLastError=true)]
        static extern IntPtr FindFirstFileEx(string path, int level, out Entry data, int operation, IntPtr filter, uint flags);
        [DllImport("kernel32.dll", CharSet=CharSet.Unicode, SetLastError=true)]
        static extern bool FindNextFile(IntPtr search, out Entry data);
        [DllImport("kernel32.dll")] static extern bool FindClose(IntPtr search);
        [DllImport("kernel32.dll", SetLastError=true)]
        static extern bool GetFileInformationByHandle(SafeFileHandle h, out FileInfo info);
        [DllImport("kernel32.dll", SetLastError=true)]
        static extern bool GetFileInformationByHandleEx(SafeFileHandle h, int kind, out StandardInfo info, int bytes);
        [DllImport("kernel32.dll", CharSet=CharSet.Unicode)]
        static extern bool GetVolumeNameForVolumeMountPoint(string mount, StringBuilder volume, int count);
        [DllImport("kernel32.dll", CharSet=CharSet.Unicode, SetLastError=true)]
        static extern uint GetCompressedFileSize(string path,out uint high);

        readonly Dictionary<string,CapacityRow> rows = new Dictionary<string,CapacityRow>(StringComparer.OrdinalIgnoreCase);
        readonly HashSet<string> links = new HashSet<string>();
        readonly Stopwatch timer = new Stopwatch();
        string cancel, volumeId;
        Hashtable progress, tasks;
        int maxDepth, maxSeconds, maxEntries;
        public readonly List<string> Gaps = new List<string>();
        public readonly List<string> VolumeIds = new List<string>();
        public int Entries, Skipped, SharedLinks;
        public long ElapsedMs;
        public string StopReason, LastDirectory;
        public CapacityRow[] Rows {
            get { var array = new CapacityRow[rows.Count]; rows.Values.CopyTo(array,0); return array; }
        }
        void Gap(string path, string reason) {
            Skipped++;
            if(Gaps.Count<100) Gaps.Add(reason+" | "+path);
        }
        void LastError(string path) {
            int code=Marshal.GetLastWin32Error();
            Gap(path, code==5 ? "Denied" : code==2 || code==3 ? "Missing" : "Win32 "+code);
        }
        bool Stop() {
            if(StopReason!=null) return true;
            if(Entries>=maxEntries) StopReason="MaxEntries";
            else if(timer.ElapsedMilliseconds>=1000L*maxSeconds) StopReason="Timeout";
            else if(progress!=null && Object.Equals(progress["Cancel"],true)) StopReason="Cancelled";
            else if((Entries & 31)==0 && !String.IsNullOrEmpty(cancel) && File.Exists(cancel)) StopReason="Cancelled";
            if(progress!=null && (Entries & 31)==0) progress["Count"]=Entries;
            return StopReason!=null;
        }
        static string Category(string name, string inherited) {
            switch(name.ToLowerInvariant()) {
                case "projects": case "work": case "github": case "repos": return "Project";
                case "worktrees": case ".codex": case ".qoder": case "worktree": return "Agent";
                case "visualizations": case "renders": case "figures": return "Visualization";
                case "tmp": case "temp": case "staging": case "scratch": return "Staging";
                case "runtimes": case "runtime": case "jdk": case "interpreters": return "Runtime";
                case ".cache": case "cache": case ".venv": case "node_modules": case ".nuget": return "Dependencies";
                case "out": case "dist": case "target": case "obj": case "build": return "Build";
                case "desktop": case "downloads": case "documents": case "pictures": case "personal": return "Personal";
                default: return inherited;
            }
        }
        CapacityRow Row(string path, string category, string task) {
            string key=path+"|"+category+"|"+task;
            CapacityRow row;
            if(rows.TryGetValue(key,out row)) return row;
            if(rows.Count>=1024) {
                key="overflow";
                if(rows.TryGetValue(key,out row)) return row;
                Gap(path,"BreakdownLimit");
                path="(other)"; category="Unknown"; task="";
            }
            row=new CapacityRow { Path=path, Category=category, Task=task };
            rows.Add(key,row);
            return row;
        }
        static SafeFileHandle Open(string path) {
            return CreateFile(@"\\?\"+path,128,1,IntPtr.Zero,3,Flags,IntPtr.Zero);
        }
        // The caller validates the full ancestor chain first.
        public static bool HasSingleLink(string path) {
            if(String.IsNullOrEmpty(path) || path.Length<4 || path[1]!=':' || path[2]!='\\' ||
                Char.ToUpperInvariant(path[0])<'A' || Char.ToUpperInvariant(path[0])>'Z') return false;
            using(var file=Open(path)) {
                FileInfo info;
                return !file.IsInvalid && GetFileInformationByHandle(file,out info) &&
                    (info.Attr & (Excluded|Directory))==0 && (info.IdHigh!=0 || info.IdLow!=0) && info.Links==1;
            }
        }
        void CountFile(string path, CapacityRow row) {
            using(var file=Open(path)) {
                FileInfo info;
                StandardInfo sizes;
                if(file.IsInvalid || !GetFileInformationByHandle(file,out info) ||
                    !GetFileInformationByHandleEx(file,1,out sizes,24)) {
                    LastError(path); row.Status="Partial"; return;
                }
                if((info.Attr & (Excluded|Directory))!=0 || sizes.DeletePending!=0 || sizes.Allocation<0 ||
                    sizes.Length<0 || info.Links!=sizes.Links || info.Links==0) {
                    Gap(path,"Unstable"); row.Status="Partial"; return;
                }
                if((info.Attr & (0x200|0x800))!=0) {
                    uint high,low=GetCompressedFileSize(@"\\?\"+path,out high);
                    if(low==UInt32.MaxValue && Marshal.GetLastWin32Error()!=0) {
                        LastError(path); row.Status="Partial"; return;
                    }
                    sizes.Allocation=((long)high<<32)|low;
                    row.SparseOrCompressed++;
                }
                if(info.Links>1) {
                    row.SharedLinks++; SharedLinks++;
                    if(links.Count>=65536 || volumeId==null || (info.IdLow==0 && info.IdHigh==0)) {
                        Gap(path,"UnconfirmedLink"); row.Status="Partial"; return;
                    }
                    if(!links.Add(volumeId+":"+info.Serial+":"+info.IdHigh+":"+info.IdLow)) return;
                }
                checked {
                    row.Files++; row.LogicalBytes+=sizes.Length;
                    row.AllocatedBytes+=sizes.Allocation;
                    if(info.Links==1) row.SingleLinkBytes+=sizes.Allocation;
                }
            }
        }
        void Walk(string path,int depth,string bucket,string category,string task) {
            if(Stop()) return;
            if(depth>maxDepth) {Gap(path,"MaxDepth");return;}
            if(tasks!=null && tasks.ContainsKey(path)) { task=(string)tasks[path]; bucket=path; }
            LastDirectory=path;
            using(var dir=Open(path)) {
                FileInfo info;
                if(dir.IsInvalid || !GetFileInformationByHandle(dir,out info)) {LastError(path);return;}
                if((info.Attr & (Excluded|Directory))!=Directory) {Gap(path,"Redirected");return;}
                Entry data;
                var find=FindFirstFileEx(@"\\?\"+path+@"\*",1,out data,0,IntPtr.Zero,0);
                if(find==new IntPtr(-1)) {
                    if(Marshal.GetLastWin32Error()!=2) LastError(path);
                    return;
                }
                try {
                    do {
                        string name=data.Name;
                        if(name=="." || name=="..") continue;
                        if(Stop()) return;
                        Entries++;
                        string child=path+@"\"+name;
                        if((data.Attr & Excluded)!=0) {Gap(child,"LinkOrCloud");continue;}
                        if((data.Attr & Directory)!=0) {
                            if(name.Equals("sessions",StringComparison.OrdinalIgnoreCase) || name.Equals("archived_sessions",StringComparison.OrdinalIgnoreCase)) {
                                Gap(child,"Sessions");continue;
                            }
                            Walk(child,depth+1,depth==0?child:bucket,Category(name,category),task);
                        } else CountFile(child,Row(bucket,category,task));
                    } while(FindNextFile(find,out data));
                    if(Marshal.GetLastWin32Error()!=18) LastError(path);
                } finally { FindClose(find); }
            }
        }
        public void Run(string[] roots, Hashtable taskMap, int depth, int entries, int seconds, string cancelPath, Hashtable monitor) {
            tasks=taskMap; maxDepth=depth; maxEntries=entries; maxSeconds=seconds; cancel=cancelPath; progress=monitor;
            timer.Start();
            foreach(string path in roots) {
                if(Stop()) break;
                var volume=new StringBuilder(128);
                volumeId=GetVolumeNameForVolumeMountPoint(path.Substring(0,3),volume,128) ? volume.ToString() : null;
                if(volumeId==null) Gap(path,"UnknownVolume");
                VolumeIds.Add(volumeId);
                // Pin parent directories for the scan and refuse swapped links.
                var held=new List<SafeFileHandle>();
                try {
                    string current=path.Substring(0,2);
                    bool safe=true;
                    foreach(string part in path.Substring(3).Split('\\')) {
                        current+="\\"+part;
                        if(current==path) break;
                        var ancestor=Open(current);
                        held.Add(ancestor);
                        FileInfo info;
                        if(ancestor.IsInvalid || !GetFileInformationByHandle(ancestor,out info) ||
                            (info.Attr & (Excluded|Directory))!=Directory) {
                            Gap(current,"UnconfirmedAncestor"); safe=false;break;
                        }
                    }
                    if(safe) Walk(path,0,path,Category(Path.GetFileName(path),"Unknown"),"");
                    volume.Clear();
                    if(!GetVolumeNameForVolumeMountPoint(path.Substring(0,3),volume,128) || volumeId!=volume.ToString())
                        Gap(path,"VolumeChanged");
                } finally {
                    foreach(var handle in held) handle.Dispose();
                }
            }
            timer.Stop(); ElapsedMs=timer.ElapsedMilliseconds;
            if(progress!=null) progress["Count"]=Entries;
        }
    }
}
