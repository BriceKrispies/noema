using MediatR;
using MediatR.Pipeline;

namespace Quarry.Depot.Web.Mediator;

/// <summary>Open pre-processor: runs before the handler of every request.</summary>
public class StampRequestPreProcessor<TRequest> : IRequestPreProcessor<TRequest> where TRequest : notnull
{
    private readonly ILogger<StampRequestPreProcessor<TRequest>> _log;

    public StampRequestPreProcessor(ILogger<StampRequestPreProcessor<TRequest>> log) => _log = log;

    public Task Process(TRequest request, CancellationToken ct)
    {
        _log.LogDebug("received {Request} at {At}", typeof(TRequest).Name, DateTime.UtcNow);
        return Task.CompletedTask;
    }
}

/// <summary>Closed post-processor: runs after CloseWorkOrderHandler only.</summary>
public class CloseWorkOrderPostProcessor : IRequestPostProcessor<CloseWorkOrder, bool>
{
    private readonly ILogger<CloseWorkOrderPostProcessor> _log;

    public CloseWorkOrderPostProcessor(ILogger<CloseWorkOrderPostProcessor> log) => _log = log;

    public Task Process(CloseWorkOrder request, bool response, CancellationToken ct)
    {
        _log.LogInformation("work order {Id} closed: {Closed}", request.Id, response);
        return Task.CompletedTask;
    }
}

/// <summary>Found by the assembly scan: turns a missing work order on close into a false answer.</summary>
public class CloseWorkOrderMissingHandler : IRequestExceptionHandler<CloseWorkOrder, bool, InvalidOperationException>
{
    public Task Handle(CloseWorkOrder request, InvalidOperationException exception, RequestExceptionHandlerState<bool> state,
        CancellationToken ct)
    {
        state.SetHandled(false);
        return Task.CompletedTask;
    }
}
