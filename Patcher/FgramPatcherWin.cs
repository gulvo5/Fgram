using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.IO;
using System.IO.Compression;
using System.Linq;
using System.Net;
using System.Security;
using System.Text;
using System.Threading.Tasks;
using System.Web.Script.Serialization;
using System.Windows.Forms;

namespace FgramPatcher
{
    internal static class PlistCodec
    {
        private class BplistUid
        {
            public ulong Value;
        }

        public static byte[] RewriteInfoPlist(
            byte[] raw,
            string newDisplayName,
            string oldBundleId,
            string newBundleId,
            bool isMainApp,
            string iconPreset,
            HashSet<string> appRootFiles)
        {
            Dictionary<string, object> dict = null;
            try
            {
                if (raw.Length >= 8 && Encoding.ASCII.GetString(raw, 0, 8).StartsWith("bplist0"))
                {
                    dict = ParseBinaryPlist(raw) as Dictionary<string, object>;
                }
                else
                {
                    string txt = Encoding.UTF8.GetString(raw);
                    dict = ParseXmlPlistDict(txt);
                }
            }
            catch
            {
                return raw;
            }

            if (dict == null) return raw;

            bool changed = false;
            if (isMainApp && !string.IsNullOrEmpty(newDisplayName))
            {
                dict["CFBundleDisplayName"] = newDisplayName;
                dict["CFBundleName"] = newDisplayName;
                changed = true;
            }

            if (!string.IsNullOrEmpty(newBundleId) && !string.IsNullOrEmpty(oldBundleId) && newBundleId != oldBundleId)
            {
                object idObj;
                if (dict.TryGetValue("CFBundleIdentifier", out idObj) && idObj is string)
                {
                    string currId = (string)idObj;
                    if (isMainApp)
                    {
                        dict["CFBundleIdentifier"] = newBundleId;
                        changed = true;
                    }
                    else if (currId.StartsWith(oldBundleId + "."))
                    {
                        dict["CFBundleIdentifier"] = newBundleId + currId.Substring(oldBundleId.Length);
                        changed = true;
                    }
                }
                object compObj;
                if (dict.TryGetValue("WKCompanionAppBundleIdentifier", out compObj) && compObj is string && (string)compObj == oldBundleId)
                {
                    dict["WKCompanionAppBundleIdentifier"] = newBundleId;
                    changed = true;
                }
            }

            if (isMainApp && !string.IsNullOrEmpty(iconPreset) && iconPreset != "default" && appRootFiles != null)
            {
                string[] files = null;
                switch (iconPreset)
                {
                    case "black": files = new[] { "BlackIcon", "BlackNotificationIcon" }; break;
                    case "white": files = new[] { "WhiteFilledIcon" }; break;
                    case "chrome": files = new[] { "New1_60x60", "New1_76x76", "New1_83.5x83.5", "New1_120x120", "New1_152x152", "New1_167x167", "New1_180x180" }; break;
                    case "obsidian": files = new[] { "BlackFilledIcon" }; break;
                    case "ice": files = new[] { "New2_60x60", "New2_76x76", "New2_83.5x83.5", "New2_120x120", "New2_152x152", "New2_167x167", "New2_180x180" }; break;
                }
                if (files != null && appRootFiles.Any(f => files.Any(pre => f.StartsWith(pre) && f.EndsWith(".png"))))
                {
                    foreach (string k in new[] { "CFBundleIcons", "CFBundleIcons~ipad" })
                    {
                        object iconsObj;
                        Dictionary<string, object> iconsDict = dict.TryGetValue(k, out iconsObj) ? iconsObj as Dictionary<string, object> : null;
                        if (iconsDict == null) iconsDict = new Dictionary<string, object>();
                        object priObj;
                        Dictionary<string, object> primary = iconsDict.TryGetValue("CFBundlePrimaryIcon", out priObj) ? priObj as Dictionary<string, object> : null;
                        if (primary == null) primary = new Dictionary<string, object>();
                        primary["CFBundleIconFiles"] = files.Cast<object>().ToList();
                        primary["UIPrerenderedIcon"] = true;
                        primary.Remove("CFBundleIconName");
                        iconsDict["CFBundlePrimaryIcon"] = primary;
                        dict[k] = iconsDict;
                    }
                    changed = true;
                }
            }

            if (!changed) return raw;
            return Encoding.UTF8.GetBytes(SerializeXmlPlist(dict));
        }

        public static string ExtractString(byte[] raw, string key)
        {
            try
            {
                Dictionary<string, object> dict = null;
                if (raw.Length >= 8 && Encoding.ASCII.GetString(raw, 0, 8).StartsWith("bplist0"))
                    dict = ParseBinaryPlist(raw) as Dictionary<string, object>;
                else
                    dict = ParseXmlPlistDict(Encoding.UTF8.GetString(raw));
                object val;
                if (dict != null && dict.TryGetValue(key, out val)) return val as string;
            }
            catch { }
            return null;
        }

        private static Dictionary<string, object> ParseXmlPlistDict(string xml)
        {
            var doc = new System.Xml.XmlDocument();
            doc.XmlResolver = null;
            doc.LoadXml(xml);
            var rootDict = doc.SelectSingleNode("/plist/dict");
            return rootDict != null ? ReadXmlNode(rootDict) as Dictionary<string, object> : null;
        }

