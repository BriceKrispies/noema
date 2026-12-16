using MediatR;

namespace Quarry.Depot.Web.Mediator;

// Every handler logs "notified" with its own category, so a run can record which handlers ran and in what order.

public class AssetRetiredHandler : INotificationHandler<AssetRetired>
{
    private readonly ILogger<AssetRetiredHandler> _log;

    public AssetRetiredHandler(ILogger<AssetRetiredHandler> log) => _log = log;

    public Task Handle(AssetRetired notification, CancellationToken ct)
    {
        _log.LogInformation("notified {Notification}", notification.GetType().Name);
        return Task.CompletedTask;
    }
}

/// <summary>Throws for a retirement with no reason; with the default publisher, handlers after it do not run.</summary>
public class RetirementPolicyHandler : INotificationHandler<AssetRetired>
{
    private readonly ILogger<RetirementPolicyHandler> _log;

    public RetirementPolicyHandler(ILogger<RetirementPolicyHandler> log) => _log = log;

    public Task Handle(AssetRetired notification, CancellationToken ct)
    {
        _log.LogInformation("notified {Notification}", notification.GetType().Name);
        if (string.IsNullOrWhiteSpace(notification.Reason))
        {
            throw new InvalidOperationException($"asset {notification.AssetId} retired without a reason");
        }
        return Task.CompletedTask;
    }
}

/// <summary>Handler on the base notification type.</summary>
public class AssetNotificationAuditHandler : INotificationHandler<AssetNotification>
{
    private readonly ILogger<AssetNotificationAuditHandler> _log;

    public AssetNotificationAuditHandler(ILogger<AssetNotificationAuditHandler> log) => _log = log;

    public Task Handle(AssetNotification notification, CancellationToken ct)
    {
        _log.LogInformation("notified {Notification}", notification.GetType().Name);
        return Task.CompletedTask;
    }
}

/// <summary>Handler on the marker interface.</summary>
public class AssetEventHandler : INotificationHandler<IAssetEvent>
{
    private readonly ILogger<AssetEventHandler> _log;

    public AssetEventHandler(ILogger<AssetEventHandler> log) => _log = log;

    public Task Handle(IAssetEvent notification, CancellationToken ct)
    {
        _log.LogInformation("notified {Notification}", notification.GetType().Name);
        return Task.CompletedTask;
    }
}

/// <summary>Open generic over every notification; found by the scan and also registered explicitly in AddDepotMediator.</summary>
public class NotificationJournal<TNotification> : INotificationHandler<TNotification> where TNotification : INotification
{
    private readonly ILogger<NotificationJournal<TNotification>> _log;

    public NotificationJournal(ILogger<NotificationJournal<TNotification>> log) => _log = log;

    public Task Handle(TNotification notification, CancellationToken ct)
    {
        _log.LogInformation("notified {Notification}", notification.GetType().Name);
        return Task.CompletedTask;
    }
}

/// <summary>Open generic constrained to the marker interface; registered by the scan only.</summary>
public class AssetEventJournal<TNotification> : INotificationHandler<TNotification> where TNotification : IAssetEvent
{
    private readonly ILogger<AssetEventJournal<TNotification>> _log;

    public AssetEventJournal(ILogger<AssetEventJournal<TNotification>> log) => _log = log;

    public Task Handle(TNotification notification, CancellationToken ct)
    {
        _log.LogInformation("notified {Notification}", notification.GetType().Name);
        return Task.CompletedTask;
    }
}

/// <summary>Nothing publishes TechnicianCertified.</summary>
public class TechnicianCertifiedHandler : INotificationHandler<TechnicianCertified>
{
    private readonly ILogger<TechnicianCertifiedHandler> _log;

    public TechnicianCertifiedHandler(ILogger<TechnicianCertifiedHandler> log) => _log = log;

    public Task Handle(TechnicianCertified notification, CancellationToken ct)
    {
        _log.LogInformation("notified {Notification}", notification.GetType().Name);
        return Task.CompletedTask;
    }
}
