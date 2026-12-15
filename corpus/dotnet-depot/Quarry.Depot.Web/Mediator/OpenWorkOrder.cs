using System.ComponentModel.DataAnnotations;
using MediatR;
using Quarry.Depot.Data;
using Quarry.Depot.Data.Model;
using Quarry.Depot.Web.Services;

namespace Quarry.Depot.Web.Mediator;

public record OpenWorkOrder([property: Range(1, int.MaxValue)] int AssetId, [property: Required] string Fault, bool Urgent)
    : IRequest<int>, ICommand;

public class OpenWorkOrderHandler : IRequestHandler<OpenWorkOrder, int>
{
    private readonly IRepository<WorkOrder> _orders;
    private readonly IRepository<Asset> _assets;
    private readonly IClock _clock;
    private readonly IPublisher _publisher;
    private readonly ILogger<OpenWorkOrderHandler> _log;

    public OpenWorkOrderHandler(IRepository<WorkOrder> orders, IRepository<Asset> assets, IClock clock, IPublisher publisher,
        ILogger<OpenWorkOrderHandler> log)
    {
        _orders = orders;
        _assets = assets;
        _clock = clock;
        _publisher = publisher;
        _log = log;
    }

    public async Task<int> Handle(OpenWorkOrder request, CancellationToken ct)
    {
        var asset = await _assets.FindAsync(request.AssetId, ct)
            ?? throw new KeyNotFoundException($"asset {request.AssetId}");
        if (asset.Retired)
        {
            _log.LogWarning("Refused work order for retired asset {AssetId}", asset.Id);
            return -1;
        }

        var order = new WorkOrder { AssetId = asset.Id, Fault = request.Fault, OpenedUtc = _clock.UtcNow };
        try
        {
            await _orders.AddAsync(order, ct);
        }
        catch (Exception ex)
        {
            _log.LogError(ex, "Saving work order for asset {AssetId} failed", asset.Id);
            throw;
        }

        await _publisher.Publish(new WorkOrderOpened(order.Id, asset.Id, request.Fault, request.Urgent), ct);
        return order.Id;
    }
}
