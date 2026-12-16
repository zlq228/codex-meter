using Microsoft.Win32.SafeHandles;
using System;
using System.Diagnostics;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;
using System.Text.RegularExpressions;

namespace CodexMeter
{
    internal enum MatchKind { None, Package, Classic, Product, Selected }

    internal static class DesktopIdentity
    {
        const string CodexFamily = "OpenAI.Codex_2p2nqsd0c76g0";
        const uint QueryLimitedInformation = 0x1000;

        [DllImport("kernel32.dll")]
        static extern SafeProcessHandle OpenProcess(uint access, bool inherit, int pid);
        [DllImport("kernel32.dll", CharSet = CharSet.Unicode, ExactSpelling = true)]
        static extern int GetPackageFamilyName(SafeProcessHandle process, ref uint length, StringBuilder name);
        [DllImport("kernel32.dll", CharSet = CharSet.Unicode, ExactSpelling = true)]
        static extern bool QueryFullProcessImageNameW(SafeProcessHandle process, uint flags,
            StringBuilder path, ref uint length);

        // Package identity survives executable renames. Only fall back to the
        // versioned installation directory when Windows supplies no family.
        internal static MatchKind Identify(string process, string family, string path)
        {
            if (path != null && path.EndsWith(@"\resources\codex.exe", StringComparison.OrdinalIgnoreCase))
                return MatchKind.None;
            if (!string.IsNullOrEmpty(family))
                return string.Equals(family, CodexFamily, StringComparison.OrdinalIgnoreCase)
                    ? MatchKind.Package : MatchKind.None;
            if (path != null && Regex.IsMatch(path,
                @"^[A-Z]:\\(?:Program Files\\)?WindowsApps\\OpenAI\.Codex_\d+\.\d+\.\d+\.\d+_(?:x64|arm64|x86)__2p2nqsd0c76g0\\app\\[^\\]+\.exe\z",
                RegexOptions.IgnoreCase | RegexOptions.CultureInvariant))
                return MatchKind.Package;
            return string.Equals(process, "Codex", StringComparison.OrdinalIgnoreCase)
                ? MatchKind.Classic : MatchKind.None;
        }

        internal static bool ProductMatches(string company, string product, bool bundledCli = false)
        {
            return Regex.IsMatch((company ?? "").Trim(), @"^OpenAI(?:,? (?:LLC|Inc\.?|OpCo,? LLC))?\z",
                RegexOptions.IgnoreCase | RegexOptions.CultureInvariant) &&
                (string.Equals(product?.Trim(), "Codex", StringComparison.OrdinalIgnoreCase) ||
                 string.Equals(product?.Trim(), "ChatGPT Work", StringComparison.OrdinalIgnoreCase) ||
                 (bundledCli && string.Equals(product?.Trim(), "ChatGPT", StringComparison.OrdinalIgnoreCase)));
        }

        internal static bool IsSelected(string path, string selected) =>
            !string.IsNullOrEmpty(selected) && string.Equals(selected, path, StringComparison.OrdinalIgnoreCase);

        // Accessed on the dispatcher only. Read version resources once per
        // foreground executable, never on every 160 ms layout poll.
        static string previousPath;
        static bool previousMatch, previousClassic;
        static bool MatchesVersion(string path, bool classic)
        {
            if (path == null || !Codex.LocalPath(path)) return false;
            if (path == previousPath && classic == previousClassic) return previousMatch;
            previousClassic = classic;
            previousPath = path;
            previousMatch = false;
            try
            {
                if (classic) return previousMatch = Codex.IsGui(path);
                var info = FileVersionInfo.GetVersionInfo(path);
                // Generic ChatGPT metadata alone cannot distinguish Work from
                // ordinary chat. Inspect the bundled CLI header, never run it.
                bool hasCli = string.Equals(info.ProductName?.Trim(), "ChatGPT", StringComparison.OrdinalIgnoreCase) &&
                    Codex.IsCli(Path.Combine(Path.GetDirectoryName(path), "resources", "codex.exe"), path);
                previousMatch = ProductMatches(info.CompanyName, info.ProductName, hasCli) && Codex.IsGui(path);
            }
            catch (Exception e) when (e is IOException || e is UnauthorizedAccessException ||
                e is System.ComponentModel.Win32Exception || e is System.Security.SecurityException ||
                e is ArgumentException || e is NotSupportedException) { }
            return previousMatch;
        }

        internal static MatchKind Read(Process process, string selected, out string path)
        {
            path = null;
            string name = process.ProcessName;
            string family = null;
            using (var handle = OpenProcess(QueryLimitedInformation, false, process.Id))
            {
                if (!handle.IsInvalid)
                {
                    var buffer = new StringBuilder(256);
                    uint size = (uint)buffer.Capacity;
                    if (GetPackageFamilyName(handle, ref size, buffer) == 0) family = buffer.ToString();
                    buffer = new StringBuilder(1024);
                    size = (uint)buffer.Capacity;
                    if (QueryFullProcessImageNameW(handle, 0, buffer, ref size)) path = buffer.ToString();
                }
            }
            var kind = Identify(name, family, path);
            if (IsSelected(path, selected)) return MatchKind.Selected;
            if (kind == MatchKind.Package) return kind;
            bool classic = kind == MatchKind.Classic;
            if (!MatchesVersion(path, classic)) return MatchKind.None;
            return classic ? MatchKind.Classic : MatchKind.Product;
        }
    }
}
