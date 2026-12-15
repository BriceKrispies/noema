using System.Configuration;

namespace Quarry.Depot.Worker;

/// <summary>Read once from App.config (copied to Quarry.Depot.Worker.dll.config by the build).</summary>
public sealed class WorkerSettings
{
    public string SupplierUrl { get; init; } = "";
    public string ReorderQueue { get; init; } = "";
    public string EscalationPager { get; init; } = "";
    public string[] CountBins { get; init; } = Array.Empty<string>();
    public string DepotDb { get; init; } = "";

    // Any appSettings key, named by the caller: the key is a run-time string.
    public string this[string key] => ConfigurationManager.AppSettings[key] ?? "";

    public static WorkerSettings Load() => new()
    {
        SupplierUrl = ConfigurationManager.AppSettings["Depot.SupplierUrl"] ?? "",
        ReorderQueue = ConfigurationManager.AppSettings["Depot.ReorderQueue"] ?? "parts-reorder",
        EscalationPager = ConfigurationManager.AppSettings.Get("Depot.EscalationPager") ?? "",
        CountBins = (ConfigurationManager.AppSettings["Depot.CountBins"] ?? "").Split(';', StringSplitOptions.RemoveEmptyEntries),
        DepotDb = ConfigurationManager.ConnectionStrings["DepotDb"]?.ConnectionString ?? "",
    };
}
