using MassTransit;
using Microsoft.Extensions.Logging;
using Quarry.Depot.Contracts;
using Quarry.Depot.Worker.Services;

namespace Quarry.Depot.Worker.Consumers;

/// <summary>Receives the ReorderParts command sent to the queue named by Depot.ReorderQueue.</summary>
public class ReorderPartsConsumer : IConsumer<ReorderParts>
{
    public Task Consume(ConsumeContext<ReorderParts> context)
    {
        var quantity = context.Message.Urgent ? context.Message.Quantity * 2 : context.Message.Quantity;
        return context.Publish(new PartsReordered(Guid.NewGuid(), DateTime.UtcNow, context.Message.PartNumber, quantity));
    }
}

public class PartsReorderedConsumer : IConsumer<PartsReordered>
{
    private readonly IPartsSupplierClient _supplier;
    private readonly ILogger<PartsReorderedConsumer> _log;

    public PartsReorderedConsumer(IPartsSupplierClient supplier, ILogger<PartsReorderedConsumer> log)
    {
        _supplier = supplier;
        _log = log;
    }

    public async Task Consume(ConsumeContext<PartsReordered> context)
    {
        bool placed;
        try
        {
            placed = await _supplier.OrderAsync(context.Message.PartNumber, context.Message.Quantity, context.CancellationToken);
        }
        catch (HttpRequestException ex)
        {
            // Wrapped and rethrown: the bus retries the message.
            throw new SupplierUnavailableException(context.Message.PartNumber, ex);
        }

        if (!placed)
        {
            _log.LogError("Supplier refused {Quantity} x {PartNumber}", context.Message.Quantity, context.Message.PartNumber);
        }
    }
}

public class SupplierUnavailableException : Exception
{
    public SupplierUnavailableException(string partNumber, Exception inner) : base($"supplier unavailable for {partNumber}", inner)
    {
    }
}
