using System;
using System.Diagnostics;
using System.IO;
using System.Windows.Forms;

namespace FgramPatcher
{
    static class Program
    {
        [STAThread]
        static int Main(string[] args)
        {
            string baseDir = AppDomain.CurrentDomain.BaseDirectory;
            string scriptPath = Path.Combine(baseDir, "fgram_patcher.py");
            if (!File.Exists(scriptPath))
            {
                MessageBox.Show(
                    "Не найден файл fgram_patcher.py рядом с Fgram Patcher.exe.",
                    "Fgram Patcher",
                    MessageBoxButtons.OK,
                    MessageBoxIcon.Error
                );
                return 1;
            }

            string pythonExe = FindPython();
            if (pythonExe == null)
            {
                MessageBox.Show(
                    "Для работы локального патчера требуется Python 3.10+.\nТакже патчер доступен прямо в браузере iPhone по адресу Raspberry Pi (http://192.168.1.159:8890).",
                    "Fgram Patcher",
                    MessageBoxButtons.OK,
                    MessageBoxIcon.Warning
                );
                return 2;
            }

            string forwarded = args != null && args.Length > 0 ? " " + string.Join(" ", args) : "";
            var psi = new ProcessStartInfo
            {
                FileName = pythonExe,
                Arguments = "\"" + scriptPath + "\"" + forwarded,
                WorkingDirectory = baseDir,
                UseShellExecute = false,
                CreateNoWindow = true
            };

            try
            {
                var proc = Process.Start(psi);
                if (proc == null)
                {
                    MessageBox.Show("Не удалось запустить Fgram Patcher.", "Fgram Patcher", MessageBoxButtons.OK, MessageBoxIcon.Error);
                    return 3;
                }
                proc.WaitForExit();
                return proc.ExitCode;
            }
            catch (Exception ex)
            {
                MessageBox.Show("Ошибка запуска Fgram Patcher: " + ex.Message, "Fgram Patcher", MessageBoxButtons.OK, MessageBoxIcon.Error);
                return 4;
            }
        }

        static string FindPython()
        {
            string[] direct = { "pythonw", "python", "py" };
            string pathEnv = Environment.GetEnvironmentVariable("PATH") ?? "";
            foreach (string exeName in direct)
            {
                foreach (string dir in pathEnv.Split(';'))
                {
                    if (string.IsNullOrWhiteSpace(dir)) continue;
                    string candidate = Path.Combine(dir.Trim(), exeName + ".exe");
                    if (File.Exists(candidate))
                    {
                        return candidate;
                    }
                }
            }
            string localPy = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), @"Programs\Python\Python311\pythonw.exe");
            if (File.Exists(localPy)) return localPy;
            return null;
        }
    }
}
