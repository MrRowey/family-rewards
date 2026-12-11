// Hosted CI only. Uses the Windows inbox KM-TEST loopback driver.
using System;
using System.ComponentModel;
using System.Runtime.InteropServices;
using System.Text;

public static class LhvLanFixtureDevice
{
    [StructLayout(LayoutKind.Sequential)]
    private struct DeviceInfo
    {
        public int Size;
        public Guid ClassGuid;
        public uint DeviceInstance;
        public IntPtr Reserved;
    }

    [DllImport("setupapi.dll", SetLastError = true)]
    private static extern IntPtr SetupDiCreateDeviceInfoList(ref Guid classGuid, IntPtr parent);

    [DllImport("setupapi.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern bool SetupDiCreateDeviceInfo(IntPtr set, string name, ref Guid classGuid,
        string description, IntPtr parent, uint flags, ref DeviceInfo device);

    [DllImport("setupapi.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern bool SetupDiSetDeviceRegistryProperty(IntPtr set, ref DeviceInfo device,
        uint property, byte[] buffer, uint length);

    [DllImport("setupapi.dll", SetLastError = true)]
    private static extern bool SetupDiCallClassInstaller(uint function, IntPtr set, ref DeviceInfo device);

    [DllImport("setupapi.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern bool SetupDiGetDeviceInstanceId(IntPtr set, ref DeviceInfo device,
        StringBuilder id, uint capacity, out uint required);

    [DllImport("setupapi.dll", SetLastError = true)]
    private static extern bool SetupDiDestroyDeviceInfoList(IntPtr set);

    [DllImport("newdev.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern bool UpdateDriverForPlugAndPlayDevices(IntPtr parent, string hardwareId,
        string inf, uint flags, out bool rebootRequired);

    private static void Check(bool ok, string operation)
    {
        if (ok) return;
        int error = Marshal.GetLastWin32Error();
        throw new Win32Exception(error, operation + " (Windows error " + error + ")");
    }

    public static string Create(string inf)
    {
        const uint generateId = 1, hardwareIdProperty = 1, register = 0x19, remove = 5;
        const uint nonInteractive = 4;
        var network = new Guid("4d36e972-e325-11ce-bfc1-08002be10318");
        IntPtr set = SetupDiCreateDeviceInfoList(ref network, IntPtr.Zero);
        Check(set != new IntPtr(-1), "Creating the fixture device list failed");
        var info = new DeviceInfo { Size = Marshal.SizeOf(typeof(DeviceInfo)) };
        bool registered = false;
        try
        {
            Check(SetupDiCreateDeviceInfo(set, "Net", ref network, "LHV CI isolated network", IntPtr.Zero,
                generateId, ref info), "Creating the fixture network device failed");
            byte[] ids = Encoding.Unicode.GetBytes("*MSLOOP\0\0");
            Check(SetupDiSetDeviceRegistryProperty(set, ref info, hardwareIdProperty, ids, (uint)ids.Length),
                "Setting the fixture hardware ID failed");
            Check(SetupDiCallClassInstaller(register, set, ref info), "Registering the fixture device failed");
            registered = true;
            var id = new StringBuilder(256);
            uint required;
            Check(SetupDiGetDeviceInstanceId(set, ref info, id, (uint)id.Capacity, out required),
                "Reading back the fixture device instance failed");
            bool reboot;
            Check(UpdateDriverForPlugAndPlayDevices(IntPtr.Zero, "*MSLOOP", inf, nonInteractive, out reboot),
                "Installing the inbox loopback driver failed");
            if (reboot) throw new InvalidOperationException("Loopback device unexpectedly requires a reboot");
            return id.ToString();
        }
        catch
        {
            if (registered) SetupDiCallClassInstaller(remove, set, ref info);
            throw;
        }
        finally { SetupDiDestroyDeviceInfoList(set); }
    }
}
