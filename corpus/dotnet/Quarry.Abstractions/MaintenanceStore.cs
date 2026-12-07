namespace Quarry.Abstractions
{
    public sealed record ToolFact(long Id, string Name, int ToolClass, bool Retired);

    /// <summary>
    /// What a rule may ask of the database. Implemented by the service.
    /// <see cref="WriteLog"/> writes at most one row per (tool, rule, UTC date) and reports whether it wrote.
    /// </summary>
    public interface IMaintenanceStore
    {
        IReadOnlyList<ToolFact> Tools();

        /// <summary>Minutes of reservations that are not cancelled.</summary>
        long ReservedMinutes(long toolId);

        /// <summary>Count of reservations that are not cancelled.</summary>
        long OpenReservations(long toolId);

        bool WriteLog(long toolId, string rule, string note);
    }
}
