using Microsoft.AspNetCore.Mvc;
using Quarry.Depot.Data.Sql;
using Quarry.Depot.Web.Mediator;

namespace Quarry.Depot.Web.Areas.Admin.Controllers;

// An area controller with attribute routes: the area does not add a prefix, the [Route] does.
[Area("Admin")]
[Route("admin/stock")]
public class StockController : Controller
{
    private readonly PartsLedger _ledger;

    public StockController(PartsLedger ledger) => _ledger = ledger;

    [HttpGet("sorted/{column}")]
    public IActionResult Sorted(string column) => Json(_ledger.ListSorted(column));

    [HttpPost("reorder/{partNumber}")]
    public IActionResult Reorder(string partNumber, [FromQuery] int quantity = 10)
    {
        _ledger.Reorder(partNumber, quantity);
        return Accepted();
    }

    [HttpPost("withdraw/{partNumber}")]
    public async Task<IActionResult> Withdraw(string partNumber, [FromQuery] int quantity, [FromServices] AssetEvents events,
        CancellationToken ct)
    {
        _ledger.Withdraw(partNumber, quantity);
        // Published through a parameter typed object.
        await events.RelayUntyped(new StockCounted(partNumber, _ledger.OnHand(partNumber)), ct);
        return Ok(new { partNumber, count = _ledger.CountByStatus(0) });
    }
}
