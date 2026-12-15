using Microsoft.AspNetCore.Mvc;
using Quarry.Depot.Data;
using Quarry.Depot.Data.Model;
using Quarry.Depot.Web.Filters;
using Quarry.Depot.Web.Mediator;
using Quarry.Depot.Web.Services;

namespace Quarry.Depot.Web.Controllers;

[ApiController]
[Route("api/[controller]")]
[RequireDepotKey]
public class AssetsController : ControllerBase
{
    private readonly IRepository<Asset> _assets;
    private readonly WorkOrderQueries _queries;
    private readonly DepotContext _db;

    public AssetsController(IRepository<Asset> assets, WorkOrderQueries queries, DepotContext db)
    {
        _assets = assets;
        _queries = queries;
        _db = db;
    }

    [HttpGet("{id:int}", Name = "GetAsset")]
    public async Task<ActionResult<Asset>> Get(int id, CancellationToken ct) =>
        await _assets.FindAsync(id, ct) is { } asset ? asset : NotFound();

    // The leading ~ discards the controller prefix: the template is /api/service-due.
    [HttpGet("~/api/service-due")]
    public Task<List<PoweredTool>> ServiceDue([FromQuery] int hours = 200, CancellationToken ct = default) =>
        _queries.DueForServiceAsync(hours, ct);

    [HttpPost("powered")]
    public async Task<IActionResult> AddPowered(PoweredTool tool, CancellationToken ct)
    {
        await _assets.AddAsync(tool, ct);
        return CreatedAtRoute("GetAsset", new { id = tool.Id }, tool);
    }

    [HttpPut("{id:int}/retire")]
    public async Task<IActionResult> Retire(int id, [FromQuery] string reason, [FromServices] IClock clock,
        [FromServices] AssetEvents events, CancellationToken ct)
    {
        var asset = await _db.Assets.FindAsync(new object[] { id }, ct);
        if (asset is null)
        {
            return NotFound();
        }
        asset.Retired = true;
        await _db.SaveChangesAsync(ct);
        await events.Retired(id, reason, ct);
        return Ok(new { id, retiredAt = clock.UtcNow });
    }

    // Publishes the base notification through a parameter typed INotification.
    [HttpPut("{id:int}/inspect")]
    public async Task<IActionResult> Inspect(int id, [FromServices] AssetEvents events, CancellationToken ct)
    {
        await events.Relay(new AssetNotification(id), ct);
        return NoContent();
    }

    [AcceptVerbs("GET", "HEAD", Route = "{id:int}/exists")]
    public async Task<IActionResult> Exists(int id, CancellationToken ct) =>
        await _assets.FindAsync(id, ct) is null ? NotFound() : NoContent();
}
