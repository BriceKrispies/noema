using MassTransit;
using MediatR;
using Microsoft.Extensions.Logging;
using Quarry.Depot.Contracts;
using Quarry.Depot.Worker.Scheduling;
using Quarry.Depot.Worker.Services;

namespace Quarry.Depot.Worker.Consumers;

public class RepairRequestedConsumer : IConsumer<RepairRequested>
{
    private readonly ISender _sender;
    private readonly ILogger<RepairRequestedConsumer> _log;

    public RepairRequestedConsumer(ISender sender, ILogger<RepairRequestedConsumer> log)
    {
        _sender = sender;
        _log = log;
    }

    public async Task Consume(ConsumeContext<RepairRequested> context)
    {
        var request = context.Message;
        var bay = await _sender.Send(new ScheduleRepair(request.WorkOrderId, request.AssetId), context.CancellationToken);
        _log.LogInformation("Work order {WorkOrderId} assigned to bay {Bay}", request.WorkOrderId, bay);

        if (request.Fault.Contains("blade", StringComparison.OrdinalIgnoreCase))
        {
            await context.Publish(new PartsReordered(Guid.NewGuid(), DateTime.UtcNow, "BLADE-10", 1));
        }
        await context.Publish(new RepairCompleted(request.CorrelationId, DateTime.UtcNow, request.WorkOrderId, MinutesSpent: 45));
    }
}

public class RepairEscalatedConsumer : IConsumer<RepairEscalated>
{
    private readonly IEnumerable<INotifier> _notifiers;
    private readonly WorkerSettings _settings;
    private readonly ILogger<RepairEscalatedConsumer> _log;

    public RepairEscalatedConsumer(IEnumerable<INotifier> notifiers, WorkerSettings settings, ILogger<RepairEscalatedConsumer> log)
    {
        _notifiers = notifiers;
        _settings = settings;
        _log = log;
    }

    public async Task Consume(ConsumeContext<RepairEscalated> context)
    {
        foreach (var notifier in _notifiers)
        {
            try
            {
                await notifier.NotifyAsync(_settings.EscalationPager, $"order {context.Message.WorkOrderId}: {context.Message.Reason}");
            }
            catch (InvalidOperationException ex)
            {
                // Logged and swallowed: one failing notifier must not stop the others.
                _log.LogWarning(ex, "{Notifier} failed", notifier.GetType().Name);
            }
        }
    }
}

/// <summary>Consumes the interface: every message implementing IDepotEvent reaches it, including RepairCancelled.</summary>
public class DepotEventAuditConsumer : IConsumer<IDepotEvent>
{
    private static readonly Serilog.ILogger Audit = Serilog.Log.ForContext<DepotEventAuditConsumer>();

    public Task Consume(ConsumeContext<IDepotEvent> context)
    {
        Audit.Information("audit {MessageType} {CorrelationId} at {OccurredUtc}",
            context.Message.GetType().Name, context.Message.CorrelationId, context.Message.OccurredUtc);
        return Task.CompletedTask;
    }
}

/// <summary>Nothing publishes IToolRetired: this consumer is never reached.</summary>
public class ToolRetiredConsumer : IConsumer<IToolRetired>
{
    public Task Consume(ConsumeContext<IToolRetired> context)
    {
        Serilog.Log.Warning("asset {AssetId} retired: {Reason}", context.Message.AssetId, context.Message.Reason);
        return Task.CompletedTask;
    }
}
