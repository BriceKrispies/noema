using System.Collections.Concurrent;
using Microsoft.Extensions.Logging;

namespace Quarry.Depot.Worker.Services;

public interface IRepairScheduler
{
    string AssignBay(int assetId);
}

public class RepairScheduler : IRepairScheduler
{
    private static readonly string[] Bays = { "north", "south", "laser-room" };

    public string AssignBay(int assetId) => Bays[assetId % Bays.Length];
}

public interface IPartsSupplierClient
{
    Task<bool> OrderAsync(string partNumber, int quantity, CancellationToken ct);
}

public class PartsSupplierClient : IPartsSupplierClient
{
    private readonly Uri _baseUri;

    public PartsSupplierClient(string baseUrl) => _baseUri = new Uri(baseUrl.TrimEnd('/') + "/");

    public Task<bool> OrderAsync(string partNumber, int quantity, CancellationToken ct)
    {
        var target = new Uri(_baseUri, $"orders?part={Uri.EscapeDataString(partNumber)}&qty={quantity}");
        return Task.FromResult(target.IsAbsoluteUri && quantity > 0);
    }
}

public interface INotifier
{
    Task NotifyAsync(string recipient, string text);
}

// Neither notifier is registered by name: WorkerModule scans for the Notifier suffix.
public class LogNotifier : INotifier
{
    private readonly ILogger<LogNotifier> _log;

    public LogNotifier(ILogger<LogNotifier> log) => _log = log;

    public Task NotifyAsync(string recipient, string text)
    {
        _log.LogInformation("notify {Recipient}: {Text}", recipient, text);
        return Task.CompletedTask;
    }
}

public class PagerNotifier : INotifier
{
    public Task NotifyAsync(string recipient, string text) =>
        string.IsNullOrEmpty(recipient) ? throw new InvalidOperationException("no pager recipient") : Task.CompletedTask;
}

public interface IOutbox<T>
{
    void Add(T item);
    IReadOnlyList<T> Drain();
}

public class InMemoryOutbox<T> : IOutbox<T>
{
    private readonly ConcurrentQueue<T> _items = new();

    public void Add(T item) => _items.Enqueue(item);

    public IReadOnlyList<T> Drain()
    {
        var drained = new List<T>();
        while (_items.TryDequeue(out var item))
        {
            drained.Add(item);
        }
        return drained;
    }
}