        private static object ReadXmlNode(System.Xml.XmlNode node)
        {
            switch (node.Name)
            {
                case "dict":
                {
                    var d = new Dictionary<string, object>();
                    var children = node.ChildNodes;
                    for (int i = 0; i < children.Count - 1; i++)
                    {
                        if (children[i].Name != "key") continue;
                        string key = children[i].InnerText;
                        i++;
                        while (i < children.Count && children[i].NodeType != System.Xml.XmlNodeType.Element) i++;
                        if (i < children.Count) d[key] = ReadXmlNode(children[i]);
                    }
                    return d;
                }
                case "array":
                {
                    var list = new List<object>();
                    foreach (System.Xml.XmlNode c in node.ChildNodes)
                        if (c.NodeType == System.Xml.XmlNodeType.Element) list.Add(ReadXmlNode(c));
                    return list;
                }
                case "string": return node.InnerText;
                case "true": return true;
                case "false": return false;
                case "integer":
                    long lv;
                    return long.TryParse(node.InnerText, out lv) ? (object)lv : 0L;
                case "real":
                    double dv;
                    return double.TryParse(node.InnerText, System.Globalization.NumberStyles.Any, System.Globalization.CultureInfo.InvariantCulture, out dv) ? (object)dv : 0.0;
                case "data":
                    return Convert.FromBase64String(node.InnerText.Trim());
                case "date":
                    DateTime dt;
                    return DateTime.TryParse(node.InnerText, null, System.Globalization.DateTimeStyles.RoundtripKind, out dt) ? (object)dt : node.InnerText;
                default:
                    return node.InnerText;
            }
        }

        private static object ParseBinaryPlist(byte[] data)
        {
            int trailer = data.Length - 32;
            int offsetIntSize = data[trailer + 6];
            int objectRefSize = data[trailer + 7];
            long numObjects = (long)ReadBE(data, trailer + 8, 8);
            long topObject = (long)ReadBE(data, trailer + 16, 8);
            long offsetTableOffset = (long)ReadBE(data, trailer + 24, 8);

            long[] offsets = new long[numObjects];
            for (long i = 0; i < numObjects; i++)
                offsets[i] = (long)ReadBE(data, (int)(offsetTableOffset + i * offsetIntSize), offsetIntSize);

            Func<long, object> readObj = null;
            readObj = idx =>
            {
                int pos = (int)offsets[idx];
                byte marker = data[pos];
                int kind = (marker & 0xF0) >> 4;
                int info = marker & 0x0F;
                pos++;

                switch (kind)
                {
                    case 0x0:
                        if (info == 0x08) return false;
                        if (info == 0x09) return true;
                        return null;
                    case 0x1:
                    {
                        int nbytes = 1 << info;
                        return (long)ReadBE(data, pos, nbytes);
                    }
                    case 0x2:
                    {
                        int nbytes = 1 << info;
                        byte[] buf = new byte[nbytes];
                        Array.Copy(data, pos, buf, 0, nbytes);
                        Array.Reverse(buf);
                        return nbytes == 4 ? (double)BitConverter.ToSingle(buf, 0) : BitConverter.ToDouble(buf, 0);
                    }
                    case 0x3:
                    {
                        byte[] buf = new byte[8];
                        Array.Copy(data, pos, buf, 0, 8);
                        Array.Reverse(buf);
                        double secs = BitConverter.ToDouble(buf, 0);
                        return new DateTime(2001, 1, 1, 0, 0, 0, DateTimeKind.Utc).AddSeconds(secs);
                    }
                    case 0x4:
                    {
                        int len = ReadLength(data, info, ref pos);
                        byte[] b = new byte[len];
                        Array.Copy(data, pos, b, 0, len);
                        return b;
                    }
                    case 0x5:
                    {
                        int len = ReadLength(data, info, ref pos);
                        return Encoding.ASCII.GetString(data, pos, len);
                    }
                    case 0x6:
                    {
                        int len = ReadLength(data, info, ref pos);
                        return Encoding.BigEndianUnicode.GetString(data, pos, len * 2);
                    }
                    case 0x8:
                        return new BplistUid { Value = ReadBE(data, pos, info + 1) };
                    case 0xA:
                    {
                        int len = ReadLength(data, info, ref pos);
                        var arr = new List<object>(len);
                        for (int i = 0; i < len; i++)
                            arr.Add(readObj((long)ReadBE(data, pos + i * objectRefSize, objectRefSize)));
                        return arr;
                    }
                    case 0xD:
                    {
                        int len = ReadLength(data, info, ref pos);
                        var dict = new Dictionary<string, object>(len);
                        for (int i = 0; i < len; i++)
                        {
                            long kRef = (long)ReadBE(data, pos + i * objectRefSize, objectRefSize);
                            long vRef = (long)ReadBE(data, pos + (len + i) * objectRefSize, objectRefSize);
                            object kObj = readObj(kRef);
                            string kStr = kObj as string ?? (kObj != null ? kObj.ToString() : "");
                            dict[kStr] = readObj(vRef);
                        }
                        return dict;
                    }
                    default:
                        return null;
                }
            };

            return readObj(topObject);
        }

        private static ulong ReadBE(byte[] data, int pos, int count)
        {
            ulong val = 0;
            for (int i = 0; i < count; i++) val = (val << 8) | data[pos + i];
            return val;
        }

        private static int ReadLength(byte[] data, int info, ref int pos)
        {
            if (info != 0x0F) return info;
            byte next = data[pos++];
            int nbytes = 1 << (next & 0x0F);
            int len = (int)ReadBE(data, pos, nbytes);
            pos += nbytes;
            return len;
        }

        private static string SerializeXmlPlist(Dictionary<string, object> dict)
        {
            var sb = new StringBuilder();
            sb.AppendLine("<?xml version=\"1.0\" encoding=\"UTF-8\"?>");
            sb.AppendLine("<!DOCTYPE plist PUBLIC \"-//Apple//DTD PLIST 1.0//EN\" \"http://www.apple.com/DTDs/PropertyList-1.0.dtd\">");
            sb.AppendLine("<plist version=\"1.0\">");
            WriteXmlValue(sb, dict, 0);
            sb.AppendLine("</plist>");
            return sb.ToString();
        }

