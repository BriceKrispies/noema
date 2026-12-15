using System.Dynamic;
using System.Reflection;
using Quarry.Depot.Data.Sql;

namespace Quarry.Depot.Web.Diagnostics;

/// <summary>Loads the report formatter named in configuration. Nothing references the formatter type statically.</summary>
public class ReportPluginLoader
{
    private readonly IConfiguration _config;
    private readonly ILogger<ReportPluginLoader> _log;

    public ReportPluginLoader(IConfiguration config, ILogger<ReportPluginLoader> log)
    {
        _config = config;
        _log = log;
    }

    public string Render(IEnumerable<PartLevel> rows)
    {
        var typeName = _config["Depot:Plugins:ReportFormatter"];
        var type = typeName is null ? null : Type.GetType(typeName, throwOnError: false);
        if (type is null)
        {
            _log.LogWarning("Report formatter {TypeName} not found", typeName);
            return "";
        }

        var formatter = Activator.CreateInstance(type);
        var render = type.GetMethod("Render", BindingFlags.Public | BindingFlags.Instance);
        return render?.Invoke(formatter, new object[] { rows }) as string ?? "";
    }

    // dynamic: member names are bound at run time.
    public static string Summary(IEnumerable<PartLevel> rows)
    {
        dynamic summary = new ExpandoObject();
        summary.Count = 0;
        summary.Short = 0;
        foreach (var row in rows)
        {
            summary.Count += 1;
            summary.Short += row.ReorderLevel - row.OnHand;
        }
        return $"{summary.Count} parts, {summary.Short} units short";
    }
}

/// <summary>Constructed only by reflection from the Depot:Plugins:ReportFormatter setting.</summary>
public class CsvReportFormatter
{
    public string Render(IEnumerable<PartLevel> rows) =>
        string.Join("\n", rows.Select(r => $"{r.PartNumber},{r.OnHand},{r.ReorderLevel}"));
}
