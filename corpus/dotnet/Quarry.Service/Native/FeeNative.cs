using System.Reflection;
using System.Runtime.InteropServices;
using System.Text;

namespace Quarry.Service.Native;

// Binds the quarry_fees cdylib. The path comes from QUARRY_FEE_LIB; the resolver below
// hands the loaded handle to every import that names "quarry_fees".
public static unsafe partial class FeeNative
{
    private const string LibName = "quarry_fees";

    private static IntPtr _handle;

    public static bool Available => _handle != IntPtr.Zero;

    public static void Install()
    {
        var path = Environment.GetEnvironmentVariable("QUARRY_FEE_LIB");
        if (!string.IsNullOrEmpty(path) && NativeLibrary.TryLoad(path, out var handle))
        {
            _handle = handle;
        }

        NativeLibrary.SetDllImportResolver(typeof(FeeNative).Assembly, Resolve);
    }

    public static long Quote(uint toolClass, uint minutes, uint tier, uint flags) =>
        quarry_fee_quote(toolClass, minutes, tier, flags);

    // quarry_fee_version returns a static const char*. It must never be freed.
    public static string? VersionOrNull()
    {
        if (!Available)
        {
            return null;
        }

        var pointer = NativeVersion();
        return pointer == IntPtr.Zero ? null : Marshal.PtrToStringUTF8(pointer);
    }

    // Explain writes into a buffer and returns the full length; retry with a buffer that big when it was too small.
    public static string Explain(uint toolClass, uint minutes, uint tier, uint flags)
    {
        int needed;
        Span<byte> small = stackalloc byte[256];
        fixed (byte* p = small)
        {
            needed = (int)quarry_fee_explain(toolClass, minutes, tier, flags, p, (nuint)small.Length);
            if (needed <= small.Length)
            {
                return Encoding.UTF8.GetString(small[..needed]);
            }
        }

        var big = new byte[needed];
        fixed (byte* p = big)
        {
            var written = (int)quarry_fee_explain(toolClass, minutes, tier, flags, p, (nuint)big.Length);
            return Encoding.UTF8.GetString(big, 0, Math.Min(written, big.Length));
        }
    }

    private static IntPtr Resolve(string name, Assembly assembly, DllImportSearchPath? searchPath) =>
        name == LibName && _handle != IntPtr.Zero ? _handle : IntPtr.Zero;

    [LibraryImport(LibName)]
    private static partial long quarry_fee_quote(uint toolClass, uint minutes, uint tier, uint flags);

    [DllImport(LibName, EntryPoint = "quarry_fee_version", CallingConvention = CallingConvention.Cdecl)]
    private static extern IntPtr NativeVersion();

    [DllImport(LibName, EntryPoint = "quarry_fee_explain", CallingConvention = CallingConvention.Cdecl)]
    private static extern nuint quarry_fee_explain(uint toolClass, uint minutes, uint tier, uint flags, byte* buf, nuint len);
}
