using Microsoft.AspNetCore.Mvc;
using Quarry.Depot.Data.Sql;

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
    public IActionResult Withdraw(string partNumber, [FromQuery] int quantity)
    {
        _ledger.Withdraw(partNumber, quantity);
        return Ok(new { partNumber, count = _ledger.CountByStatus(0) });
    }
}
