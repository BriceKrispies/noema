using Quarry.Abstractions;

namespace Quarry.Rules;

/// <summary>Logs every retired tool that still has reservations which are not cancelled.</summary>
[Rule("retired-tools")]
public sealed class RetiredToolRule : IMaintenanceRule
{
    public int Apply(IMaintenanceStore store)
    {
        var written = 0;
        foreach (var tool in store.Tools())
        {
            if (!tool.Retired)
            {
                continue;
            }

            var open = store.OpenReservations(tool.Id);
            if (open == 0)
            {
                continue;
            }

            var note = MaintenanceNote.At($"retired tool still has {open} active reservation(s)");
            if (store.WriteLog(tool.Id, GetType().FullName ?? nameof(RetiredToolRule), note))
            {
                written++;
            }
        }

        return written;
    }
}
