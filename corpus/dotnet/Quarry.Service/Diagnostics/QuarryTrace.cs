namespace Quarry.Service.Diagnostics
{
    public static partial class QuarryTrace
    {
        // Debug-only: in Release the partial method has no implementation and its calls are removed.
        static partial void Emit(string message);

        public static void Write(string message) => Emit(message);

#if DEBUG
        static partial void Emit(string message) => Console.WriteLine("[dotnet] " + message);
#endif
    }
}