        private static void WriteXmlValue(StringBuilder sb, object val, int indent)
        {
            string pad = new string('\t', indent);
            if (val is Dictionary<string, object>)
            {
                var d = (Dictionary<string, object>)val;
                if (d.Count == 0) { sb.AppendLine(pad + "<dict/>"); return; }
                sb.AppendLine(pad + "<dict>");
                foreach (var kv in d)
                {
                    sb.AppendLine(pad + "\t<key>" + SecurityElement.Escape(kv.Key) + "</key>");
                    WriteXmlValue(sb, kv.Value, indent + 1);
                }
                sb.AppendLine(pad + "</dict>");
            }
            else if (val is List<object>)
            {
                var arr = (List<object>)val;
                if (arr.Count == 0) { sb.AppendLine(pad + "<array/>"); return; }
                sb.AppendLine(pad + "<array>");
                foreach (object item in arr) WriteXmlValue(sb, item, indent + 1);
                sb.AppendLine(pad + "</array>");
            }
            else if (val is bool)
            {
                sb.AppendLine(pad + ((bool)val ? "<true/>" : "<false/>"));
            }
            else if (val is long || val is int)
            {
                sb.AppendLine(pad + "<integer>" + Convert.ToInt64(val) + "</integer>");
            }
            else if (val is double || val is float)
            {
                sb.AppendLine(pad + "<real>" + Convert.ToDouble(val).ToString(System.Globalization.CultureInfo.InvariantCulture) + "</real>");
            }
            else if (val is DateTime)
            {
                sb.AppendLine(pad + "<date>" + ((DateTime)val).ToUniversalTime().ToString("yyyy-MM-dd'T'HH:mm:ss'Z'") + "</date>");
            }
            else if (val is byte[])
            {
                sb.AppendLine(pad + "<data>" + Convert.ToBase64String((byte[])val) + "</data>");
            }
            else if (val is BplistUid)
            {
                sb.AppendLine(pad + "<dict><key>CF$UID</key><integer>" + ((BplistUid)val).Value + "</integer></dict>");
            }
            else
            {
                sb.AppendLine(pad + "<string>" + SecurityElement.Escape(val != null ? val.ToString() : "") + "</string>");
            }
        }
    }

    internal static class NativeIpaEngine
    {
        public static Dictionary<string, object> PatchIpa(
            string sourceIpaPath,
            string outputIpaPath,
            string profile,
            string displayName,
            string bundleId,
            string iconPreset,
            Dictionary<string, object> fgramDefaults,
            Dictionary<string, byte[]> bundledPlugins)
        {
            string tempOut = outputIpaPath + ".tmp";
            if (File.Exists(tempOut)) File.Delete(tempOut);
            string outDir = Path.GetDirectoryName(outputIpaPath);
            if (!string.IsNullOrEmpty(outDir)) Directory.CreateDirectory(outDir);

            string appDir = null;
            string oldBundleId = null;
            var allExt = new HashSet<string>();
            var appRootFiles = new HashSet<string>();
            var removed = new HashSet<string>();

            using (var zin = ZipFile.OpenRead(sourceIpaPath))
            {
                foreach (var entry in zin.Entries)
                {
                    string[] parts = entry.FullName.Split('/');
                    if (parts.Length >= 2 && parts[0] == "Payload" && parts[1].EndsWith(".app"))
                    {
                        if (appDir == null) appDir = parts[1];
                        if (parts.Length == 3 && !string.IsNullOrEmpty(parts[2]))
                            appRootFiles.Add(parts[2]);
                        if (parts.Length >= 4 && parts[2] == "PlugIns" && parts[3].EndsWith(".appex"))
                            allExt.Add(parts[3]);
                    }
                }
                if (appDir == null) throw new InvalidOperationException("В IPA отсутствует Payload/*.app");

                string mainPlistEntry = "Payload/" + appDir + "/Info.plist";
                var mainEntry = zin.GetEntry(mainPlistEntry);
                if (mainEntry != null)
                {
                    using (var ms = new MemoryStream())
                    using (var s = mainEntry.Open())
                    {
                        s.CopyTo(ms);
                        oldBundleId = PlistCodec.ExtractString(ms.ToArray(), "CFBundleIdentifier");
                    }
                }

                string defaultsEntryPath = "Payload/" + appDir + "/fgram_defaults.json";
                byte[] defaultsBytes = null;
                if (fgramDefaults != null && fgramDefaults.Count > 0)
                {
                    if (!fgramDefaults.ContainsKey("seedVersion"))
                        fgramDefaults["seedVersion"] = Guid.NewGuid().ToString("N").Substring(0, 10);
                    string json = new JavaScriptSerializer().Serialize(fgramDefaults);
                    defaultsBytes = Encoding.UTF8.GetBytes(json + "\n");
                }

                bool isLite = profile == "lite";
                using (var zout = ZipFile.Open(tempOut, ZipArchiveMode.Create))
                {
                    foreach (var entry in zin.Entries)
                    {
                        string[] parts = entry.FullName.Split('/');
                        if (isLite && parts.Length >= 3 && parts[0] == "Payload" && parts[1] == appDir)
                        {
                            if (parts[2] == "PlugIns")
                            {
                                if (parts.Length >= 4 && parts[3].EndsWith(".appex")) removed.Add(parts[3]);
                                continue;
                            }
                            if (parts[2] == "Watch")
                            {
                                removed.Add("Watch");
                                continue;
                            }
                        }

                        if (defaultsBytes != null && entry.FullName == defaultsEntryPath) continue;
                        if (bundledPlugins != null && parts.Length == 4 && parts[2] == "fgram_plugins" && bundledPlugins.ContainsKey(parts[3])) continue;

                        if (entry.FullName.EndsWith("/"))
                        {
                            zout.CreateEntry(entry.FullName);
                            continue;
                        }

                        bool isMainPlist = entry.FullName == mainPlistEntry;
                        bool isExtPlist = parts.Length == 5 && parts[0] == "Payload" && parts[1] == appDir && parts[2] == "PlugIns" && parts[3].EndsWith(".appex") && parts[4] == "Info.plist";

                        var destEntry = zout.CreateEntry(entry.FullName, CompressionLevel.Fastest);
                        destEntry.ExternalAttributes = entry.ExternalAttributes;
                        if ((isMainPlist || isExtPlist) && (!string.IsNullOrEmpty(displayName) || !string.IsNullOrEmpty(bundleId) || (!string.IsNullOrEmpty(iconPreset) && iconPreset != "default")))
                        {
                            byte[] origBytes;
                            using (var ms = new MemoryStream())
                            using (var src = entry.Open())
                            {
                                src.CopyTo(ms);
                                origBytes = ms.ToArray();
                            }
                            byte[] rewritten = PlistCodec.RewriteInfoPlist(origBytes, displayName, oldBundleId, bundleId, isMainPlist, iconPreset, appRootFiles);
                            using (var dst = destEntry.Open()) dst.Write(rewritten, 0, rewritten.Length);
                        }
                        else
                        {
                            using (var src = entry.Open())
                            using (var dst = destEntry.Open())
                                src.CopyTo(dst);
                        }
                    }

                    if (defaultsBytes != null)
                    {
                        var e = zout.CreateEntry(defaultsEntryPath, CompressionLevel.Fastest);
                        using (var ds = e.Open()) ds.Write(defaultsBytes, 0, defaultsBytes.Length);
                    }
                    if (bundledPlugins != null)
                    {
                        foreach (var kv in bundledPlugins)
                        {
                            var pe = zout.CreateEntry("Payload/" + appDir + "/fgram_plugins/" + kv.Key, CompressionLevel.Fastest);
                            using (var ps = pe.Open()) ps.Write(kv.Value, 0, kv.Value.Length);
                        }
                    }
                }
            }

            if (File.Exists(outputIpaPath)) File.Delete(outputIpaPath);
            File.Move(tempOut, outputIpaPath);
            return new Dictionary<string, object>
            {
                { "outputPath", outputIpaPath },
                { "filename", Path.GetFileName(outputIpaPath) },
                { "sizeBytes", new FileInfo(outputIpaPath).Length },
                { "removedExtensions", removed.OrderBy(x => x).ToList() },
                { "displayName", string.IsNullOrEmpty(displayName) ? "Fgram" : displayName },
            };
        }
    }

