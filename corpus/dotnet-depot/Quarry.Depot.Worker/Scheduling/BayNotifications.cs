using MediatR;
using Microsoft.Extensions.Logging;

namespace Quarry.Depot.Worker.Scheduling;

/// <summary>Published by ScheduleRepairHandler.</summary>
public record BayAssigned(string Bay, int AssetId) : INotification;

/// <summary>Published by DepotDispatcher; no handler exists in any container.</summary>
public record BayIdle(string Bay) : INotification;

public class BayAssignedLogHandler : INotificationHandler<BayAssigned>
{
    private readonly ILogger<BayAssignedLogHandler> _log;

    public BayAssignedLogHandler(ILogger<BayAssignedLogHandler> log) => _log = log;

    public Task Handle(BayAssigned notification, CancellationToken ct)
    {
        _log.LogInformation("notified {Notification}", notification.GetType().Name);
        return Task.CompletedTask;
    }
}

/// <summary>Throws for an empty bay; ContinueOnErrorPublisher still runs the handlers after it.</summary>
public class BayAssignedGuardHandler : INotificationHandler<BayAssigned>
{
    private readonly ILogger<BayAssignedGuardHandler> _log;

    public BayAssignedGuardHandler(ILogger<BayAssignedGuardHandler> log) => _log = log;

    public Task Handle(BayAssigned notification, CancellationToken ct)
    {
        _log.LogInformation("notified {Notification}", notification.GetType().Name);
        return string.IsNullOrEmpty(notification.Bay)
            ? throw new InvalidOperationException($"asset {notification.AssetId} has no bay")
            : Task.CompletedTask;
    }
}

/// <summary>Excluded from the MediatR scan by TypeEvaluator; registered by Autofac in WorkerModule.</summary>
public class BayAssignedPagerHandler : INotificationHandler<BayAssigned>
{
    private readonly ILogger<BayAssignedPagerHandler> _log;

    public BayAssignedPagerHandler(ILogger<BayAssignedPagerHandler> log) => _log = log;

    public Task Handle(BayAssigned notification, CancellationToken ct)
    {
        _log.LogInformation("notified {Notification}", notification.GetType().Name);
        return Task.CompletedTask;
    }
}

/// <summary>Runs every handler in order even when one throws, then throws all failures together.</summary>
public class ContinueOnErrorPublisher : INotificationPublisher
{
    public async Task Publish(IEnumerable<NotificationHandlerExecutor> handlerExecutors, INotification notification,
        CancellationToken cancellationToken)
    {
        List<Exception>? failures = null;
        foreach (var executor in handlerExecutors)
        {
            try
            {
                await executor.HandlerCallback(notification, cancellationToken);
            }
            catch (Exception ex)
            {
                (failures ??= new List<Exception>()).Add(ex);
            }
        }
        if (failures is not null)
        {
            throw new AggregateException(failures);
        }
    }
}
