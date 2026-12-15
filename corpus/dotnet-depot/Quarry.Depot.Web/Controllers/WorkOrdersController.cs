using MediatR;
using Microsoft.AspNetCore.Mvc;
using Quarry.Depot.Data.Sql;
using Quarry.Depot.Web.Mediator;
using Quarry.Depot.Web.Models;

namespace Quarry.Depot.Web.Controllers;

[Route("work-orders")]
public class WorkOrdersController : Controller
{
    private readonly IMediator _mediator;
    private readonly StockReports _reports;

    public WorkOrdersController(IMediator mediator, StockReports reports)
    {
        _mediator = mediator;
        _reports = reports;
    }

    [HttpGet("{id:int}")]
    public async Task<IActionResult> Details(int id, CancellationToken ct)
    {
        var view = await _mediator.Send(new GetWorkOrder(id), ct);
        return view is null ? NotFound() : Json(view);
    }

    [HttpPost("")]
    public async Task<IActionResult> Open([FromBody] OpenWorkOrderForm form, CancellationToken ct)
    {
        if (!ModelState.IsValid)
        {
            return BadRequest(ModelState);
        }
        var id = await _mediator.Send(new OpenWorkOrder(form.AssetId, form.Fault, form.Urgent), ct);
        return id < 0 ? Conflict() : CreatedAtAction(nameof(Details), new { id }, new { id });
    }

    [HttpPost("{id:int}/close")]
    public async Task<IActionResult> Close(int id, CancellationToken ct) =>
        await _mediator.Send(new CloseWorkOrder(id), ct) ? Ok() : NotFound();

    [HttpPost("{id:int}/assign")]
    public IActionResult Assign(int id, [FromForm] AssignTechnicianForm form) =>
        _reports.AssignTechnician(id, form.TechnicianId) == 1 ? Ok() : NotFound();

    [HttpGet("overdue/{days:int=14}")]
    public async Task<IActionResult> Overdue(int days) => Json(await _reports.OverdueAsync(days));
}
