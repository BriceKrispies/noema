using MassTransit;
using MediatR;
using Quarry.Depot.Contracts;
using Quarry.Depot.Data.Sql;
using Quarry.Depot.Web.Services;

namespace Quarry.Depot.Web.Mediator;

/// <summary>An in-process notification; both handlers below receive it.</summary>
public record WorkOrderOpened(int WorkOrderId, int AssetId, string Fault, bool Urgent) : INotification;

/// <summary>Turns the in-process notification into a bus message for the worker.</summary>
public class PublishRepairRequest : INotificationHandler<WorkOrderOpened>
{
    private readonly IPublishEndpoint _bus;
    private readonly IClock _clock;
    private readonly ILogger<PublishRepairRequest> _log;

    public PublishRepairRequest(IPublishEndpoint bus, IClock clock, ILogger<PublishRepairRequest> log)
    {
        _bus = bus;
        _clock = clock;
        _log = log;
    }

    public Task Handle(WorkOrderOpened notification, CancellationToken ct)
    {
        _log.LogInformation("notified {Notification}", notification.GetType().Name);
        // The payload's static type is object; its initialiser is one of two records.
        object message = notification.Urgent
            ? new RepairEscalated(Guid.NewGuid(), _clock.UtcNow, notification.WorkOrderId, notification.Fault)
            : new RepairRequested(Guid.NewGuid(), _clock.UtcNow, notification.WorkOrderId, notification.AssetId, notification.Fault);
        return _bus.Publish(message, ct);
    }
}

public class CacheOpeningQuote : INotificationHandler<WorkOrderOpened>
{
    private readonly QuoteCache _cache;
    private readonly ILogger<CacheOpeningQuote> _log;

    public CacheOpeningQuote(QuoteCache cache, ILogger<CacheOpeningQuote> log)
    {
        _cache = cache;
        _log = log;
    }

    public Task Handle(WorkOrderOpened notification, CancellationToken ct)
    {
        _log.LogInformation("notified {Notification}", notification.GetType().Name);
        try
        {
            var quote = new Cents(5000) + (notification.Urgent ? new Cents(10000) : default);
            _cache.Put(notification.WorkOrderId, (long)quote);
        }
        catch (Exception ex)
        {
            // Logged and swallowed: the quote is advisory.
            _log.LogWarning(ex, "Could not cache the opening quote for {WorkOrderId}", notification.WorkOrderId);
        }
        return Task.CompletedTask;
    }
}
