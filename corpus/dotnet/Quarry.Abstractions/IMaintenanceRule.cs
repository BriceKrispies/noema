namespace Quarry.Abstractions;

/// <summary>
/// A maintenance rule. The service creates rules by reflection from the
/// <c>maintenance.rules</c> setting; a rule sees the database only through the store.
/// </summary>
public interface IMaintenanceRule
{
    /// <summary>Applies the rule and returns how many log rows it newly wrote.</summary>
    int Apply(IMaintenanceStore store);
}
