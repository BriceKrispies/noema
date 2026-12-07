using Quarry.Abstractions;

namespace Quarry.Rules
{
    /// <summary>Logs every class-3 tool whose reserved (not cancelled) minutes exceed the limit.</summary>
    [Rule("laser-hours")]
    public sealed class LaserHoursRule : IMaintenanceRule
    {
        private const int LimitMinutes = 600;
        private const int LaserClass = 3;

        public int Apply(IMaintenanceStore store)
        {
            var written = 0;
            foreach (var tool in store.Tools())
            {
                if (tool.ToolClass != LaserClass)
                {
                    continue;
                }

                var minutes = store.ReservedMinutes(tool.Id);
                if (minutes <= LimitMinutes)
                {
                    continue;
                }

                // Culture-sensitive on purpose: the decimal separator of the host decides what is stored.
                var hours = minutes / 60.0;
                var note = MaintenanceNote.At($"{tool.Name}: {hours.ToString()} h booked, limit {LimitMinutes / 60} h");
                if (store.WriteLog(tool.Id, GetType().FullName!, note))
                {
                    written++;
                }
            }

            return written;
        }
    }
}
