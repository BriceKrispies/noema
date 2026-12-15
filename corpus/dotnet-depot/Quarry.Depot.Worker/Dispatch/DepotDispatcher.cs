using MassTransit;
using Microsoft.Extensions.Logging;
using Quarry.Depot.Contracts;
using Quarry.Depot.Worker.Scheduling;
using Quarry.Depot.Worker.Services;

namespace Quarry.Depot.Worker.Dispatch;

/// <summary>One pass of the worker's own outgoing traffic, run from Main.</summary>
public class DepotDispatcher
{
    private readonly IPublishEndpoint _publish;
    private readonly MediatR.IPublisher _mediator;
    private readonly ISendEndpointProvider _send;
    private readonly WorkerSettings _settings;
    private readonly IOutbox<InventoryCounted> _outbox;
    private readonly ILogger<DepotDispatcher> _log;

    public DepotDispatcher(IPublishEndpoint publish, MediatR.IPublisher mediator, ISendEndpointProvider send, WorkerSettings settings,
        IOutbox<InventoryCounted> outbox, ILogger<DepotDispatcher> log)
    {
        _publish = publish;
        _mediator = mediator;
        _send = send;
        _settings = settings;
        _outbox = outbox;
        _log = log;
    }

    public async Task RunOnceAsync(bool count, CancellationToken ct)
    {
        if (count)
        {
            foreach (var bin in _settings.CountBins)
            {
                _outbox.Add(new InventoryCounted(bin, 0));
            }
        }
        foreach (var counted in _outbox.Drain())
        {
            await Forward(counted, ct);
        }

        // In-process notification with no handler: the publish does nothing.
        await _mediator.Publish(new BayIdle("north"), ct);

        await Forward(new RepairCancelled(Guid.NewGuid(), DateTime.UtcNow, WorkOrderId: 0), ct);

        var endpoint = await _send.GetSendEndpoint(new Uri($"queue:{_settings.ReorderQueue}"));
        await endpoint.Send(new ReorderParts("BLADE-10", 4, Urgent: false), ct);
        _log.LogInformation("Dispatched to {Queue}, supplier {Supplier}", _settings.ReorderQueue, _settings["Depot.SupplierUrl"]);
    }

    // Generic forwarder: what it publishes is fixed by each call site's type argument.
    public Task Forward<T>(T message, CancellationToken ct) where T : class => _publish.Publish(message, ct);
}
