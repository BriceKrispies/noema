namespace Quarry.Depot.Contracts;

/// <summary>Every depot event carries a correlation id; consumers of this interface receive all of them.</summary>
public interface IDepotEvent
{
    Guid CorrelationId { get; }
    DateTime OccurredUtc { get; }
}

/// <summary>Base record of the depot's own messages.</summary>
public abstract record DepotMessage(Guid CorrelationId, DateTime OccurredUtc) : IDepotEvent;
