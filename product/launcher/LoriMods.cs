// Lori Mods launcher: starts the WPF application (app\LoriMods.ps1) with no console window.
// Copyright (C) 2026 Lori Mods - SPDX-License-Identifier: GPL-3.0-or-later
using System;
using System.Diagnostics;
using System.IO;
using System.Reflection;
using System.Windows.Forms;

[assembly: AssemblyTitle("Lori Mods")]
[assembly: AssemblyProduct("Lori Mods")]
[assembly: AssemblyDescription("Mazda Connect USB drive preparation")]
[assembly: AssemblyCopyright("Copyright (C) 2026 Lori Mods - GPL-3.0-or-later")]
[assembly: AssemblyVersion("1.0.0.0")]
[assembly: AssemblyFileVersion("1.0.0.0")]

static class Program
{
    [STAThread]
    static int Main()
    {
        string dir = AppDomain.CurrentDomain.BaseDirectory;
        string script = Path.Combine(dir, "app", "LoriMods.ps1");
        if (!File.Exists(script))
        {
            MessageBox.Show("Missing application file:\n" + script, "Lori Mods", MessageBoxButtons.OK, MessageBoxIcon.Error);
            return 1;
        }
        string powershell = Path.Combine(Environment.SystemDirectory, @"WindowsPowerShell\v1.0\powershell.exe");
        var start = new ProcessStartInfo(powershell,
            "-NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File \"" + script + "\"")
        {
            UseShellExecute = false,
            CreateNoWindow = true,
            WorkingDirectory = dir
        };
        try
        {
            Process.Start(start);
            return 0;
        }
        catch (Exception e)
        {
            MessageBox.Show("Lori Mods could not start:\n" + e.Message, "Lori Mods", MessageBoxButtons.OK, MessageBoxIcon.Error);
            return 1;
        }
    }
}