    internal sealed class RoundedCard : Panel
    {
        public Color FillColor = Color.FromArgb(120, 120, 122);
        public Color BorderColor = Color.FromArgb(72, 255, 255, 255);
        public int Radius = 20;

        public RoundedCard()
        {
            DoubleBuffered = true;
            BackColor = Color.Transparent;
        }

        protected override void OnPaint(PaintEventArgs e)
        {
            e.Graphics.SmoothingMode = SmoothingMode.AntiAlias;
            var rect = new Rectangle(0, 0, Width - 1, Height - 1);
            using (var path = RoundPath(rect, Radius))
            using (var brush = new SolidBrush(FillColor))
            using (var pen = new Pen(BorderColor, 1f))
            {
                e.Graphics.FillPath(brush, path);
                e.Graphics.DrawPath(pen, path);
            }
            base.OnPaint(e);
        }

        public static GraphicsPath RoundPath(Rectangle r, int rad)
        {
            int d = rad * 2;
            var p = new GraphicsPath();
            p.AddArc(r.X, r.Y, d, d, 180, 90);
            p.AddArc(r.Right - d, r.Y, d, d, 270, 90);
            p.AddArc(r.Right - d, r.Bottom - d, d, d, 0, 90);
            p.AddArc(r.X, r.Bottom - d, d, d, 90, 90);
            p.CloseFigure();
            return p;
        }
    }

    internal sealed class MainForm : Form
    {
        private readonly Color bgGrey = Color.FromArgb(150, 150, 150);
        private readonly Color cardGrey = Color.FromArgb(120, 120, 122);
        private readonly Color cardActive = Color.FromArgb(100, 100, 104);

        private readonly string baseDir;
        private readonly string configPath;
        private readonly string cacheDir;
        private readonly string outputDir;
        private readonly JavaScriptSerializer json = new JavaScriptSerializer { MaxJsonLength = 16777216 };

        private string selectedProfile = "lite";
        private Dictionary<string, object> latestRelease;
        private List<Dictionary<string, object>> catalogPlugins = new List<Dictionary<string, object>>();

        private Label lblStatus;
        private RoundedCard tileFull, tileLite;
        private Label lblFullMeta, lblLiteMeta;
        private ComboBox cbSource, cbTheme, cbIcon;
        private TextBox tbLocalPath, tbName, tbBundleId, tbServerUrl, tbApiKey;
        private CheckBox chkCancelSend, chkHideStories, chkShowDeleted, chkHideOnline;
        private CheckedListBox clPlugins;
        private Button btnBuild, btnSyncPi, btnOpenOut, btnBrowseLocal;
        private ProgressBar progressBar;

        public MainForm()
        {
            baseDir = AppDomain.CurrentDomain.BaseDirectory;
            configPath = Path.Combine(baseDir, "config.json");
            cacheDir = Path.Combine(baseDir, "cache");
            outputDir = Path.Combine(baseDir, "output");
            Directory.CreateDirectory(cacheDir);
            Directory.CreateDirectory(outputDir);

            Text = "Fgram Patcher";
            Size = new Size(560, 790);
            MinimumSize = new Size(520, 720);
            StartPosition = FormStartPosition.CenterScreen;
            BackColor = bgGrey;
            ForeColor = Color.White;
            Font = new Font("Segoe UI", 9.5f);
            try { Icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath); } catch { }

