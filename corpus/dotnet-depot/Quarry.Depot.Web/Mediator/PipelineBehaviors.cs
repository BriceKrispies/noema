using System.Collections.Concurrent;
using System.ComponentModel.DataAnnotations;
using MediatR;
using Quarry.Depot.Data;

namespace Quarry.Depot.Web.Mediator;

/// <summary>Marker for requests that change data. Queries do not carry it.</summary>
public interface ICommand
{
}

/// <summary>Open behavior. Must run before TransactionBehavior: an invalid command never opens a transaction.</summary>
public class ValidationBehavior<TRequest, TResponse> : IPipelineBehavior<TRequest, TResponse> where TRequest : notnull
{
    public Task<TResponse> Handle(TRequest request, RequestHandlerDelegate<TResponse> next, CancellationToken ct)
    {
        var results = new List<ValidationResult>();
        if (!Validator.TryValidateObject(request, new ValidationContext(request), results, validateAllProperties: true))
        {
            throw new ValidationException(results[0].ErrorMessage);
        }
        return next();
    }
}

/// <summary>Constrained to ICommand: it applies to OpenWorkOrder, CloseWorkOrder and ArchiveWorkOrder, not to GetWorkOrder.</summary>
public class TransactionBehavior<TRequest, TResponse> : IPipelineBehavior<TRequest, TResponse> where TRequest : ICommand
{
    private readonly DepotContext _db;

    public TransactionBehavior(DepotContext db) => _db = db;

    public async Task<TResponse> Handle(TRequest request, RequestHandlerDelegate<TResponse> next, CancellationToken ct)
    {
        await using var tx = await _db.Database.BeginTransactionAsync(ct);
        var response = await next();
        await tx.CommitAsync(ct);
        return response;
    }
}

/// <summary>Closed behavior: only OpenWorkOrder passes through it.</summary>
public class OpenWorkOrderThrottleBehavior : IPipelineBehavior<OpenWorkOrder, int>
{
    private static readonly ConcurrentDictionary<int, DateTime> LastUrgent = new();

    public Task<int> Handle(OpenWorkOrder request, RequestHandlerDelegate<int> next, CancellationToken ct)
    {
        var now = DateTime.UtcNow;
        if (request.Urgent && LastUrgent.TryGetValue(request.AssetId, out var last) && now - last < TimeSpan.FromMinutes(1))
        {
            return Task.FromResult(-1);
        }
        if (request.Urgent)
        {
            LastUrgent[request.AssetId] = now;
        }
        return next();
    }
}

/// <summary>Implemented but registered nowhere: it never runs.</summary>
public class CachingBehavior<TRequest, TResponse> : IPipelineBehavior<TRequest, TResponse> where TRequest : notnull
{
    private static readonly ConcurrentDictionary<TRequest, TResponse> Cache = new();

    public async Task<TResponse> Handle(TRequest request, RequestHandlerDelegate<TResponse> next, CancellationToken ct)
    {
        if (Cache.TryGetValue(request, out var hit))
        {
            return hit;
        }
        var response = await next();
        Cache[request] = response;
        return response;
    }
}
