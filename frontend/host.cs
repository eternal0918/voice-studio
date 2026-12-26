// WinForms only provides the HWND, Win32 chrome and native file pickers.
// Flutter paints the entire client area via the bundled Windows embedding ABI.
using System;
using System.IO;
using System.Text;
using System.Diagnostics;
using System.Drawing;
using System.Windows.Forms;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Threading;
using System.Threading.Tasks;
sealed class VoiceStudio : Form {
    const string lib = "flutter_windows.dll";
    [StructLayout(LayoutKind.Sequential, CharSet=CharSet.Unicode)]
    struct EngineProps {
        public string assets, icu, aot;
        public IntPtr entry;
        public int argc;
        public IntPtr argv;
    }
    [DllImport(lib)] static extern IntPtr FlutterDesktopEngineCreate(ref EngineProps p);
    [DllImport(lib)] static extern IntPtr FlutterDesktopViewControllerCreate(int w,int h,IntPtr engine);
    [DllImport(lib)] static extern IntPtr FlutterDesktopViewControllerGetView(IntPtr c);
    [DllImport(lib)] static extern IntPtr FlutterDesktopViewGetHWND(IntPtr v);
    [DllImport(lib)] static extern void FlutterDesktopViewControllerDestroy(IntPtr c);
    [DllImport(lib)] static extern void FlutterDesktopViewControllerForceRedraw(IntPtr c);
    [DllImport(lib)] [return: MarshalAs(UnmanagedType.I1)]
    static extern bool FlutterDesktopViewControllerHandleTopLevelWindowProc(IntPtr c, IntPtr hwnd,uint msg,IntPtr w, IntPtr l, out IntPtr result);
    [DllImport("user32",SetLastError=true)] static extern IntPtr SetParent(IntPtr child,IntPtr parent);
    [DllImport("user32")] static extern IntPtr GetParent(IntPtr child);
    [DllImport("user32",EntryPoint="SetFocus")] static extern IntPtr FocusChild(IntPtr child);
    [DllImport("user32",SetLastError=true)] static extern bool MoveWindow(IntPtr h,int x,int y,int w,int height,bool paint);
    [DllImport("user32")] static extern bool SetProcessDpiAwarenessContext(IntPtr ctx);
    [DllImport("user32")] static extern uint GetDpiForWindow(IntPtr h);
    [DllImport("dwmapi")] static extern int DwmExtendFrameIntoClientArea(IntPtr h, ref Margins margins);
    [StructLayout(LayoutKind.Sequential)] struct Margins { public int left,right,top,bottom; }
    static string dir=AppDomain.CurrentDomain.BaseDirectory;
    static string root=Path.GetFullPath(Path.Combine(dir,".."));
    static readonly string defaultHome=Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),"VoiceStudio");
    static readonly string home=Environment.GetEnvironmentVariable("VS_HOME")??defaultHome;
    // Isolated test libraries must not contend with the open desktop library.
    static string GateName(){
        const string gate="Local\\VoiceStudio_Desktop_01";
        string path=Path.GetFullPath(home).TrimEnd('\\');
        if(String.Equals(path,defaultHome,StringComparison.OrdinalIgnoreCase))return gate;
        using(var sha=SHA256.Create())
            return gate+"_"+BitConverter.ToString(sha.ComputeHash(Encoding.UTF8.GetBytes(path.ToUpperInvariant())));
    }
    static Process service;
    IntPtr controller,child;
    Frame edge;
    void LayoutFlutterView(){
        var size=ClientSize;
        if(child==IntPtr.Zero || WindowState==FormWindowState.Minimized || size.Width<=0 || size.Height<=0)return;
        if(!MoveWindow(child,0,0,size.Width,size.Height,true))
            throw new System.ComponentModel.Win32Exception(Marshal.GetLastWin32Error());
    }
    const int WM_NCHITTEST=0x84, WM_NCLBUTTONDOWN=0xa1, WM_NCLBUTTONDBLCLK=0xa3;
    const int WM_MOUSEMOVE=0x200, WM_LBUTTONUP=0x202, WM_NCLBUTTONUP=0xa2;
    const int WM_CANCELMODE=0x1f, WM_CAPTURECHANGED=0x215;
    const int HTCAPTION=2, HTTRANSPARENT=-1;
    int menuLeft,menuRight,dragRight,captionHeight;
    Point dragAnchor;
    bool captionDown;
    static Point ScreenPoint(IntPtr packed){
        long bits=packed.ToInt64();
        return new Point((short)bits,(short)(bits>>16));
    }
    int Hit(IntPtr packed){
        Point p=PointToClient(ScreenPoint(packed));
        if(!ClientRectangle.Contains(p))return 0;
        if(WindowState!=FormWindowState.Maximized){
            int border=(int)Math.Round(5*GetDpiForWindow(Handle)/96.0);
            bool l=p.X<border,r=p.X>=Width-border,t=p.Y<border,b=p.Y>=Height-border;
            int edge=t?(l?13:r?14:12):b?(l?16:r?17:15):l?10:r?11:0;
            if(edge!=0)return edge;
        }
        return p.Y<captionHeight && (p.X<menuLeft || (p.X>=menuRight && p.X<dragRight)) ? HTCAPTION : 0;
    }
    void ToggleMaximize(){
        if(WindowState==FormWindowState.Maximized){
            WindowState=FormWindowState.Normal;
        }else{
            MaximizedBounds=Screen.FromControl(this).WorkingArea;
            WindowState=FormWindowState.Maximized;
        }
    }
    void EndDrag(){
        captionDown=false;
        if(Capture)Capture=false;
    }
    void DragTo(Point cursor){
        if(WindowState==FormWindowState.Maximized){
            var delta=SystemInformation.DragSize;
            Point local=PointToClient(cursor);
            if(Math.Abs(local.X-dragAnchor.X)<delta.Width &&
               Math.Abs(local.Y-dragAnchor.Y)<delta.Height)return;
            double ratio=dragAnchor.X/(double)ClientSize.Width;
            WindowState=FormWindowState.Normal;
            dragAnchor.X=(int)(ClientSize.Width*ratio);
        }
        var next=new Point(cursor.X-dragAnchor.X,cursor.Y-dragAnchor.Y);
        if(next!=Location)Location=next;
    }
    class Frame:NativeWindow {
        VoiceStudio form;
        public Frame(VoiceStudio f){form=f;AssignHandle(f.child);}
        protected override void WndProc(ref Message m) {
            // Let Windows send non-client mouse events to the owning form.
            if(m.Msg==WM_NCHITTEST && form.Hit(m.LParam)!=0){m.Result=new IntPtr(HTTRANSPARENT);return;}
            base.WndProc(ref m);
        }
    }
    static void PublishFonts(){
        // Publish names only. Flutter loads outlines from Windows as needed.
        try{
            using(var fonts=new System.Drawing.Text.InstalledFontCollection()){
                var names=new StringBuilder();
                foreach(var family in fonts.Families){
                    using(family){
                        string key=family.GetName(1033), label=family.GetName(2052);
                        if(key.StartsWith("@") || key.IndexOfAny(new[]{'\n','\r','\t'})>=0 ||
                           label.IndexOfAny(new[]{'\n','\r','\t'})>=0)continue;
                        if(names.Length+key.Length+label.Length+2>32000)break;
                        names.Append(key).Append('\t').Append(label).Append('\n');
                    }
                }
                Environment.SetEnvironmentVariable("VS_FONT_FAMILIES",names.ToString());
            }
        }catch(ArgumentException){}catch(ExternalException){}
    }
    protected override void WndProc(ref Message m) {
        if(m.Msg==0x8002){
            // Physical pixel bounds measured by Flutter after layout.
            menuLeft=(int)(m.WParam.ToInt64()&0xffff);
            menuRight=(int)((m.WParam.ToInt64()>>16)&0xffff);
            dragRight=(int)(m.LParam.ToInt64()&0xffff);
            captionHeight=(int)((m.LParam.ToInt64()>>16)&0xffff);
            return;
        }
        if(m.Msg==WM_NCHITTEST){
            int hit=Hit(m.LParam);
            if(hit!=0){m.Result=new IntPtr(hit);return;}
        }
        if(m.Msg==WM_NCLBUTTONDBLCLK && m.WParam.ToInt32()==HTCAPTION){
            EndDrag();
            ToggleMaximize();
            return;
        }
        if(m.Msg==WM_NCLBUTTONDOWN && m.WParam.ToInt32()==HTCAPTION){
            // Capture on the HWND's own thread. WM_MOUSEMOVE coordinates
            // stay relative to this form even when the mouse leaves it.
            dragAnchor=PointToClient(ScreenPoint(m.LParam));
            Capture=true;
            captionDown=Capture;
            return;
        }
        if(captionDown){
            if(m.Msg==WM_MOUSEMOVE){
                if((m.WParam.ToInt64()&1)==0)EndDrag();
                else DragTo(PointToScreen(ScreenPoint(m.LParam)));
                return;
            }
            if(m.Msg==WM_LBUTTONUP || m.Msg==WM_NCLBUTTONUP || m.Msg==WM_CANCELMODE)EndDrag();
            if(m.Msg==WM_CAPTURECHANGED)captionDown=false;
        }
        if(m.Msg==0x8001) {
            if(m.WParam.ToInt32()==1) WindowState=FormWindowState.Minimized;
            if(m.WParam.ToInt32()==2)ToggleMaximize();
            if(m.WParam.ToInt32()==3)Close();
            return;
        }
        IntPtr res;
        if(controller!=IntPtr.Zero && FlutterDesktopViewControllerHandleTopLevelWindowProc(controller,m.HWnd,(uint)m.Msg,m.WParam,m.LParam,out res)){m.Result=res;return;}
        base.WndProc(ref m);
    }
    VoiceStudio() {
        Text="VoiceStudio";
        Environment.SetEnvironmentVariable("VS_EXE",Application.ExecutablePath);
        FormBorderStyle=FormBorderStyle.None;
        var appearancePath=Path.Combine(home,"appearance.txt");
        Environment.SetEnvironmentVariable("VS_APPEARANCE_FILE",appearancePath);
        PublishFonts();
        // Match the host to the first frame while Flutter decodes the icon sheet.
        BackColor=Color.White;
        try{
            string mode="system";
            if(File.Exists(appearancePath)){
                using(var saved=File.OpenText(appearancePath))mode=(saved.ReadLine()??"").Trim();
            }
            if(mode=="dark" || (mode!="light" && Object.Equals(0,Microsoft.Win32.Registry.GetValue(
                @"HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize",
                "AppsUseLightTheme",1))))BackColor=Color.FromArgb(21,25,31);
        }catch(IOException){}catch(UnauthorizedAccessException){}catch(System.Security.SecurityException){}
        AllowDrop=true;
        DragEnter+=delegate(object sender,DragEventArgs e){e.Effect=e.Data.GetDataPresent(DataFormats.FileDrop)?DragDropEffects.Copy:DragDropEffects.None;};
        DragDrop+=delegate(object sender,DragEventArgs e){
            var files=e.Data.GetData(DataFormats.FileDrop) as string[];
            if(files!=null&&!service.HasExited)service.StandardInput.WriteLine("files:"+Convert.ToBase64String(Encoding.UTF8.GetBytes(String.Join("\n",files))));
        };
        StartPosition=FormStartPosition.CenterScreen;
        var bounds=Screen.PrimaryScreen.WorkingArea;
        float scale=GetDpiForWindow(Handle)/96f;
        MinimumSize=new Size(Math.Min(bounds.Width,(int)(960*scale)),Math.Min(bounds.Height,(int)(600*scale)));
        bool compact=Environment.GetEnvironmentVariable("VS_COMPACT_TEST")=="1";
        Size=new Size(Math.Min(bounds.Width,(int)((compact?960:1280)*scale)),Math.Min(bounds.Height,(int)((compact?600:800)*scale)));
        Location=new Point(bounds.Left+(bounds.Width-Width)/2,bounds.Top+(bounds.Height-Height)/2);
        var m=new Margins{left=1,right=1,top=1,bottom=1};DwmExtendFrameIntoClientArea(Handle,ref m);
        Environment.SetEnvironmentVariable("VS_HANDLE",Handle.ToInt64().ToString());
        var props=new EngineProps{assets=Path.Combine(dir,"flutter_assets"),icu=Path.Combine(dir,"icudtl.dat"),aot=Path.Combine(dir,"app.so")};
        IntPtr engine=FlutterDesktopEngineCreate(ref props);
        if(engine==IntPtr.Zero)throw new Exception("Flutter 初始化失败");
        controller=FlutterDesktopViewControllerCreate(ClientSize.Width,ClientSize.Height,engine);
        if(controller==IntPtr.Zero)throw new Exception("窗口创建失败");
        child=FlutterDesktopViewGetHWND(FlutterDesktopViewControllerGetView(controller));
        if(child==IntPtr.Zero)throw new Exception("未能获取 Flutter 视图");
        SetParent(child,Handle);
        int error=Marshal.GetLastWin32Error();
        if(GetParent(child)!=Handle)throw new System.ComponentModel.Win32Exception(error,"无法将 Flutter 视图附加到主窗口");
        // Reparenting preserves the engine's off-screen position. The form
        // already has its final size, so a Resize event may never arrive.
        LayoutFlutterView();
        edge=new Frame(this);
        Resize+=delegate{LayoutFlutterView();};
        Activated+=delegate{FocusChild(child);};
        Shown+=delegate{FlutterDesktopViewControllerForceRedraw(controller);};
        FormClosed+=delegate{edge.ReleaseHandle();child=IntPtr.Zero;var c=controller;controller=IntPtr.Zero;FlutterDesktopViewControllerDestroy(c);};
    }
    static void Picker(string mode){
        Console.SetOut(new StreamWriter(Console.OpenStandardOutput(),new UTF8Encoding(false)){AutoFlush=true});
        if(mode=="--pick"){
            using(var dlg=new OpenFileDialog{Filter="音频文件|*.wav;*.m4a;*.mp3;*.flac;*.aac;*.ogg",Multiselect=true})
                if(dlg.ShowDialog()==DialogResult.OK)foreach(var s in dlg.FileNames)Console.WriteLine(s);
        } else using(var dlg=new FolderBrowserDialog())
            if(dlg.ShowDialog()==DialogResult.OK)Console.WriteLine(dlg.SelectedPath);
    }
    static void StartServer(){
        byte[] bytes=new byte[32];
        using(var rng=RandomNumberGenerator.Create())rng.GetBytes(bytes);
        string token=Convert.ToBase64String(bytes);
        var psi=new ProcessStartInfo(Path.Combine(root,@"runtimes\py\Scripts\python.exe"),@"-u backend\server.py"){
            WorkingDirectory=root,CreateNoWindow=true,UseShellExecute=false,
            RedirectStandardInput=true,RedirectStandardOutput=true,RedirectStandardError=true,
            StandardErrorEncoding=Encoding.UTF8
        };
        psi.EnvironmentVariables["PYTHONUTF8"]="1";
        service=Process.Start(psi);
        service.ErrorDataReceived+=delegate(object sender,DataReceivedEventArgs a){if(a.Data!=null)try{File.AppendAllText(Path.Combine(home,"startup.log"),a.Data+"\r\n");}catch{}};
        service.BeginErrorReadLine();
        service.StandardInput.WriteLine(token);
        var read=service.StandardOutput.ReadLineAsync();
        int port;
        if(!read.Wait(45000)||!int.TryParse(read.Result,out port))throw new Exception("本地服务启动失败，请检查 "+home+@"\startup.log");
        Environment.SetEnvironmentVariable("VS_TOKEN",token);
        Environment.SetEnvironmentVariable("VS_PORT",port.ToString());
    }
    [STAThread] static void Main(string[] args){
        SetProcessDpiAwarenessContext(new IntPtr(-4));
        Application.EnableVisualStyles();
        if(args.Length>0 && (args[0]=="--pick" || args[0]=="--folder")){Picker(args[0]);return;}
        bool first;
        using(var gate=new Mutex(true,GateName(),out first)){
            if(!first){MessageBox.Show("VoiceStudio 已在运行。");return;}
            Directory.CreateDirectory(home);
            try{StartServer();Application.Run(new VoiceStudio());}
            catch(Exception e){File.AppendAllText(Path.Combine(home,"startup.log"),e.ToString());MessageBox.Show(e.Message,"VoiceStudio");}
            finally{
                if(service!=null&&!service.HasExited){
                    service.StandardInput.Close();
                    if(!service.WaitForExit(6000))service.Kill();
                }
            }
        }
    }
}
