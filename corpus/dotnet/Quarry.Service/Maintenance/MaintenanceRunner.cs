using System.Runtime.Loader;
using Quarry.Service.Diagnostics;
using Quarry.Service.Http;

namespace Quarry.Service.Maintenance;

public static class MaintenanceRunner
{
    private static string _rulesDir = AppContext.BaseDirectory;

    public static void InstallAssemblyResolver(string rulesDir)
    {
        _rulesDir = rulesDir;
        AssemblyLoadContext.Default.Resolving += ResolveFromRulesDir;
    }

    public static async Task<IResult> RunAsync(string connString)
    {
        await using var conn = new SqliteConnection(connString);
        await conn.OpenAsync();

        var settings = (await conn.QueryAsync<SettingsRow>("SELECT key, value FROM settings"))
            .ToDictionary(s => s.Key, s => s.Value);
        var specs = settings.GetValueOrDefault("maintenance.rules", string.Empty)
            .Split(';', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries);
        QuarryTrace.Write("maintenance rules " + QueryParsing.Shape(specs));

        var store = new SqliteMaintenanceStore(conn);
        var results = new List<RuleResult>();
        foreach (var spec in specs)
        {
            var type = ResolveRule(spec);
            if (type is null || type.GetCustomAttribute<RuleAttribute>() is null)
            {
                results.Add(new RuleResult(spec, 0));
                continue;
            }

            if (Activator.CreateInstance(type) is not IMaintenanceRule rule)
            {
                results.Add(new RuleResult(type.FullName!, 0));
                continue;
            }

            results.Add(new RuleResult(type.FullName!, rule.Apply(store)));
        }

        AuditRunAsync(connString, results.Count);
        return Results.Ok(results);
    }

    private static Assembly? ResolveFromRulesDir(AssemblyLoadContext context, AssemblyName name)
    {
        var path = Path.Combine(_rulesDir, name.Name + ".dll");
        return File.Exists(path) ? context.LoadFromAssemblyPath(path) : null;
    }

    private static Type? ResolveRule(string spec)
    {
        try
        {
            return Type.GetType(spec);
        }
        catch (Exception)
        {
            // A rule that cannot be loaded is reported as written 0; the reason is not kept.
        }

        return null;
    }

    // Fire-and-forget audit row. async void: an exception here is not observed by the caller.
    private static async void AuditRunAsync(string connString, int ruleCount)
    {
        await using var conn = new SqliteConnection(connString);
        await conn.OpenAsync();
        var payload = $$"""{"rules": {{ruleCount}}}""";
        await conn.ExecuteAsync("INSERT INTO audit_events (kind, payload) VALUES ('maintenance.run', @payload)", new { payload });
    }
}
