using System;
using System.IO;
using CodexMeter;

internal static class CompatibilityTests
{
    public static void Run(string root, Action<bool,string> check)
    {
        const string family = "OpenAI.Codex_2p2nqsd0c76g0";
        const string packaged = @"C:\Program Files\WindowsApps\OpenAI.Codex_26.901.6511.0_x64__2p2nqsd0c76g0\app\ChatGPT.exe";
        check(DesktopIdentity.Identify("ChatGPT",family,null) == MatchKind.Package, "Store protected path");
        check(DesktopIdentity.Identify("WorkHost",family,null) == MatchKind.Package, "renamed packaged desktop");
        check(DesktopIdentity.Identify("chatgpt",null,packaged) == MatchKind.Package, "Store versioned fallback");
        check(DesktopIdentity.Identify("WorkHost",null,packaged.Replace("ChatGPT","WorkHost")) == MatchKind.Package,
            "renamed Store executable without process identity");
        check(DesktopIdentity.Identify("Codex",null,@"D:\Apps\Codex.exe") == MatchKind.Classic, "classic desktop");
        check(DesktopIdentity.Identify("ChatGPT","OpenAI.ChatGPT_2p2nqsd0c76g0",packaged) == MatchKind.None &&
            DesktopIdentity.Identify("ChatGPT", null, @"C:\Apps\ChatGPT.exe") == MatchKind.None &&
            DesktopIdentity.Identify("ChatGPT",null,packaged.Replace("OpenAI.Codex_", "OpenAI.CodexFake_")) == MatchKind.None,
            "reject unrelated ChatGPT and similar package names");
        check(DesktopIdentity.Identify("Codex",family,@"C:\app\resources\codex.exe") == MatchKind.None &&
            DesktopIdentity.Identify("Codex","Other_Publisher",packaged) == MatchKind.None, "exclude CLI and conflicting identities");
        check(DesktopIdentity.ProductMatches("OpenAI, LLC", "Codex") &&
            DesktopIdentity.ProductMatches("OpenAI", "ChatGPT Work") &&
            !DesktopIdentity.ProductMatches("OpenAI", "ChatGPT") &&
            !DesktopIdentity.ProductMatches("Other OpenAI", "Codex"), "require exact product and company for renamed apps");
        check(DesktopIdentity.ProductMatches("OpenAI, LLC", "ChatGPT", true) &&
            !DesktopIdentity.ProductMatches("Other", "ChatGPT", true), "generic ChatGPT requires both OpenAI metadata and a bundled CLI");
        check(DesktopIdentity.IsSelected(@"D:\Tools\Client.exe", @"d:\tools\CLIENT.EXE") &&
            !DesktopIdentity.IsSelected(@"D:\Other\Client.exe", @"D:\Tools\Client.exe") &&
            !DesktopIdentity.IsSelected(null,null), "manual override is bound to one exact path");
        check(Snapshot.Normalize("ChatGPT Work") == "" &&
            Snapshot.Normalize("Example — ChatGPT Work") == "Example", "Work window titles");
        check(Titlebar.ToggleHit(959,59,987) && Titlebar.DragHandle(959,59,987,900,null) &&
            !Titlebar.ToggleHit(959,18,987), "Work pane toggle below the Windows close button");

        // Minimal metadata fixtures, never executed.
        var gui = Path.Combine(root,"Codex.exe");
        var desktop = Path.Combine(root,"ChatGPT.exe");
        var bundle = Path.Combine(Directory.CreateDirectory(Path.Combine(root,"resources")).FullName,"codex.exe");
        var header = new byte[256];
        header[0] = 0x4d; header[1] = 0x5a; header[60] = 80;
        header[80] = 0x50; header[81] = 0x45; header[100] = 112;
        header[104] = 0x0b; header[105] = 0x02;
        header[172] = 2;
        File.WriteAllBytes(gui,header);
        check(Codex.IsGui(gui) && !Codex.IsCli(gui,null), "reject desktop GUI even without a detected host");
        header[172] = 3;
        File.WriteAllBytes(bundle,header);
        check(!Codex.IsGui(bundle) && Codex.IsCli(bundle,desktop) && !Codex.IsCli(bundle,bundle) &&
            !Codex.IsCli(Path.Combine(root,"missing.exe"),null), "accept console CLI only and exclude self");
        check(!Codex.IsCli("codex.exe",null) && !Codex.IsCli(@"\\server\share\codex.exe",null),
            "skip relative and network CLI paths");
        var old = Environment.GetEnvironmentVariable("CODEX_CLI_PATH");
        var own = Environment.GetEnvironmentVariable("CODEX_METER_CLI_PATH");
        try
        {
            Environment.SetEnvironmentVariable("CODEX_CLI_PATH",gui);
            Environment.SetEnvironmentVariable("CODEX_METER_CLI_PATH",null);
            check(Codex.FindCli(desktop,true) == bundle && Environment.GetEnvironmentVariable("CODEX_CLI_PATH") == gui,
                "ignore misconfigured desktop override and find bundled CLI without changing settings");
            check(Codex.FindCli(desktop,false) != bundle, "manual window never supplies a CLI folder");
            File.WriteAllBytes(gui,header);
            Environment.SetEnvironmentVariable("CODEX_METER_CLI_PATH",bundle);
            check(Codex.FindCli(desktop,true) == bundle, "Meter-only override takes priority");
            File.WriteAllText(bundle,"");
            check(!Codex.IsCli(bundle,desktop), "ignore invalid executable or empty alias");
        }
        finally
        {
            Environment.SetEnvironmentVariable("CODEX_CLI_PATH",old);
            Environment.SetEnvironmentVariable("CODEX_METER_CLI_PATH",own);
        }
    }
}
