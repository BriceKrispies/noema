using System.Runtime.CompilerServices;

namespace Quarry.Abstractions
{
    /// <summary>
    /// Builds the note text stored in maintenance_logs. The caller's source position is captured
    /// by the compiler and becomes stored data, on purpose.
    /// </summary>
    public static class MaintenanceNote
    {
        public static string At(string text, [CallerFilePath] string file = "", [CallerLineNumber] int line = 0)
            => $"{text} [{file}:{line}]";
    }
}