            BuildLayout();
            LoadConfig();
            SelectProfile("lite");
            Shown += async (s, e) => await RefreshServerAsync();
        }

        private void BuildLayout()
        {
            var scroll = new Panel { Dock = DockStyle.Fill, AutoScroll = true, BackColor = bgGrey, Padding = new Padding(16) };
            Controls.Add(scroll);

            int y = 14;
            int w = 508;

            var lblTitle = new Label
            {
                Text = "Fgram Patcher",
                Font = new Font("Segoe UI", 17f, FontStyle.Bold),
                ForeColor = Color.White,
                Location = new Point(16, y),
                AutoSize = true
            };
            scroll.Controls.Add(lblTitle);

            btnSyncPi = MakeWhiteButton("Синк с Pi", new Point(w - 86, y), new Size(102, 34));
            btnSyncPi.Click += async (s, e) => await SyncPiAsync();
            scroll.Controls.Add(btnSyncPi);

            y += 34;
            lblStatus = new Label
            {
                Text = "Подключение к Raspberry Pi (192.168.1.159:8890)...",
                Font = new Font("Segoe UI", 9.5f),
                ForeColor = Color.FromArgb(240, 240, 245),
                Location = new Point(16, y),
                Size = new Size(w, 22)
            };
            scroll.Controls.Add(lblStatus);

            y += 30;
            tileFull = MakeTile("С виджетами (Full)", "ESign · Feather · GBox · Scarlet", new Point(16, y), new Size(248, 96), out lblFullMeta);
            tileFull.Click += (s, e) => SelectProfile("full");
            scroll.Controls.Add(tileFull);

            tileLite = MakeTile("Без виджетов (Lite)", "AltStore · SideStore · Sideloadly", new Point(276, y), new Size(248, 96), out lblLiteMeta);
            tileLite.Click += (s, e) => SelectProfile("lite");
            scroll.Controls.Add(tileLite);

            y += 108;
            var cardOpts = new RoundedCard { Location = new Point(16, y), Size = new Size(w, 272), FillColor = cardGrey };
            scroll.Controls.Add(cardOpts);

            int cy = 12;
            AddLabel(cardOpts, "Источник IPA", 14, cy);
            cbSource = new ComboBox { Location = new Point(14, cy + 20), Size = new Size(480, 26), DropDownStyle = ComboBoxStyle.DropDownList };
            cbSource.Items.AddRange(new object[] { "Raspberry Pi (Авто-сборка / сервер)", "Локальный файл .ipa на ПК" });
            cbSource.SelectedIndex = 0;
            cbSource.SelectedIndexChanged += (s, e) =>
            {
                bool local = cbSource.SelectedIndex == 1;
                tbLocalPath.Enabled = local;
                btnBrowseLocal.Enabled = local;
            };
            cardOpts.Controls.Add(cbSource);

            cy += 52;
            tbLocalPath = new TextBox { Location = new Point(14, cy), Size = new Size(388, 25), Enabled = false, BackColor = cardActive, ForeColor = Color.White, BorderStyle = BorderStyle.FixedSingle };
            btnBrowseLocal = MakeWhiteButton("Обзор", new Point(410, cy - 1), new Size(84, 27));
            btnBrowseLocal.Enabled = false;
            btnBrowseLocal.Click += (s, e) =>
            {
                using (var dlg = new OpenFileDialog { Filter = "iOS IPA (*.ipa)|*.ipa" })
                    if (dlg.ShowDialog() == DialogResult.OK) tbLocalPath.Text = dlg.FileName;
            };
            cardOpts.Controls.Add(tbLocalPath);
            cardOpts.Controls.Add(btnBrowseLocal);

            cy += 34;
            AddLabel(cardOpts, "Название приложения", 14, cy);
            AddLabel(cardOpts, "Bundle ID (опционально)", 260, cy);
            tbName = new TextBox { Text = "Fgram", Location = new Point(14, cy + 20), Size = new Size(232, 25), BackColor = cardActive, ForeColor = Color.White, BorderStyle = BorderStyle.FixedSingle };
            tbBundleId = new TextBox { Location = new Point(260, cy + 20), Size = new Size(234, 25), BackColor = cardActive, ForeColor = Color.White, BorderStyle = BorderStyle.FixedSingle };
            cardOpts.Controls.Add(tbName);
            cardOpts.Controls.Add(tbBundleId);

            cy += 52;
            AddLabel(cardOpts, "Тема по умолчанию", 14, cy);
            AddLabel(cardOpts, "Иконка приложения", 260, cy);
            cbTheme = new ComboBox { Location = new Point(14, cy + 20), Size = new Size(232, 26), DropDownStyle = ComboBoxStyle.DropDownList };
            cbTheme.Items.AddRange(new object[] { "Серый #969696", "Светлая", "AMOLED" });
            cbTheme.SelectedIndex = 0;
            cbIcon = new ComboBox { Location = new Point(260, cy + 20), Size = new Size(234, 26), DropDownStyle = ComboBoxStyle.DropDownList };
            cbIcon.Items.AddRange(new object[] { "default (Black)", "white", "chrome", "obsidian", "ice" });
            cbIcon.SelectedIndex = 0;
            cardOpts.Controls.Add(cbTheme);
            cardOpts.Controls.Add(cbIcon);

            cy += 54;
            chkCancelSend = new CheckBox { Text = "Отмена отправки (X)", Checked = true, ForeColor = Color.White, Location = new Point(14, cy), AutoSize = true };
            chkHideStories = new CheckBox { Text = "Скрыть шторку сторис", ForeColor = Color.White, Location = new Point(260, cy), AutoSize = true };
            cy += 24;
            chkShowDeleted = new CheckBox { Text = "Показывать удалённые", ForeColor = Color.White, Location = new Point(14, cy), AutoSize = true };
            chkHideOnline = new CheckBox { Text = "Скрывать свой онлайн", ForeColor = Color.White, Location = new Point(260, cy), AutoSize = true };
            cardOpts.Controls.AddRange(new Control[] { chkCancelSend, chkHideStories, chkShowDeleted, chkHideOnline });

            y += 284;
            var cardPlugins = new RoundedCard { Location = new Point(16, y), Size = new Size(w, 102), FillColor = cardGrey };
            scroll.Controls.Add(cardPlugins);
            AddLabel(cardPlugins, "Вшить JS-плагины", 14, 10);
            clPlugins = new CheckedListBox { Location = new Point(14, 32), Size = new Size(480, 58), BackColor = cardActive, ForeColor = Color.White, BorderStyle = BorderStyle.None, CheckOnClick = true };
            cardPlugins.Controls.Add(clPlugins);

            y += 112;
            var cardAction = new RoundedCard { Location = new Point(16, y), Size = new Size(w, 86), FillColor = cardGrey };
            scroll.Controls.Add(cardAction);
            progressBar = new ProgressBar { Location = new Point(14, 12), Size = new Size(480, 10), Minimum = 0, Maximum = 100 };
            btnBuild = MakeWhiteButton("Собрать IPA", new Point(14, 32), new Size(376, 40));
            btnBuild.Font = new Font("Segoe UI", 11f, FontStyle.Bold);
            btnBuild.Click += async (s, e) => await BuildIpaAsync();
            btnOpenOut = new Button { Text = "Папка", Location = new Point(400, 32), Size = new Size(94, 40), FlatStyle = FlatStyle.Flat, BackColor = cardActive, ForeColor = Color.White };
            btnOpenOut.FlatAppearance.BorderSize = 0;
            btnOpenOut.Click += (s, e) => System.Diagnostics.Process.Start("explorer.exe", outputDir);
            cardAction.Controls.AddRange(new Control[] { progressBar, btnBuild, btnOpenOut });

            y += 96;
            var cardPi = new RoundedCard { Location = new Point(16, y), Size = new Size(w, 96), FillColor = cardGrey };
            scroll.Controls.Add(cardPi);
            AddLabel(cardPi, "Сервер обновлений Raspberry Pi (URL и API ключ)", 14, 10);
            tbServerUrl = new TextBox { Location = new Point(14, 32), Size = new Size(216, 25), BackColor = cardActive, ForeColor = Color.White, BorderStyle = BorderStyle.FixedSingle };
            tbApiKey = new TextBox { Location = new Point(238, 32), Size = new Size(168, 25), UseSystemPasswordChar = true, BackColor = cardActive, ForeColor = Color.White, BorderStyle = BorderStyle.FixedSingle };
            var btnSaveCfg = MakeWhiteButton("Сохранить", new Point(414, 31), new Size(80, 27));
            btnSaveCfg.Click += async (s, e) => { SaveConfig(); await RefreshServerAsync(); };
            cardPi.Controls.AddRange(new Control[] { tbServerUrl, tbApiKey, btnSaveCfg });
        }

