namespace Quarry.Depot.Contracts;

public record RepairRequested(Guid CorrelationId, DateTime OccurredUtc, int WorkOrderId, int AssetId, string Fault)
    : DepotMessage(CorrelationId, OccurredUtc);

public record RepairEscalated(Guid CorrelationId, DateTime OccurredUtc, int WorkOrderId, string Reason)
    : DepotMessage(CorrelationId, OccurredUtc);

public record RepairCompleted(Guid CorrelationId, DateTime OccurredUtc, int WorkOrderId, int MinutesSpent)
    : DepotMessage(CorrelationId, OccurredUtc);

// No consumer names this type; it is delivered only through IDepotEvent.
public record RepairCancelled(Guid CorrelationId, DateTime OccurredUtc, int WorkOrderId)
    : DepotMessage(CorrelationId, OccurredUtc);
