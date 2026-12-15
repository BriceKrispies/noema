using System.Diagnostics;
using MediatR;
using Microsoft.Extensions.Logging;
using Quarry.Depot.Worker.Services;

namespace Quarry.Depot.Worker.Scheduling;

public record ScheduleRepair(int WorkOrderId, int AssetId) : IRequest<string>;

public class ScheduleRepairHandler : IRequestHandler<ScheduleRepair, string>
{
    private readonly IRepairScheduler _scheduler;
    private readonly IPublisher _publisher;

    public ScheduleRepairHandler(IRepairScheduler scheduler, IPublisher publisher)
    {
        _scheduler = scheduler;
        _publisher = publisher;
    }

    public async Task<string> Handle(ScheduleRepair request, CancellationToken ct)
    {
        var bay = _scheduler.AssignBay(request.AssetId);
        await _publisher.Publish(new BayAssigned(bay, request.AssetId), ct);
        return bay;
    }
}

/// <summary>Registered through Autofac RegisterGeneric (WorkerModule), not through AddMediatR.</summary>
public class ConsumerTimingBehavior<TRequest, TResponse> : IPipelineBehavior<TRequest, TResponse> where TRequest : notnull
{
    private readonly ILogger<ConsumerTimingBehavior<TRequest, TResponse>> _log;

    public ConsumerTimingBehavior(ILogger<ConsumerTimingBehavior<TRequest, TResponse>> log) => _log = log;

    public async Task<TResponse> Handle(TRequest request, RequestHandlerDelegate<TResponse> next, CancellationToken ct)
    {
        var watch = Stopwatch.StartNew();
        var response = await next();
        _log.LogDebug("{Request} handled in {Elapsed} ms", typeof(TRequest).Name, watch.ElapsedMilliseconds);
        return response;
    }
}
