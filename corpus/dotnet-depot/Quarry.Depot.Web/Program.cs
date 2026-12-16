using MassTransit;
using Microsoft.EntityFrameworkCore;
using Quarry.Depot.Data;
using Quarry.Depot.Data.Sql;
using Quarry.Depot.Web.Diagnostics;
using Quarry.Depot.Web.Endpoints;
using Quarry.Depot.Web.Filters;
using Quarry.Depot.Web.Mediator;
using Quarry.Depot.Web.Services;
using Serilog;

Log.Logger = new LoggerConfiguration()
    .MinimumLevel.Information()
    .WriteTo.Console()
    .CreateLogger();

var builder = WebApplication.CreateBuilder(args);
builder.Logging.ClearProviders();
builder.Logging.AddSerilog(Log.Logger, dispose: true);

var config = builder.Configuration;
var connectionString = config.GetConnectionString("Depot") ?? throw new InvalidOperationException("ConnectionStrings:Depot is not set");
var reorderThreshold = config.GetValue<int>("Depot:ReorderThreshold");

builder.Services.AddDbContext<DepotContext>(options => options.UseSqlServer(connectionString));
builder.Services.AddScoped(typeof(IRepository<>), typeof(EfRepository<>));
builder.Services.AddScoped<WorkOrderQueries>();
builder.Services.AddScoped<IPartsCatalog, PartsCatalog>();
builder.Services.AddTransient<IClock, SystemClock>();
builder.Services.AddSingleton<IQuoteFormatter>(_ => new QuoteFormatter(config["Depot:Currency"] ?? "USD"));
builder.Services.AddSingleton(sp => new PartsLedger(connectionString, sp.GetRequiredService<ILogger<PartsLedger>>()));
builder.Services.AddSingleton(new StockReports(connectionString));
builder.Services.AddSingleton(_ => new QuoteCache(config["Depot:QuoteCachePath"]!));
builder.Services.AddSingleton(new ReorderPolicy(reorderThreshold));
builder.Services.AddScoped<AuditActionFilter>();
builder.Services.AddScoped<ReportPluginLoader>();
builder.Services.AddScoped<AssetEvents>();

builder.Services.AddDepotMediator();

builder.Services.AddMassTransit(bus =>
{
    bus.UsingInMemory((context, cfg) => cfg.ConfigureEndpoints(context));
});

builder.Services.AddControllersWithViews(options => options.Filters.AddService<AuditActionFilter>());

var app = builder.Build();

app.UseRouting();

app.MapControllerRoute(
    name: "areas",
    pattern: "{area:exists}/{controller=Home}/{action=Index}/{id?}");
app.MapAreaControllerRoute(
    name: "admin_technicians",
    areaName: "Admin",
    pattern: "admin/staff/{action=Index}/{id?}",
    defaults: new { controller = "Technicians" });
app.MapControllerRoute(
    name: "default",
    pattern: "{controller=Home}/{action=Index}/{id?}");

app.MapPartsEndpoints();
app.MapGet("/health", () => Results.Ok(new { ok = true, service = "depot-web" }));

try
{
    app.Run();
}
catch (Exception ex)
{
    Log.Fatal(ex, "Depot web host stopped");
    throw;
}
finally
{
    Log.CloseAndFlush();
}