        private RoundedCard MakeTile(string title, string sub, Point loc, Size sz, out Label meta)
        {
            var card = new RoundedCard { Location = loc, Size = sz, FillColor = cardGrey, Cursor = Cursors.Hand };
            var l1 = new Label { Text = title, Font = new Font("Segoe UI", 10.5f, FontStyle.Bold), ForeColor = Color.White, Location = new Point(12, 12), Size = new Size(sz.Width - 24, 22) };
            var l2 = new Label { Text = sub, Font = new Font("Segoe UI", 8.5f), ForeColor = Color.FromArgb(230, 230, 235), Location = new Point(12, 36), Size = new Size(sz.Width - 24, 32) };
            meta = new Label { Text = "—", Font = new Font("Segoe UI", 8.5f, FontStyle.Bold), ForeColor = Color.White, Location = new Point(12, 70), Size = new Size(sz.Width - 24, 18) };
            card.Controls.AddRange(new Control[] { l1, l2, meta });
            foreach (Control c in card.Controls)
                c.Click += (s, e) => SelectProfile(title.Contains("Full") ? "full" : "lite");
            return card;
        }

        private static Button MakeWhiteButton(string text, Point loc, Size sz)
        {
            var b = new Button
            {
                Text = text,
                Location = loc,
                Size = sz,
                FlatStyle = FlatStyle.Flat,
                BackColor = Color.White,
                ForeColor = Color.FromArgb(17, 17, 19),
                Font = new Font("Segoe UI", 9.5f, FontStyle.Bold),
                Cursor = Cursors.Hand
            };
            b.FlatAppearance.BorderSize = 0;
            return b;
        }

        private static void AddLabel(Control parent, string text, int x, int y)
        {
            parent.Controls.Add(new Label { Text = text, Location = new Point(x, y), AutoSize = true, ForeColor = Color.FromArgb(235, 235, 240), Font = new Font("Segoe UI", 8.5f, FontStyle.Bold) });
        }

        private void SelectProfile(string profile)
        {
            selectedProfile = profile;
            tileFull.FillColor = profile == "full" ? cardActive : cardGrey;
            tileFull.BorderColor = profile == "full" ? Color.White : Color.FromArgb(60, 255, 255, 255);
            tileLite.FillColor = profile == "lite" ? cardActive : cardGrey;
            tileLite.BorderColor = profile == "lite" ? Color.White : Color.FromArgb(60, 255, 255, 255);
            tileFull.Invalidate();
            tileLite.Invalidate();
        }

