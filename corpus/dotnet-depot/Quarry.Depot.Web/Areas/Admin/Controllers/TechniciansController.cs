using MediatR;
using Microsoft.AspNetCore.Mvc;
using Microsoft.EntityFrameworkCore;
using Quarry.Depot.Data;
using Quarry.Depot.Web.Mediator;

namespace Quarry.Depot.Web.Areas.Admin.Controllers;

// Conventional routing inside an area: "admin_technicians" and "areas" in Program.cs both reach it.
[Area("Admin")]
public class TechniciansController : Controller
{
    private readonly DepotContext _db;
    private readonly ISender _sender;

    public TechniciansController(DepotContext db, ISender sender)
    {
        _db = db;
        _sender = sender;
    }

    public async Task<IActionResult> Index(CancellationToken ct)
    {
        var rows = await _db.Technicians
            .Include(t => t.Certifications)
            .OrderBy(t => t.Name)
            .Select(t => new { t.Id, t.Name, Certifications = t.Certifications.Select(c => c.Code) })
            .ToListAsync(ct);
        return Json(rows);
    }

    [HttpPost]
    public async Task<IActionResult> ArchiveOrder(int id, CancellationToken ct)
    {
        // ArchiveWorkOrder has no handler: this send throws at run time.
        await _sender.Send(new ArchiveWorkOrder(id), ct);
        return Ok();
    }
}
