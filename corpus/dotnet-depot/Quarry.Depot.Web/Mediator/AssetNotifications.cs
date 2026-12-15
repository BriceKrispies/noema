using MediatR;

namespace Quarry.Depot.Web.Mediator;

/// <summary>Marker for notifications about one asset.</summary>
public interface IAssetEvent : INotification
{
    int AssetId { get; }
}

/// <summary>Base notification; AssetRetired derives from it.</summary>
public record AssetNotification(int AssetId) : IAssetEvent;

public record AssetRetired(int AssetId, string Reason) : AssetNotification(AssetId);

/// <summary>Published with no handler of its own: only the open generic journal can see it.</summary>
public record StockCounted(string PartNumber, int OnHand) : INotification;

/// <summary>Has a handler, but nothing publishes it.</summary>
public record TechnicianCertified(int TechnicianId, string Code) : INotification;

/// <summary>The three static argument types a publish site can have: the concrete type, INotification and object.</summary>
public class AssetEvents
{
    private readonly IPublisher _publisher;

    public AssetEvents(IPublisher publisher) => _publisher = publisher;

    public Task Retired(int assetId, string reason, CancellationToken ct) =>
        _publisher.Publish(new AssetRetired(assetId, reason), ct);

    public Task Relay(INotification notification, CancellationToken ct) => _publisher.Publish(notification, ct);

    public Task RelayUntyped(object notification, CancellationToken ct) => _publisher.Publish(notification, ct);
}
