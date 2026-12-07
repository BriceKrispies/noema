using System.Text.Json;
using System.Text.Json.Serialization;
using Quarry.Service.Diagnostics;
using Quarry.Service.Http;
using Quarry.Service.Maintenance;
using Quarry.Service.Native;
using Quarry.Service.Quote;
using Quarry.Service.Reports;

#region Startup

// Dapper maps snake_case columns onto the generated records (tool_class -> ToolClass).
DefaultTypeMap.MatchNamesWithUnderscores = true;

var builder = WebApplication.CreateBuilder(args);

var port = Environment.GetEnvironmentVariable("QUARRY_DOTNET_PORT") ?? "7411";
builder.WebHost.UseUrls($"http://127.0.0.1:{port}");

// Minimal API answers use System.Text.Json with camelCase. The report endpoints use Newtonsoft.Json instead.
builder.Services.ConfigureHttpJsonOptions(options =>
{
    options.SerializerOptions.PropertyNamingPolicy = JsonNamingPolicy.CamelCase;
    options.SerializerOptions.DefaultIgnoreCondition = JsonIgnoreCondition.Never;
});

// Any origin, on purpose: the Rust server's pages call this service from the browser.
builder.Services.AddCors(options =>
    options.AddDefaultPolicy(policy => policy.AllowAnyOrigin().AllowAnyMethod().AllowAnyHeader()));

var app = builder.Build();
app.UseCors();

var dbPath = Environment.GetEnvironmentVariable("QUARRY_DB") ?? "./quarry.db";
var connString = $"Data Source={dbPath}";
var rulesDir = Environment.GetEnvironmentVariable("QUARRY_RULES_DIR") ?? AppContext.BaseDirectory;

FeeNative.Install();
MaintenanceRunner.InstallAssemblyResolver(rulesDir);
QuarryTrace.Write("db=" + dbPath + " rules=" + rulesDir);

#endregion

#region Endpoints

app.MapGet("/health", () => Results.Ok(new
{
    ok = true,
    service = "dotnet",
    feeVersion = FeeNative.VersionOrNull(),
}));

app.MapGet("/quote", (HttpRequest request) =>
{
    if (!QueryParsing.TryFeeInputs(request.Query, out var inputs, out var error))
    {
        return Results.UnprocessableEntity(new ApiError(error!, -9));
    }

    if (!FeeNative.Available)
    {
        return Results.StatusCode(503);
    }

    var cents = QuoteCache.GetOrQuote(inputs);
    return cents < 0
        ? Results.UnprocessableEntity(new ApiError(FeeNative.Explain(inputs.ToolClass, inputs.Minutes, inputs.Tier, inputs.Flags), cents))
        : Results.Ok(new QuoteBody(cents));
});

app.MapGet("/reports/utilization", (HttpRequest request) => UtilizationReport.RunAsync(connString, request.Query));

app.MapGet("/reports/fees/{memberId:long}", (long memberId) => FeeReports.ForMemberAsync(connString, memberId));

app.MapPost("/maintenance/run", () => MaintenanceRunner.RunAsync(connString));

#endregion

#if DEBUG
QuarryTrace.Write("debug build: endpoints mapped");
#endif

app.Run();
