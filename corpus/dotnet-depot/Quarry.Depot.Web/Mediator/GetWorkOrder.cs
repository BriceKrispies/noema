using MediatR;
using Quarry.Depot.Data;

namespace Quarry.Depot.Web.Mediator;

public record WorkOrderView(int Id, string Asset, string Fault, string Status, string? Technician, IReadOnlyList<string> Parts);

public record GetWorkOrder(int Id) : IRequest<WorkOrderView?>;

public class GetWorkOrderHandler : IRequestHandler<GetWorkOrder, WorkOrderView?>
{
    private readonly WorkOrderQueries _queries;

    public GetWorkOrderHandler(WorkOrderQueries queries) => _queries = queries;

    public async Task<WorkOrderView?> Handle(GetWorkOrder request, CancellationToken ct)
    {
        var order = await _queries.LoadAsync(request.Id, ct);
        return order is null
            ? null
            : new WorkOrderView(order.Id, order.Asset.Name, order.Fault, order.Status.ToString(), order.Technician?.Name,
                order.Parts.Select(p => p.PartNumber).ToList());
    }
}

public record CloseWorkOrder(int Id) : IRequest<bool>, ICommand;

public class CloseWorkOrderHandler : IRequestHandler<CloseWorkOrder, bool>
{
    private readonly WorkOrderQueries _queries;

    public CloseWorkOrderHandler(WorkOrderQueries queries) => _queries = queries;

    public async Task<bool> Handle(CloseWorkOrder request, CancellationToken ct) => await _queries.CloseAsync(request.Id, ct) > 0;
}

/// <summary>Sent by the admin area, but no handler is registered for it: the send fails at run time.</summary>
public record ArchiveWorkOrder(int Id) : IRequest, ICommand;