        private void LoadConfig()
        {
            tbServerUrl.Text = "http://192.168.1.159:8890";
            tbApiKey.Text = "fg_cli_rlST4Ydc2lBae1GtrQ1OmY7lXwcgqkcC";
            if (!File.Exists(configPath)) return;
            try
            {
                var cfg = json.Deserialize<Dictionary<string, object>>(File.ReadAllText(configPath, Encoding.UTF8));
                if (cfg != null)
                {
                    if (cfg.ContainsKey("serverUrl")) tbServerUrl.Text = Convert.ToString(cfg["serverUrl"]);
                    if (cfg.ContainsKey("apiKey")) tbApiKey.Text = Convert.ToString(cfg["apiKey"]);
                    if (cfg.ContainsKey("defaultBundleName") && !string.IsNullOrEmpty(Convert.ToString(cfg["defaultBundleName"])))
                        tbName.Text = Convert.ToString(cfg["defaultBundleName"]);
                }
            }
            catch { }
        }

        private void SaveConfig()
        {
            var cfg = new Dictionary<string, object>
            {
                { "serverUrl", tbServerUrl.Text.Trim().TrimEnd('/') },
                { "apiKey", tbApiKey.Text.Trim() },
                { "defaultProfile", selectedProfile },
                { "defaultBundleName", tbName.Text.Trim() },
                { "defaultBundleId", tbBundleId.Text.Trim() }
            };
            File.WriteAllText(configPath, json.Serialize(cfg), Encoding.UTF8);
        }

        private async Task RefreshServerAsync()
        {
            string url = tbServerUrl.Text.Trim().TrimEnd('/');
            string key = tbApiKey.Text.Trim();
            try
            {
                string relRaw = await HttpGetStringAsync(url + "/api/v1/releases/latest", key);
                latestRelease = json.Deserialize<Dictionary<string, object>>(relRaw);
                string ver = Convert.ToString(latestRelease["version"]);
                string bld = Convert.ToString(latestRelease["build"]);
                var variants = latestRelease["variants"] as Dictionary<string, object>;
                if (variants != null)
                {
                    if (variants.ContainsKey("full"))
                    {
                        var f = variants["full"] as Dictionary<string, object>;
                        lblFullMeta.Text = string.Format("{0:F1} МБ", Convert.ToDouble(f["sizeBytes"]) / (1024 * 1024));
                    }
                    if (variants.ContainsKey("lite"))
                    {
                        var l = variants["lite"] as Dictionary<string, object>;
                        lblLiteMeta.Text = string.Format("{0:F1} МБ", Convert.ToDouble(l["sizeBytes"]) / (1024 * 1024));
                    }
                }
                lblStatus.Text = "Pi онлайн · v" + ver + " (build " + bld + ")";

                try
                {
                    string catRaw = await HttpGetStringAsync(url + "/api/v1/plugins/catalog", key);
                    var cat = json.Deserialize<Dictionary<string, object>>(catRaw);
                    var arr = cat != null && cat.ContainsKey("plugins") ? cat["plugins"] as System.Collections.ArrayList : null;
                    catalogPlugins.Clear();
                    clPlugins.Items.Clear();
                    if (arr != null)
                    {
                        foreach (Dictionary<string, object> p in arr)
                        {
                            catalogPlugins.Add(p);
                            clPlugins.Items.Add(Convert.ToString(p["name"]) + " v" + Convert.ToString(p["version"]), false);
                        }
                    }
                }
                catch { }
            }
            catch (Exception ex)
            {
                lblStatus.Text = "Pi недоступен: " + ex.Message;
            }
        }

        private async Task SyncPiAsync()
        {
            btnSyncPi.Enabled = false;
            lblStatus.Text = "Синхронизация исходников и релиза на Raspberry Pi...";
            try
            {
                string url = tbServerUrl.Text.Trim().TrimEnd('/');
                string key = tbApiKey.Text.Trim();
                await HttpPostStringAsync(url + "/api/v1/sources/sync", "{}", key);
                await HttpPostStringAsync(url + "/api/v1/sync-github", "{}", key);
                await RefreshServerAsync();
            }
            catch (Exception ex)
            {
                lblStatus.Text = "Ошибка синка: " + ex.Message;
            }
            finally { btnSyncPi.Enabled = true; }
        }

