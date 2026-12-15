using Quarry.Depot.Data;
using Quarry.Depot.Data.Model;
using Quarry.Depot.Web.Services;

namespace Quarry.Depot.Web.Endpoints;

public static class PartsEndpoints
{
    public static IEndpointRouteBuilder MapPartsEndpoints(this IEndpointRouteBuilder app)
    {
        var parts = app.MapGroup("/api/parts")
            .AddEndpointFilter(async (context, next) =>
            {
                var log = context.HttpContext.RequestServices.GetRequiredService<ILogger<PartsCatalog>>();
                log.LogDebug("parts endpoint {Path}", context.HttpContext.Request.Path);
                return await next(context);
            });

        parts.MapGet("/{id:int}", async (int id, IPartsCatalog catalog, CancellationToken ct) =>
            await catalog.FindAsync(id, ct) is { } part ? Results.Ok(part) : Results.NotFound());

        parts.MapGet("/stock/{partNumber}", (string partNumber, IPartsCatalog catalog) =>
            Results.Ok(new { partNumber, onHand = catalog.OnHand(partNumber) }));

        parts.MapPost("/", CreatePart);

        // A nested group: its templates are /api/parts/shortages/...
        var shortages = parts.MapGroup("/shortages");
        shortages.MapGet("/", (IPartsCatalog catalog) => catalog.Shortages());
        shortages.MapPost("/check", CheckShortages);

        return app;
    }

    // A method group handler rather than a lambda.
    private static async Task<IResult> CreatePart(Part part, IRepository<Part> repository, CancellationToken ct)
    {
        await repository.AddAsync(part, ct);
        return Results.Created($"/api/parts/{part.Id}", part);
    }

    private static IResult CheckShortages(ReorderPolicy policy, IPartsCatalog catalog)
    {
        var flagged = new List<string>();
        policy.Low += (partNumber, _) => flagged.Add(partNumber);
        foreach (var level in catalog.Shortages())
        {
            policy.Check(new Part { PartNumber = level.PartNumber, OnHand = level.OnHand, ReorderLevel = level.ReorderLevel });
        }
        return Results.Ok(flagged);
    }
}
