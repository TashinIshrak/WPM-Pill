using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Text;
using System.IO;
using System.Reflection;
using System.Runtime.InteropServices;

namespace LiveWPM
{
    /// <summary>
    /// Manages the bundled DM Sans font (embedded inside LiveWPM.exe via PrivateFontCollection),
    /// curated default fonts, and all installed Windows system fonts with crash-safe style resolution.
    /// </summary>
    internal static class FontLibrary
    {
        public static readonly string[] DefaultFonts = {
            "DM Sans",
            "Segoe UI",
            "Segoe UI Variable Display",
            "Consolas",
            "Cascadia Mono",
            "Bahnschrift",
            "Calibri",
            "Arial",
            "Verdana"
        };

        private static readonly object _sync = new object();
        private static PrivateFontCollection _privateFonts;
        private static FontFamily _dmSansFamily;
        private static string[] _cachedSystemFonts;
        private static bool _initialized = false;

        private static void EnsureInitialized()
        {
            if (_initialized) return;
            lock (_sync)
            {
                if (_initialized) return;
                _initialized = true;
                try
                {
                    _privateFonts = new PrivateFontCollection();
                    Assembly asm = Assembly.GetExecutingAssembly();
                    LoadEmbeddedFont(asm, "LiveWPM.DMSans-Regular.ttf");
                    LoadEmbeddedFont(asm, "LiveWPM.DMSans-Bold.ttf");

                    foreach (FontFamily ff in _privateFonts.Families)
                    {
                        if (ff.Name.StartsWith("DM Sans", StringComparison.OrdinalIgnoreCase))
                        {
                            _dmSansFamily = ff;
                            break;
                        }
                    }
                }
                catch
                {
                    _dmSansFamily = null;
                }
            }
        }

        private static void LoadEmbeddedFont(Assembly asm, string resourceName)
        {
            using (Stream s = asm.GetManifestResourceStream(resourceName))
            {
                if (s == null) return;
                byte[] bytes = new byte[s.Length];
                int read = 0;
                while (read < bytes.Length)
                {
                    int n = s.Read(bytes, read, bytes.Length - read);
                    if (n <= 0) break;
                    read += n;
                }
                IntPtr ptr = Marshal.AllocCoTaskMem(bytes.Length);
                try
                {
                    Marshal.Copy(bytes, 0, ptr, bytes.Length);
                    _privateFonts.AddMemoryFont(ptr, bytes.Length);
                }
                finally
                {
                    Marshal.FreeCoTaskMem(ptr);
                }
            }
        }

        public static bool IsDefaultFont(string name)
        {
            if (string.IsNullOrEmpty(name)) return false;
            foreach (string d in DefaultFonts)
                if (string.Equals(d, name, StringComparison.OrdinalIgnoreCase))
                    return true;
            return false;
        }

        public static string[] GetSystemFonts()
        {
            if (_cachedSystemFonts != null) return _cachedSystemFonts;
            lock (_sync)
            {
                if (_cachedSystemFonts != null) return _cachedSystemFonts;
                var list = new List<string>(256);
                try
                {
                    using (var ifc = new InstalledFontCollection())
                    {
                        foreach (FontFamily ff in ifc.Families)
                        {
                            if (!string.IsNullOrWhiteSpace(ff.Name))
                                list.Add(ff.Name);
                        }
                    }
                    list.Sort(StringComparer.CurrentCultureIgnoreCase);
                }
                catch { }
                _cachedSystemFonts = list.ToArray();
                return _cachedSystemFonts;
            }
        }

        /// <summary>
        /// Creates a GDI+ Font for any bundled default font or installed system font,
        /// safely picking an available FontStyle so regular-only display fonts never throw.
        /// </summary>
        public static Font CreateFont(string preferredName, float sizePx, bool bold)
        {
            EnsureInitialized();
            FontStyle desired = bold ? FontStyle.Bold : FontStyle.Regular;

            // 1. Prefer bundled embedded DM Sans when DM Sans is requested
            if (!string.IsNullOrEmpty(preferredName) &&
                string.Equals(preferredName, "DM Sans", StringComparison.OrdinalIgnoreCase) &&
                _dmSansFamily != null)
            {
                return CreateFromFamily(_dmSansFamily, sizePx, desired);
            }

            // 2. Try exact installed system font (and optical-size prefix fallback for DM Sans if embedded unavailable)
            if (!string.IsNullOrEmpty(preferredName))
            {
                Font f = TryCreateInstalled(preferredName, sizePx, desired);
                if (f != null) return f;

                if (string.Equals(preferredName, "DM Sans", StringComparison.OrdinalIgnoreCase))
                {
                    foreach (string sf in GetSystemFonts())
                    {
                        if (sf.StartsWith("DM Sans", StringComparison.OrdinalIgnoreCase))
                        {
                            f = TryCreateInstalled(sf, sizePx, desired);
                            if (f != null) return f;
                        }
                    }
                }
            }

            // 3. Safe fallbacks
            string[] fallbacks = { "Segoe UI Variable Display", "Segoe UI", "Arial" };
            foreach (string fb in fallbacks)
            {
                Font f = TryCreateInstalled(fb, sizePx, desired);
                if (f != null) return f;
            }
            return new Font(FontFamily.GenericSansSerif, sizePx, desired, GraphicsUnit.Pixel);
        }

        private static Font TryCreateInstalled(string name, float sizePx, FontStyle desired)
        {
            try
            {
                using (var ff = new FontFamily(name))
                {
                    return CreateFromFamily(ff, sizePx, desired);
                }
            }
            catch
            {
                return null;
            }
        }

        private static Font CreateFromFamily(FontFamily ff, float sizePx, FontStyle desired)
        {
            FontStyle style = PickSupportedStyle(ff, desired);
            return new Font(ff, sizePx, style, GraphicsUnit.Pixel);
        }

        private static FontStyle PickSupportedStyle(FontFamily ff, FontStyle desired)
        {
            if (ff.IsStyleAvailable(desired)) return desired;
            if (ff.IsStyleAvailable(FontStyle.Regular)) return FontStyle.Regular;
            if (ff.IsStyleAvailable(FontStyle.Bold)) return FontStyle.Bold;
            if (ff.IsStyleAvailable(FontStyle.Italic)) return FontStyle.Italic;
            if (ff.IsStyleAvailable(FontStyle.Bold | FontStyle.Italic)) return FontStyle.Bold | FontStyle.Italic;
            return FontStyle.Regular;
        }
    }
}