        private async Task BuildIpaAsync()
        {
            SaveConfig();
            btnBuild.Enabled = false;
            progressBar.Value = 5;
            try
            {
                string name = string.IsNullOrWhiteSpace(tbName.Text) ? "Fgram" : tbName.Text.Trim();
                string bundle = tbBundleId.Text.Trim();
                string iconPreset = cbIcon.SelectedItem.ToString().Split(' ')[0];
                string theme = cbTheme.SelectedIndex == 1 ? "monochromeLight" : (cbTheme.SelectedIndex == 2 ? "monochromeAmoled" : "monochromeSystem");

                var selectedPlugins = new List<string>();
                for (int i = 0; i < clPlugins.CheckedIndices.Count; i++)
                    selectedPlugins.Add(Convert.ToString(catalogPlugins[clPlugins.CheckedIndices[i]]["id"]));

                string safe = new string(name.Where(c => char.IsLetterOrDigit(c) || c == '-' || c == '_').ToArray());
                if (string.IsNullOrEmpty(safe)) safe = "Fgram";
                string ver = latestRelease != null && latestRelease.ContainsKey("version") ? Convert.ToString(latestRelease["version"]) : "13.5";
                string suffix = selectedProfile == "full" ? "Full" : "Lite";
                string outFile = Path.Combine(outputDir, safe + "-" + ver + "-" + suffix + ".ipa");

                if (cbSource.SelectedIndex == 0)
                {
                    lblStatus.Text = "Сборка " + suffix + " IPA на Raspberry Pi и скачивание...";
                    string url = tbServerUrl.Text.Trim().TrimEnd('/') + "/api/v1/patch-ipa";
                    string key = tbApiKey.Text.Trim();
                    var payload = new Dictionary<string, object>
                    {
                        { "variant", selectedProfile },
                        { "displayName", name },
                        { "bundleId", bundle },
                        { "iconPreset", iconPreset },
                        { "pluginIds", selectedPlugins },
                        { "fgramDefaults", new Dictionary<string, object>
                            {
                                { "themeStyle", theme },
                                { "cancelSendDelayEnabled", chkCancelSend.Checked },
                                { "hideStoriesBar", chkHideStories.Checked },
                                { "showDeletedMessages", chkShowDeleted.Checked },
                                { "hideOnlineStatus", chkHideOnline.Checked },
                            }
                        }
                    };
                    await DownloadPostFileAsync(url, json.Serialize(payload), key, outFile, pct =>
                    {
                        if (InvokeRequired) BeginInvoke(new Action(() => progressBar.Value = Math.Max(5, Math.Min(100, pct))));
                        else progressBar.Value = Math.Max(5, Math.Min(100, pct));
                    });
                }
                else
                {
                    string src = tbLocalPath.Text.Trim();
                    if (!File.Exists(src)) throw new FileNotFoundException("Локальный IPA не найден");
                    lblStatus.Text = "Патчинг локального IPA...";
                    var defaults = new Dictionary<string, object>
                    {
                        { "themeStyle", theme },
                        { "cancelSendDelayEnabled", chkCancelSend.Checked },
                        { "hideStoriesBar", chkHideStories.Checked },
                        { "showDeletedMessages", chkShowDeleted.Checked },
                        { "hideOnlineStatus", chkHideOnline.Checked },
                        { "serverApiKey", tbApiKey.Text.Trim() },
                    };
                    await Task.Run(() => NativeIpaEngine.PatchIpa(src, outFile, selectedProfile, name, bundle, iconPreset, defaults, null));
                }

                progressBar.Value = 100;
                double mb = new FileInfo(outFile).Length / (1024.0 * 1024.0);
                lblStatus.Text = string.Format("Готово: {0} ({1:F1} МБ)", Path.GetFileName(outFile), mb);
                MessageBox.Show("Собран IPA:\n" + outFile, "Fgram Patcher", MessageBoxButtons.OK, MessageBoxIcon.Information);
            }
            catch (Exception ex)
            {
                progressBar.Value = 0;
                lblStatus.Text = "Ошибка: " + ex.Message;
                MessageBox.Show(ex.Message, "Ошибка сборки IPA", MessageBoxButtons.OK, MessageBoxIcon.Error);
            }
            finally { btnBuild.Enabled = true; }
        }

        private static async Task<string> HttpGetStringAsync(string url, string key)
        {
            var req = (HttpWebRequest)WebRequest.Create(url);
            req.Timeout = 10000;
            req.Headers["X-API-Key"] = key;
            using (var resp = await req.GetResponseAsync())
            using (var sr = new StreamReader(resp.GetResponseStream(), Encoding.UTF8))
                return await sr.ReadToEndAsync();
        }

        private static async Task<string> HttpPostStringAsync(string url, string body, string key)
        {
            var req = (HttpWebRequest)WebRequest.Create(url);
            req.Method = "POST";
            req.Timeout = 180000;
            req.ContentType = "application/json";
            req.Headers["X-API-Key"] = key;
            byte[] data = Encoding.UTF8.GetBytes(body);
            req.ContentLength = data.Length;
            using (var s = await req.GetRequestStreamAsync()) await s.WriteAsync(data, 0, data.Length);
            using (var resp = await req.GetResponseAsync())
            using (var sr = new StreamReader(resp.GetResponseStream(), Encoding.UTF8))
                return await sr.ReadToEndAsync();
        }

        private static async Task DownloadPostFileAsync(string url, string body, string key, string destFile, Action<int> onPct)
        {
            var req = (HttpWebRequest)WebRequest.Create(url);
            req.Method = "POST";
            req.Timeout = 300000;
            req.ContentType = "application/json";
            req.Headers["X-API-Key"] = key;
            byte[] data = Encoding.UTF8.GetBytes(body);
            req.ContentLength = data.Length;
            using (var s = await req.GetRequestStreamAsync()) await s.WriteAsync(data, 0, data.Length);

            string tmp = destFile + ".part";
            using (var resp = await req.GetResponseAsync())
            {
                long total = resp.ContentLength;
                long done = 0;
                byte[] buf = new byte[262144];
                using (var rs = resp.GetResponseStream())
                using (var fs = File.Create(tmp))
                {
                    int n;
                    while ((n = await rs.ReadAsync(buf, 0, buf.Length)) > 0)
                    {
                        await fs.WriteAsync(buf, 0, n);
                        done += n;
                        if (total > 0) onPct((int)(done * 100 / total));
                    }
                }
            }
            if (File.Exists(destFile)) File.Delete(destFile);
            File.Move(tmp, destFile);
        }
    }

    internal static class Program
    {
        [STAThread]
        private static int Main(string[] args)
        {
            if (args != null && args.Length >= 3 && args[0] == "--self-test")
            {
                var defs = new Dictionary<string, object> { { "themeStyle", "monochromeSystem" }, { "cancelSendDelayEnabled", true } };
                var plugins = new Dictionary<string, byte[]> { { "test.js", Encoding.UTF8.GetBytes("console.log(1);") } };
                NativeIpaEngine.PatchIpa(args[1], args[2], "lite", "FgramWin", "com.fgram.win", "white", defs, plugins);
                return 0;
            }
            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);
            Application.Run(new MainForm());
            return 0;
        }
    }
}
