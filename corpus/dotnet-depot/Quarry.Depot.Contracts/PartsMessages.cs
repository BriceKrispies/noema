using MassTransit;

namespace Quarry.Depot.Contracts;

// The wire identity is the URN below, not the CLR type name.
[MessageUrn("quarry-depot:parts-reordered", useDefaultPrefix: false)]
public record PartsReordered(Guid CorrelationId, DateTime OccurredUtc, string PartNumber, int Quantity)
    : DepotMessage(CorrelationId, OccurredUtc);

/// <summary>A command: sent to the reorder queue, not published.</summary>
public record ReorderParts(string PartNumber, int Quantity, bool Urgent);

/// <summary>Published by the worker after a stock count; nothing consumes it.</summary>
public record InventoryCounted(string Bin, int Items);

/// <summary>Consumed by the worker, published by nobody.</summary>
public interface IToolRetired
{
    int AssetId { get; }
    string Reason { get; }
}
